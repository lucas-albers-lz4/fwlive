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
				let pending = bus.defer('fwlive_ucode_prototype_worker', 'rules', {},
					function(code, result) {
						active--;
						/* rpcd may already have timed out the outer request. */
						try {
							if (code == 0 && type(result) == 'object')
								request.reply(result);
							else
								request.reply({ error: 'prototype_worker_failed' });
						}
						catch (e) {}
					});
				if (!pending) {
					active--;
					return { error: 'prototype_worker_unavailable' };
				}
				return pending;
			}
		}
	}
};
