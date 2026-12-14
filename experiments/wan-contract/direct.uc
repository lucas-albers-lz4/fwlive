// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host fixture only. Each transaction has exclusive use of the writer
// savedir. The operator savedir represents the normal shared staging area.
import { lstat, readfile } from 'fs';
import { cursor } from 'uci';

export function checkFixture(dir) {
	assert(type(dir) == 'string' && match(dir, /^\/tmp\/fw1505\.[a-zA-Z0-9]{8}$/), 'expected generated fixture');
	for (let suffix in ['', '/config', '/overrides', '/delta', '/writer']) {
		const info = lstat(dir + suffix);
		assert(info?.type == 'directory' && !(info.mode & 077), 'expected private directory');
	}
	// Some libuci builds keep their default delta path when a savedir is set.
	assert(!lstat('/tmp/.uci/firewall') && !lstat('/var/run/uci/firewall') &&
	       !lstat(dir + '/overrides/firewall'), 'unexpected default or override');
	const config = lstat(dir + '/config/firewall');
	assert(config?.type == 'file' && config.nlink == 1 && config.size > 0 && config.size <= 4096,
	       'expected small private firewall fixture');
	for (let suffix in ['/delta/firewall', '/writer/firewall']) {
		const info = lstat(dir + suffix);
		assert(!info || (info.type == 'file' && info.nlink == 1), 'unexpected delta path');
	}
};

function load(dir, savedir) {
	checkFixture(dir);
	const ctx = cursor(dir + '/config', dir + savedir, dir + '/overrides');
	assert(ctx && ctx.load('firewall'), 'cannot load private firewall');
	return ctx;
}

function pending(dir, ctx) {
	const changes = ctx.changes('firewall');
	// An unparsed delta must also block the request.
	return type(changes) != 'object' || length(keys(changes)) || lstat(dir + '/delta/firewall')?.size;
}

// Match the CLI representation used by the shell's six-line marker.
// Keep a missing binding empty even when selection uses a fallback.
function field(value) {
	if (value === null)
		return '';
	if (type(value) == 'array')
		value = join(' ', value);
	if (type(value) != 'string' || index(value, chr(0)) >= 0 || match(value, /[\r\n]/))
		return null;
	return value;
}

function selectZone(ctx) {
	const all = ctx.get_all('firewall');
	if (type(all) != 'object')
		return null;
	let wan, binding;
	const names = [];
	for (let key in keys(all)) {
		const zone = all[key];
		if (zone['.type'] !== 'zone')
			continue;
		if (zone['.name'] !== key || !match(key, /^[a-zA-Z0-9_]+$/) ||
		    type(zone['.index']) != 'int' || type(zone['.anonymous']) != 'bool')
			return null;
		const anonymous = zone['.anonymous'];
		const name = zone.name ?? (anonymous ? '' : key);
		const network = field(zone.network);
		if (type(name) != 'string' || field(name) === null || network === null)
			return null;
		push(names, name);
		// Precedence follows config order, including an earlier renamed
		// zone on wan6 ahead of a later literal wan. Ignore non-zone rows.
		const effective = network || name;
		if (name !== 'wan' && index(' ' + effective + ' ', ' wan ') < 0 &&
		    index(' ' + effective + ' ', ' wan6 ') < 0)
			continue;
		if (!wan || zone['.index'] < wan['.index']) {
			wan = zone;
			binding = { name, network, device: field(zone.device), section: anonymous ? '-' : key };
		}
	}
	if (!wan || !length(binding.name) || binding.device === null ||
	    length(filter(names, (name) => name === binding.name)) != 1)
		return null;
	const raw = exists(wan, 'log') ? wan.log : '';
	if (exists(wan, 'log') && (type(raw) != 'string' || !match(raw, /^[0-9]{1,10}$/)))
		return null;
	// Keep ordinal, generated ID and all non-log fields in the in-flight
	// snapshot. Only the stable binding belongs in a persistent marker.
	delete wan.log;
	return { id: wan['.name'], raw, binding, identity: sprintf('%J', wan) };
}

function matches(ctx, identity, raw) {
	const zone = selectZone(ctx);
	return zone && zone.identity === identity && zone.raw === raw;
}

export function decimal(raw) {
	return raw === '' ? 0 : int(raw, 10);
};

export function toggleTarget(previous, enable) {
	const value = decimal(previous);
	if (!!(value & 1) === enable)
		return previous;
	if (enable)
		return '' + (value | 1);
	return value == 1 ? '' : '' + (value & ~1);
};

function configBytes(dir) {
	const raw = readfile(dir + '/config/firewall', 4097);
	assert(type(raw) == 'string' && length(raw) > 0 && length(raw) <= 4096 &&
	       index(raw, chr(0)) < 0, 'unexpected firewall data');
	return raw;
}

function ownedDelta(dir, staged, id, target) {
	const remove = target === '';
	const delta = remove ? ['remove', id, 'log'] : ['set', id, 'log', target];
	const bytes = remove ? sprintf('-firewall.%s.log\n', id) : sprintf("firewall.%s.log='%s'\n", id, target);
	return sprintf('%J', staged.changes('firewall')) === sprintf('%J', { firewall: [delta] }) &&
	       readfile(dir + '/writer/firewall', length(bytes) + 1) === bytes;
}

// No cursor escapes this synchronous transaction. Lifecycle callers
// re-read the fixture under the lock after an unlocked reload.
export function inspectFixture(dir, recovery) {
	const observer = load(dir, '/delta');
	if (pending(dir, observer))
		return { error: 'firewall_changes_pending' };
	const zone = selectZone(observer);
	if (!zone)
		return { error: 'unsupported_fixture' };
	const original = configBytes(dir);
	let writer = load(dir, '/writer');
	const initial = writer.changes('firewall');
	if (lstat(dir + '/writer/firewall')?.size || type(initial) != 'object' || length(keys(initial))) {
		// Only the transaction owner supplies an intent from the current
		// generation while holding the lock.
		if (!recovery || recovery.identity !== zone.identity || recovery.previous === recovery.target ||
		    (zone.raw !== recovery.previous && zone.raw !== recovery.target) ||
		    !ownedDelta(dir, writer, zone.id, recovery.target))
			return { error: 'writer_not_empty' };
		assert(writer.revert('firewall') && !lstat(dir + '/writer/firewall')?.size, 'discard failed');
		writer = load(dir, '/writer');
	}
	if (!matches(writer, zone.identity, zone.raw))
		return { error: 'wan_zone_identity_changed' };
	return { previous: zone.raw, identity: zone.identity, binding: zone.binding, id: zone.id, original, writer };
};

function stage(dir, view, target, afterStage) {
	const previous = view.previous, original = view.original, writer = view.writer;
	assert(type(target) == 'string' && (target === '' || match(target, /^[0-9]{1,10}$/)) &&
	       (decimal(target) & ~1) == (decimal(previous) & ~1), 'invalid mask transition');
	if (target === previous)
		return { changed: false };

	const remove = target === '', id = view.id;
	const ok = remove ? writer.delete('firewall', id, 'log') : writer.set('firewall', id, 'log', target);
	assert(ok && writer.save('firewall'), 'stage failed');
	if (afterStage)
		afterStage();

	// Check the actual saved delta, not the writer's cached view. Never
	// revert or commit an ambiguous delta, even in the private savedir.
	const staged = load(dir, '/writer');
	if (!ownedDelta(dir, staged, id, target))
		return { error: 'unexpected_writer_delta' };

	const fresh = load(dir, '/delta');
	let error;
	if (pending(dir, fresh))
		error = 'firewall_changes_pending';
	else if (!matches(fresh, view.identity, previous) || !matches(staged, view.identity, target) || configBytes(dir) !== original)
		error = 'wan_zone_identity_changed';
	if (error) {
		// Package-wide revert is confined to our exclusive scratch savedir.
		assert(staged.revert('firewall') && !lstat(dir + '/writer/firewall')?.size, 'discard failed');
		return { error };
	}

	// Libuci cannot make the last check and commit an atomic comparison.
	assert(staged.commit('firewall'), 'commit failed');
	const verified = load(dir, '/delta');
	if (pending(dir, verified) || !matches(verified, view.identity, target) || lstat(dir + '/writer/firewall')?.size)
		return { error: 'commit_unverified' };
	return { changed: true };
}

// afterStage is a synchronous test callback. It receives no cursor or path.
export function toggleFixture(dir, enable, afterStage) {
	assert(type(enable) == 'bool', 'expected boolean toggle');
	const view = inspectFixture(dir);
	if (view.error)
		return view;
	return stage(dir, view, toggleTarget(view.previous, enable), afterStage);
};

// Restore and rollback need the exact old spelling, including absence.
export function writeFixture(dir, expected, target, identity, afterStage) {
	const view = inspectFixture(dir);
	if (view.error)
		return view;
	if (view.previous !== expected || view.identity !== identity)
		return { error: 'wan_zone_identity_changed' };
	return stage(dir, view, target, afterStage);
};
