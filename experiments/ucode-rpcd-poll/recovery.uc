// SPDX-License-Identifier: Apache-2.0
'use strict';

// Installed only by the disposable --recovery fixture. No request field
// selects a fault, a clock value or a window. The real dispatcher still
// performs both grants before the first log read.
import { createDispatcher as createLive, WINDOW } from './dispatch.uc';

export function createDispatcher(defer, render) {
	let now = 1000, reads = 0;
	function controlled(object, method, args, done) {
		if (object != 'log' || args.lines == WINDOW)
			return defer(object, method, args, done);

		const step = ++reads;
		return defer(object, method, args, function(code, reply) {
			if (code !== 0 || type(reply?.log) != 'array')
				return done(code, reply);
			now += step == 1 ? 90 : 10;
			if (step == 2)
				return done(1, null);
			if (step == 3)
				reply.log[0] = null;
			return done(code, reply);
		});
	}
	return createLive(controlled, render, () => now, 500);
};
