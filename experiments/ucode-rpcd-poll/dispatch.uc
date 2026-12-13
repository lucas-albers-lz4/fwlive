// SPDX-License-Identifier: Apache-2.0
'use strict';

import { poll_grants } from './poll-contract.uc';
import { planPoll, recordPoll } from './adaptive.uc';

export function centiseconds() {
	const now = clock(true);
	return now ? now[0] * 100 + int(now[1] / 10000000) : 0;
};

export function elapsedMilliseconds(start, end) {
	if (type(start) != 'int' || type(end) != 'int' || start <= 0 || end < start)
		return null;
	return (end - start) * 10;
};

export const WINDOW = 50;
const MAX_ACTIVE = 2;
const REQUEST_TIMEOUT_MS = 2000;

// Both operations share admission capacity. A callback owns its stage once,
// including when defer completes inline before returning its pending handle.
export function createDispatcher(defer, render, ticks, window, feedback, armDeadline) {
	ticks = ticks ?? centiseconds;
	window = window ?? WINDOW;
	// Only full samples share load feedback. The count control stays fixed.
	let state = null;
	let active = 0;
	return function(request, full) {
		const grants = poll_grants(request.args.ubus_rpc_session);
		if (type(grants) != 'array' || length(grants) != 2)
			return { error: 'poll_access_denied' };
		if (active >= MAX_ACTIVE)
			return { error: 'poll_busy' };

		active++;
		let starting = true, done = false, waiting = false;
		let immediate, pending, deadline;
		function finish(result) {
			if (done)
				return;
			done = true;
			if (deadline) {
				deadline.cancel();
				deadline = null;
			}
			// A timed-out request still occupies admission until its transport drains.
			if (!waiting)
				active--;
			if (starting)
				immediate = result;
			else {
				// The outer caller can have gone away by completion.
				try { request.reply(result); } catch (e) {}
			}
		}

		function drain() {
			if (done && waiting)
				active--;
			waiting = false;
		}

		function expired() {
			if (!deadline)
				return false;
			const remaining = deadline.remaining();
			return type(remaining) != 'int' || remaining <= 0;
		}

		function start(stage) {
			const reading = stage == 2;
			let called = false, plan, started;
			function receive(code, reply) {
				if (called)
					return;
				called = true;
				drain();
				if (done)
					return;
				if (expired())
					return finish({ error: 'poll_timeout' });
				if (reading) {
					if (code === 0) {
						try {
							const result = render(reply, full, plan);
							if (done)
								return;
							if (expired())
								return finish({ error: 'poll_timeout' });
							if (plan && type(result?.messages_received) == 'int' && !('error' in result)) {
								const elapsed = elapsedMilliseconds(started, ticks());
								if (feedback) {
									// Publication is best effort. Never retry a lock in rpcd.
									if (elapsed !== null) {
										try { feedback.complete(plan, elapsed, true); } catch (e) {}
									}
								} else {
									state = recordPoll(state, plan, elapsed);
								}
							}
							if (type(result) == 'object')
								return finish(result);
						} catch (e) {}
					}
					return finish({ error: expired() ? 'poll_timeout' : 'poll_read_failed' });
				}
				if (code !== 0 || type(reply?.access) != 'bool')
					return finish({ error: 'poll_auth_unavailable' });
				if (!reply.access)
					return finish({ error: 'poll_access_denied' });
				start(stage + 1);
			}

			let handle;
			try {
				if (reading && full) {
					plan = planPoll(feedback ? feedback.snapshot() : state, [window]);
					plan.requested = window;
					started = ticks();
				}
				if (done)
					return;
				if (expired())
					return finish({ error: 'poll_timeout' });
				waiting = true;
				handle = reading
					? defer('log', 'read', { lines: plan ? plan.lines : WINDOW, stream: false }, receive)
					: defer('session', 'access', grants[stage], receive);
			} catch (e) {}
			if (!called) {
				if (!handle) {
					drain();
					finish({ error: 'poll_unavailable' });
				} else if (starting)
					pending = handle;
			}
		}

		if (armDeadline) {
			try {
				deadline = armDeadline(REQUEST_TIMEOUT_MS, () => finish({ error: 'poll_timeout' }));
			} catch (e) {}
			if (!deadline)
				finish({ error: 'poll_unavailable' });
		}
		if (!done)
			start(0);
		starting = false;
		const result = done ? immediate : pending;
		pending = null;
		return result;
	};
};
