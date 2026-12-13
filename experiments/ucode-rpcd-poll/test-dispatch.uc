// SPDX-License-Identifier: Apache-2.0
'use strict';

import { createDispatcher } from './dispatch.uc';

const first = '0123456789abcdef0123456789abcdef';
const second = 'fedcba9876543210fedcba9876543210';
const allow = { access: true };

function equal(actual, expected, label) {
	const got = sprintf('%J', actual);
	const want = sprintf('%J', expected);
	assert(got == want, label + ': expected ' + want + ', got ' + got);
}

function error(result, label) {
	equal(result, { error: label }, label);
}

function request(sid) {
	const replies = [];
	return {
		args: { ubus_rpc_session: sid, ignored: 'caller data' },
		reply: (result) => push(replies, result),
		replies
	};
}

function harness(start, render, armDeadline, feedback) {
	const calls = [];
	const rendered = [];
	const dispatch = createDispatcher(
		(object, method, args, callback) => {
			const call = { object, method, args, callback };
			push(calls, call);
			return start ? start(call, length(calls) - 1) : { pending: length(calls) };
		},
		(reply, full) => {
			push(rendered, { reply, full });
			return render ? render(reply, full) : { value: reply.value, full };
		},
		null, null, feedback, armDeadline
	);
	return { dispatch, calls, rendered };
}

function check_grant(call, sid, object, method) {
	assert(call.object == 'session' && call.method == 'access', 'session access call');
	assert(length(keys(call.args)) == 4, 'only grant fields forwarded');
	assert(call.args.ubus_rpc_session == sid && call.args.scope == 'ubus', 'same trusted session');
	assert(call.args.object == object && call.args['function'] == method, 'expected grant');
}

function check_read(call) {
	assert(call.object == 'log' && call.method == 'read', 'log read call');
	assert(length(keys(call.args)) == 2 && call.args.lines === 50 && call.args.stream === false,
	       'fixed log request without caller data');
}

function pending(result, req) {
	assert(result && !result.error && !length(req.replies), 'asynchronous start is pending');
}

function check_recovered(h) {
	const a = request(first);
	const b = request(second);
	pending(h.dispatch(a, false), a);
	pending(h.dispatch(b, true), b);
	error(h.dispatch(request(first), false), 'poll_busy');
}

{
	const h = harness();
	for (let sid in [null, 'bad', 7, '00000000000000000000000000000000']) {
		const r = request(sid);
		error(h.dispatch(r, false), 'poll_access_denied');
		assert(!length(r.replies), 'invalid session is refused synchronously');
	}
	assert(!length(h.calls), 'invalid session performs no deferred calls');
	check_recovered(h);
}

{
	const h = harness();
	const a = request(first);
	const b = request(second);
	const c = request(first);
	pending(h.dispatch(a, false), a);
	pending(h.dispatch(b, true), b);
	check_grant(h.calls[0], first, 'fwlive', 'poll');
	check_grant(h.calls[1], second, 'fwlive', 'poll');
	error(h.dispatch(c, false), 'poll_busy');
	assert(length(h.calls) == 2 && !length(c.replies), 'busy request makes no deferred call');

	// Finish the second request first. A duplicate stage callback may not
	// start a second grant or log read, even before the request has replied.
	h.calls[1].callback(0, allow);
	check_grant(h.calls[2], second, 'log', 'read');
	h.calls[1].callback(0, allow);
	assert(length(h.calls) == 3, 'duplicate first grant ignored');
	error(h.dispatch(c, false), 'poll_busy');
	h.calls[2].callback(0, allow);
	check_read(h.calls[3]);
	h.calls[2].callback(0, allow);
	assert(length(h.calls) == 4, 'duplicate second grant ignored');
	h.calls[3].callback(0, { value: 'second' });
	equal(b.replies, [{ value: 'second', full: true }], 'second request completed first');
	assert(!length(a.replies), 'first request is still pending');

	pending(h.dispatch(c, false), c);
	check_grant(h.calls[4], first, 'fwlive', 'poll');
	h.calls[3].callback(0, { value: 'late' });
	error(h.dispatch(request(second), false), 'poll_busy');
	assert(length(h.calls) == 5 && length(b.replies) == 1 && length(h.rendered) == 1,
	       'late callback neither replies, renders, launches nor releases twice');

	h.calls[0].callback(0, allow);
	check_grant(h.calls[5], first, 'log', 'read');
	h.calls[5].callback(0, allow);
	check_read(h.calls[6]);
	h.calls[6].callback(0, { value: 'first' });
	equal(a.replies, [{ value: 'first', full: false }], 'first request retained its own mode');
	h.calls[4].callback(0, allow);
	check_grant(h.calls[7], first, 'log', 'read');
	h.calls[7].callback(0, allow);
	check_read(h.calls[8]);
	h.calls[8].callback(0, { value: 'recovered' });
	equal(c.replies, [{ value: 'recovered', full: false }], 'freed slot accepted another request');
	check_recovered(h);
}

// The count and sample handlers share a dispatcher. Interleave the two
// app checks, then answer the outstanding System Log checks in reverse.
// Each grant is a decision for one synthetic session, never the pair.
const roles = [
	{ poll: false, log: false },
	{ poll: true,  log: false },
	{ poll: false, log: true },
	{ poll: true,  log: true }
];
for (let count in roles) {
	for (let sample in roles) {
		const h = harness();
		const sessions = [first, second];
		const requests = [request(first), request(second)];
		const pair = [count, sample];
		for (let i in [0, 1])
			pending(h.dispatch(requests[i], i == 1), requests[i]);

		let next = 2;
		const logChecks = [];
		for (let i in [0, 1]) {
			check_grant(h.calls[i], sessions[i], 'fwlive', 'poll');
			h.calls[i].callback(0, { access: pair[i].poll });
			if (pair[i].poll)
				logChecks[i] = h.calls[next++];
			assert(length(h.calls) == next, 'only an app grant can start a log check');
		}

		let reads = 0;
		for (let i in [1, 0]) {
			if (pair[i].poll) {
				assert(!length(requests[i].replies), 'waiting for the same session log check');
				check_grant(logChecks[i], sessions[i], 'log', 'read');
				logChecks[i].callback(0, { access: pair[i].log });
			}
			if (pair[i].poll && pair[i].log) {
				check_read(h.calls[next]);
				h.calls[next++].callback(0, { value: i });
				reads++;
				equal(requests[i].replies, [{ value: i, full: i == 1 }], 'authorized reply');
			} else {
				equal(requests[i].replies, [{ error: 'poll_access_denied' }], 'single-session denial');
			}
			assert(length(h.calls) == next && length(h.rendered) == reads, 'only authorized reads render');
		}
		check_recovered(h);
	}
}
print('PASS 16 interleaved count and sample role pairs\n');

for (let stage in [0, 1]) {
	for (let failure in [
		{ code: 0, body: { access: false }, error: 'poll_access_denied' },
		{ code: 5, body: allow, error: 'poll_auth_unavailable' },
		{ code: 0, body: { access: 1 }, error: 'poll_auth_unavailable' },
		{ code: 0, body: null, error: 'poll_auth_unavailable' }
	]) {
		const h = harness();
		const r = request(first);
		pending(h.dispatch(r, true), r);
		if (stage > 0)
			h.calls[0].callback(0, allow);
		h.calls[stage].callback(failure.code, failure.body);
		h.calls[stage].callback(0, allow);
		equal(r.replies, [{ error: failure.error }], 'one terminal authorization error');
		assert(length(h.calls) == stage + 1 && !length(h.rendered), 'authorization failure prevents log read');
		check_recovered(h);
	}
}

for (let stage in [0, 1, 2]) {
	for (let throws in [false, true]) {
		const h = harness((call, index) => {
			if (index != stage)
				return { pending: index };
			if (throws)
				die('defer failed to start');
			return null;
		});
		const r = request(first);
		const result = h.dispatch(r, false);
		if (stage == 0) {
			error(result, 'poll_unavailable');
			assert(!length(r.replies), 'immediate failure is returned');
		} else {
			pending(result, r);
			for (let i = 0; i < stage; i++)
				h.calls[i].callback(0, allow);
			equal(r.replies, [{ error: 'poll_unavailable' }], 'later launch failure is replied once');
		}
		h.calls[stage].callback(0, allow);
		assert(length(h.calls) == stage + 1 && !length(h.rendered), 'failed launch cannot resume on late callback');
		check_recovered(h);
	}
}

{
	const h = harness();
	const r = request(first);
	pending(h.dispatch(r, true), r);
	h.calls[0].callback(0, allow);
	h.calls[1].callback(0, allow);
	check_read(h.calls[2]);
	h.calls[2].callback(4, { value: 'discard' });
	h.calls[2].callback(0, { value: 'late' });
	equal(r.replies, [{ error: 'poll_read_failed' }], 'nonzero log callback fails once');
	assert(!length(h.rendered), 'log transport error is not rendered');
	check_recovered(h);
}

for (let throws in [false, true]) {
	const h = harness(null, () => {
		if (throws)
			die('renderer failed');
		return null;
	});
	const r = request(first);
	pending(h.dispatch(r, true), r);
	h.calls[0].callback(0, allow);
	h.calls[1].callback(0, allow);
	h.calls[2].callback(0, { value: 'invalid output' });
	equal(r.replies, [{ error: 'poll_read_failed' }], 'renderer failure returns a typed reply');
	check_recovered(h);
}

{
	const h = harness();
	const r = request(first);
	let attempts = 0;
	r.reply = () => {
		attempts++;
		die('request is gone');
	};
	pending(h.dispatch(r, false), r);
	h.calls[0].callback(0, allow);
	h.calls[1].callback(0, allow);
	h.calls[2].callback(0, { value: 'lost client' });
	h.calls[2].callback(0, { value: 'late' });
	assert(attempts == 1, 'gone client is replied to at most once');
	check_recovered(h);
}

for (let throws in [false, true]) {
	const h = harness((call, index) => {
		if (index >= 3)
			return { pending: index };
		call.callback(0, call.object == 'session' ? allow : { value: 'sync' });
		if (throws)
			die('defer threw after synchronous callback');
		return null;
	});
	const r = request(first);
	equal(h.dispatch(r, true), { value: 'sync', full: true }, 'synchronous completion returns the rendered reply');
	assert(!length(r.replies) && length(h.rendered) == 1, 'synchronous completion does not send an async reply');
	check_recovered(h);
}

{
	const h = harness((call, index) => {
		if (index == 0) {
			call.callback(0, allow);
			return null;
		}
		return { pending: index };
	});
	const r = request(first);
	pending(h.dispatch(r, false), r);
	check_grant(h.calls[1], first, 'log', 'read');
	h.calls[1].callback(0, allow);
	check_read(h.calls[2]);
	h.calls[2].callback(0, { value: 'sync then async' });
	equal(r.replies, [{ value: 'sync then async', full: false }], 'synchronous first grant can defer later stages');
	check_recovered(h);
}

// An admitted request keeps one timer across all three transport stages.
// Expiry ends the reply, but releases capacity only when its transport drains.
for (let stage in [0, 1, 2]) {
	const timers = [];
	const h = harness(null, null, (delay, expire) => {
		assert(delay === 2000, 'one request timeout');
		const timer = { expire, remaining: () => 1500, cancel: () => true };
		push(timers, timer);
		return timer;
	});
	const r = request(first);
	pending(h.dispatch(r, true), r);
	for (let i = 0; i < stage; i++)
		h.calls[i].callback(0, allow);
	assert(length(timers) == 1, 'transport stages do not reset the deadline');
	const other = request(second);
	pending(h.dispatch(other, false), other);
	timers[0].expire();
	timers[0].expire();
	equal(r.replies, [{ error: 'poll_timeout' }], 'one timeout reply');
	error(h.dispatch(request(first), false), 'poll_busy');

	h.calls[stage].callback(0, allow);
	assert(length(h.calls) == stage + 2 && !length(h.rendered),
	       'draining the timed-out transport does not launch or render');
	const fresh = request(first);
	pending(h.dispatch(fresh, false), fresh);
	h.calls[stage].callback(0, allow);
	error(h.dispatch(request(second), false), 'poll_busy');
	const grant = h.calls[stage + 2];
	grant.callback(0, allow);
	h.calls[stage + 3].callback(0, allow);
	h.calls[stage + 4].callback(0, { value: 'recovered' });
	equal(fresh.replies, [{ value: 'recovered', full: false }], 'next request succeeds');
}

{
	let budget = 1, cancelled = 0, published = 0;
	const h = harness(null, () => {
		budget = 0;
		return { messages_received: 1 };
	}, () => ({ remaining: () => budget, cancel: () => cancelled++ }),
	{ snapshot: () => null, complete: () => published++ });
	const r = request(first);
	pending(h.dispatch(r, true), r);
	h.calls[0].callback(0, allow);
	h.calls[1].callback(0, allow);
	h.calls[2].callback(0, {});
	equal(r.replies, [{ error: 'poll_timeout' }], 'expired during render');
	assert(length(h.rendered) == 1 && !published && cancelled == 1,
	       'late render neither replies with data nor writes feedback');
}

{
	let remaining = 1;
	const h = harness(null, null, () => ({ remaining: () => remaining, cancel: () => true }));
	const r = request(first);
	pending(h.dispatch(r, true), r);
	remaining = 0;
	h.calls[0].callback(0, allow);
	equal(r.replies, [{ error: 'poll_timeout' }], 'callback arrives before the expired timer runs');
	assert(length(h.calls) == 1, 'a grant received at the deadline cannot launch another check');
	remaining = 1;
	check_recovered(h);
}

for (let throws in [false, true]) {
	const h = harness(null, null, () => {
		if (throws)
			die('timer unavailable');
		return null;
	});
	for (let i = 0; i < 3; i++)
		error(h.dispatch(request(first), false), 'poll_unavailable');
	assert(!length(h.calls), 'timer failure starts no grants and releases admission');
}

for (let throws in [false, true]) {
	let expire;
	const h = harness(() => {
		expire();
		if (throws)
			die('launch failed after expiry');
		return null;
	}, null, (delay, callback) => {
		expire = callback;
		return { remaining: () => delay, cancel: () => true };
	});
	for (let i = 0; i < 3; i++) {
		const r = request(first);
		error(h.dispatch(r, true), 'poll_timeout');
		h.calls[i].callback(0, allow);
		assert(!length(r.replies), 'synchronous timeout is returned once');
	}
	assert(length(h.calls) == 3, 'failed launches after expiry do not leak slots');
}

print('PASS poll dispatch ordering, scopes, capacity, deadlines and slot recovery\n');
