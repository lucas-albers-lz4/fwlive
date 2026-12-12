// SPDX-License-Identifier: Apache-2.0
'use strict';

/* Lab only. No session or caller arguments are forwarded to the worker. */
let bus = require('ubus').connect();
let active = 0;
const MAX_ACTIVE = 2;

return {
	fwlive_ucode_prototype: {
		rules: {
			call: function(request) {
				if (!bus || active >= MAX_ACTIVE)
					return { error: 'prototype_busy_or_unavailable' };

				active++;
				let released = false;
				let starting = true;
				let synchronous = null;
				function release() {
					if (!released) {
						released = true;
						active--;
					}
				}
				let pending;
				try {
					pending = bus.defer('fwlive_ucode_prototype_worker', 'rules', {},
					function(code, result) {
						if (released)
							return;
						release();
						let reply = code == 0 && type(result) == 'object'
							? result : { error: 'prototype_worker_failed' };
						if (starting) {
							synchronous = reply;
							return;
						}
						/* rpcd may already have timed out the outer request. */
						try {
							request.reply(reply);
						}
						catch (e) {}
					});
				}
				catch (e) {
					release();
					return synchronous || { error: 'prototype_worker_unavailable' };
				}
				starting = false;
				if (synchronous)
					return synchronous;
				if (!pending) {
					release();
					return { error: 'prototype_worker_unavailable' };
				}
				return pending;
			}
		}
	}
};
