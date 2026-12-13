// SPDX-License-Identifier: Apache-2.0
'use strict';

import { createDispatcher, elapsedMilliseconds } from './dispatch.uc';
import { renderSample } from './render.uc';
import { createDispatcher as createRecovery } from './recovery.uc';

assert(elapsedMilliseconds(99, 101) === 20, 'crossing a second');
assert(elapsedMilliseconds(7, 7) === 0, 'equal nonzero ticks are valid');
for (let pair in [[null, 42], [42, null], [0, 42], [42, 0], [42, 41]])
	assert(elapsedMilliseconds(pair[0], pair[1]) === null, 'missing or backwards clock');

// Drive the real dispatcher and renderer with synthetic timing and logd.
// The larger window is a test-only setting, never a request argument.
let now = 1000, duration = 0, source = { log: [] }, status = 0, sizes = [];
const dispatch = createDispatcher(
	(object, method, args, done) => {
		if (object == 'session') {
			now += 100;
			done(0, { access: true });
		} else {
			push(sizes, args.lines);
			now += duration;
			done(status, source);
		}
	},
	(reply, full, plan) => renderSample(reply, full, () => () => true, plan),
	() => now, 500
);

function poll(cs, lines, hot, failure) {
	duration = cs;
	const result = dispatch({ args: { ubus_rpc_session: '0123456789abcdef0123456789abcdef' } }, lines != 50);
	assert(pop(sizes) == lines, 'unexpected logd request size');
	if (lines == 50 || failure)
		return result;
	assert(!result.error && result.adaptive === 1 && result.effective_limit === lines, 'effective limit');
	assert(result.truncated === (lines < 500 || hot ? 1 : 0), 'truncated');
	if (hot)
		assert(result.shed?.level == 'hot' && result.shed.limit === lines, 'hot metadata');
	else
		assert(!('shed' in result), 'unexpected shed');
	return result;
}

poll(90, 500, false);
assert(poll(1, 50, false).count === 0, 'count stays independent');
status = 1;
assert(poll(1, 250, true, true).error == 'poll_read_failed', 'read failed');
status = 0;
source = { log: [null] };
assert(poll(1, 250, true, true).error == 'poll_read_failed', 'invalid batch');
source = { log: [] };
for (let i = 0; i < 251; i++)
	push(source.log, { msg: 'x' });
assert(poll(1, 250, true, true).error == 'poll_read_failed', 'validate against planned cap');
source = { log: [] };
poll(-1, 250, true);
poll(10, 250, true);
poll(10, 277, false);
poll(10, 500, false);
poll(10, 500, false);
print('PASS dispatch feedback, failure isolation and recovery\n');

// A slow request completes while a newer, fast request is pending. The
// newer completion sampled the old window and must not clear hot state.
{
	const reads = [], results = [];
	const overlap = createDispatcher(
		(object, method, args, done) => {
			if (object == 'session')
				return done(0, { access: true });
			push(reads, { lines: args.lines, done });
			return { pending: true };
		},
		(reply, full, plan) => renderSample(reply, full, () => () => true, plan),
		() => now, 500
	);
	function begin() {
		const pending = overlap({
			args: { ubus_rpc_session: '0123456789abcdef0123456789abcdef' },
			reply: (result) => push(results, result)
		}, true);
		assert(pending?.pending, 'expected pending read');
		return shift(reads);
	}

	const slow = begin();
	now += 89;
	const fast = begin();
	now++;
	slow.done(0, { log: [] });
	fast.done(0, { log: [] });
	assert(results[0].effective_limit == 500 && results[1].effective_limit == 500, 'original plans');
	const next = begin();
	assert(next.lines == 250, 'current cap survives a late completion');
	next.done(0, { log: [] });
	assert(results[2].shed?.level == 'hot', 'late completion preserved shedding');
}
print('PASS overlapping requests retain the current feedback state\n');

// The opt-in guest fixture must leave count calls alone and apply its
// faults only after real deferred reads. Use immediate completions here.
{
	const limits = [];
	const replay = createRecovery((object, method, args, done) => {
		if (object == 'session')
			return done(0, { access: true });
		push(limits, args.lines);
		return done(0, { log: [{ msg: 'idle' }] });
	}, (reply, full, plan) => renderSample(reply, full, () => () => false, plan));
	const request = { args: { ubus_rpc_session: '0123456789abcdef0123456789abcdef' } };
	for (let lines in [500, 0, 0, 250, 277, 500]) {
		assert(replay(request, false).count === 1 && pop(limits) == 50, 'control read');
		const sample = replay(request, true);
		assert(pop(limits) == (lines || 250), 'planned logd window');
		if (lines)
			assert(sample.effective_limit === lines, 'recovered limit');
		else
			assert(sample.error == 'poll_read_failed', 'fault rejected');
	}
}
print('PASS disposable recovery fixture and count isolation\n');

// The installed shared-state path must wait for both grants and read a
// fresh snapshot per sample. A count, denial or failed read cannot publish.
{
	let ticks = 100, cap = 25, reads = 0, snapshots = 0, attempts = 0, measured = false;
	let deny = 'log', bad = false, unavailable = false, skip = false;
	const request = { args: { ubus_rpc_session: '0123456789abcdef0123456789abcdef' } };
	const shared = createDispatcher((object, method, args, done) => {
		if (object == 'session')
			return done(0, { access: args.object != deny });
		reads++;
		ticks += 3;
		return done(0, { log: bad ? [null] : [] });
	}, (reply, full, plan) => renderSample(reply, full, () => () => true, plan),
	() => skip ? 0 : ticks, 50, {
		snapshot: () => {
			snapshots++;
			if (unavailable)
				die('invalid fixture');
			return { limit: cap, bucket: 'hot' };
		},
		complete: (plan, elapsed, tryOnce) => {
			attempts++;
			measured = elapsed === 30 && tryOnce === true && plan.lines === cap;
			die('publication failed');
		}
	});
	assert(shared(request, true).error == 'poll_access_denied' && !reads && !snapshots, 'denial before state');
	deny = null;
	assert(shared(request, false).count === 0 && !snapshots && !attempts, 'count ignores state');
	unavailable = true;
	assert(shared(request, true).error == 'poll_unavailable' && reads == 1, 'invalid snapshot before log');
	unavailable = false;
	bad = true;
	assert(shared(request, true).error == 'poll_read_failed' && !attempts, 'no malformed feedback');
	bad = false;
	skip = true;
	assert(shared(request, true).effective_limit == 25 && !attempts, 'no invalid clock feedback');
	skip = false;
	cap = 17;
	assert(shared(request, true).effective_limit == 17 && attempts == 1 && measured, 'preserve sample on publication failure');
	assert(snapshots == 4 && reads == 4, 'slot recovery and one snapshot per full sample');
}
print('PASS shared dispatcher grant order, count isolation, failures and fresh plans\n');

// Model a deferred timeout followed by a belated success. No callback from
// an expired read can release the slot twice or overwrite the hot snapshot.
{
	let finish, replies = [], attempts = 0;
	const shared = createDispatcher((object, method, args, done) => {
		if (object == 'session')
			return done(0, { access: true });
		finish = done;
		return { pending: true };
	}, (reply, full, plan) => renderSample(reply, full, () => () => true, plan),
	() => 100, 50, {
		snapshot: () => ({ limit: 25, bucket: 'hot' }),
		complete: () => attempts++
	});
	const request = {
		args: { ubus_rpc_session: '0123456789abcdef0123456789abcdef' },
		reply: (result) => push(replies, result)
	};
	for (let i = 0; i < 3; i++) {
		assert(shared(request, true)?.pending, 'timeout must free admission');
		finish(7, null);
		finish(0, { log: [] });
		assert(length(replies) == i + 1 && replies[i].error == 'poll_read_failed' &&
		       !attempts, 'late completion must not reply or publish');
	}
	assert(shared(request, true)?.pending, 'recovery admission');
	finish(0, { log: [] });
	assert(length(replies) == 4 && replies[3].shed?.limit == 25 && attempts == 1,
	       'only recovery can publish');
}
print('PASS late log callbacks after timeout and shared feedback recovery\n');
