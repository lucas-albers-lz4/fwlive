// SPDX-License-Identifier: Apache-2.0
'use strict';

import { poll_grants } from './poll-contract.uc';

export const WINDOW = 50;
const MAX_ACTIVE = 2;

// Both operations share admission capacity. A callback owns its stage once,
// including when defer completes inline before returning its pending handle.
export function createDispatcher(defer, render) {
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
			let called = false;
			function receive(code, reply) {
				if (called || done)
					return;
				called = true;
				if (reading) {
					if (code === 0) {
						try {
							const result = render(reply, full);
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
				handle = reading
					? defer('log', 'read', { lines: WINDOW, stream: false }, receive)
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
