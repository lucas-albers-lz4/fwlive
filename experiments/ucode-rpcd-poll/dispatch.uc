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

// Both operations share admission capacity. A callback owns its stage once,
// including when defer completes inline before returning its pending handle.
export function createDispatcher(defer, render, ticks, window, feedback) {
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
		let starting = true, done = false, immediate, pending;
		function finish(result) {
			if (done)
				return;
			done = true;
			active--;
			if (starting)
				immediate = result;
			else {
				// The outer caller can have gone away by completion.
				try { request.reply(result); } catch (e) {}
			}
		}

		function start(stage) {
			const reading = stage == 2;
			let called = false, plan, started;
			function receive(code, reply) {
				if (called || done)
					return;
				called = true;
				if (reading) {
					if (code === 0) {
						try {
							const result = render(reply, full, plan);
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
					return finish({ error: 'poll_read_failed' });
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
				handle = reading
					? defer('log', 'read', { lines: plan ? plan.lines : WINDOW, stream: false }, receive)
					: defer('session', 'access', grants[stage], receive);
			} catch (e) {}
			if (!called) {
				if (!handle)
					finish({ error: 'poll_unavailable' });
				else if (starting)
					pending = handle;
			}
		}

		start(0);
		starting = false;
		const result = done ? immediate : pending;
		pending = null;
		return result;
	};
};
