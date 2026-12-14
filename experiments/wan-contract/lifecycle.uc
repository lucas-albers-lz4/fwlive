// SPDX-License-Identifier: Apache-2.0
'use strict';

// Disposable host fixture only. No rpcd method, system UCI or real reload.
import { checkFixture, inspectFixture, decimal, toggleTarget, writeFixture } from './direct.uc';
import { fixtureState, withLock, readGeneration, bumpGeneration, hasBaseline, readBaseline, saveBaseline, dropBaseline } from './state.uc';
import { readReloadIntent, saveReloadIntent, clearReloadIntent } from './state.uc';

function begin(dir, state, action, afterStage) {
	if (action == 'restore' && !hasBaseline(state))
		return { changed: false };

	const pendingReload = readReloadIntent(state);
	const recovery = pendingReload?.generation === readGeneration(state) ? pendingReload : null;
	const view = inspectFixture(dir, recovery);
	if (view.error)
		return view;
	const previous = view.previous, identity = view.identity, binding = view.binding;
	let baseline = readBaseline(state, binding);
	if (action == 'restore' && baseline === null)
		return { error: 'restore_raced' };
	const off = toggleTarget(previous, false);
	const target = action == 'enable' ? toggleTarget(previous, true) :
	               (action == 'restore' && previous !== off ? baseline : off);
	const changed = previous !== target;
	// Restore never replays old operator bits. Explicit Disable intentionally
	// clears just bit zero even when an operator has changed the other bits.
	if (action == 'restore' && decimal(off) != decimal(baseline))
		return { error: 'baseline_value_mismatch' };
	if (action == 'enable' && changed && baseline !== null && decimal(baseline) != decimal(off))
		return { error: 'baseline_value_mismatch' };

	let reload = changed || (action != 'enable' && baseline !== null);
	if (pendingReload) {
		// Publication precedes commit. Either value can be the committed
		// state at interruption, including after a failed reload rollback.
		const compatible = identity === pendingReload.identity && baseline === pendingReload.baseline &&
		                   (decimal(previous) == decimal(pendingReload.previous) || decimal(previous) == decimal(pendingReload.target));
		if (!compatible && action === pendingReload.action)
			return { error: 'wan_zone_identity_changed' };
		reload = reload || compatible;
	}

	// Even a restore retry without a UCI write supersedes older intent.
	const generation = bumpGeneration(state);
	if (action == 'enable' && baseline === null) {
		saveBaseline(state, off, binding);
		baseline = off;
	}
	if (!reload)
		return { changed: false };

	const plan = { action, changed, generation, previous, target, baseline, identity, binding, reload };
	saveReloadIntent(state, plan);
	if (changed) {
		const result = writeFixture(dir, previous, target, identity, afterStage);
		if (result.error)
			return result;
	}
	return plan;
}

function stillOwned(dir, state, plan) {
	// A shell restore can retire the marker without changing generation.
	if (readGeneration(state) !== plan.generation || readBaseline(state, plan.binding) !== plan.baseline)
		return false;
	const view = inspectFixture(dir);
	return !view.error && view.identity === plan.identity && view.previous === plan.target;
}

function compensate(dir, state, plan) {
	if (!stillOwned(dir, state, plan))
		return false;
	const generation = bumpGeneration(state);
	saveReloadIntent(state, { ...plan, generation, previous: plan.target, target: plan.previous });
	const reverted = writeFixture(dir, plan.target, plan.previous, plan.identity);
	return reverted.changed === true;
}

function finish(dir, state, action, plan, succeeded, onRetry, retries) {
	if (!succeeded) {
		// A failed uninstall reload leaves the restored mask committed. The
		// marker is the retry record even when there is no more UCI work.
		let rolledBack = false;
		if (action != 'restore' && plan.changed) {
			try {
				rolledBack = withLock(state, () => compensate(dir, state, plan), onRetry, retries) === true;
			} catch (e) {
				// A failed recovery must not turn a reload failure into success.
				rolledBack = false;
			}
		}
		return { error: 'firewall_reload_failed', rolledBack };
	}
	return withLock(state, function() {
		if (!stillOwned(dir, state, plan)) {
			// A newer toggle owns its own baseline. An older uninstall
			// must not claim the marker has been retired.
			if (action == 'restore')
				return { error: 'restore_raced' };
			if (action == 'enable' || plan.baseline === null)
				return { changed: plan.changed };
			return { changed: plan.changed, retained: hasBaseline(state) };
		}
		clearReloadIntent(state, plan.generation);
		// If interrupted here, the existing baseline permits a repeated
		// restore to verify reload before trying to retire it again.
		if (action != 'enable' && plan.baseline !== null)
			dropBaseline(state, plan.baseline, plan.binding);
		return { changed: plan.changed };
	}, onRetry, retries);
}

export function transactWithState(dir, state, action, reload, onRetry, retries, afterStage) {
	assert(index(['enable', 'disable', 'restore'], action) >= 0, 'unknown action');
	checkFixture(dir);
	try {
		const plan = withLock(state, () => begin(dir, state, action, afterStage), onRetry, retries);
		if (!plan.reload)
			return plan;
		// Never hold a UCI cursor or the transaction lock across reload.
		const succeeded = reload() === true;
		return finish(dir, state, action, plan, succeeded, onRetry, retries);
	} catch (e) {
		return { error: 'state_failed' };
	}
};

export function transactFixture(dir, action, reload, onRetry, retries, afterStage) {
	return transactWithState(dir, fixtureState(dir), action, reload, onRetry, retries, afterStage);
};
