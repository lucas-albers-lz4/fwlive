// SPDX-License-Identifier: Apache-2.0
'use strict';

// Lab-only DTO mapping. Null means the native result is not characterized;
// do not turn an internal error into a stock-looking reply.
export function installedReply(action, result, zone) {
	if (index(['enable', 'disable', 'restore'], action) < 0 ||
	    type(result) != 'object' || zone !== '@zone[1]')
		return null;
	if (type(result.changed) == 'bool' && length(keys(result)) == 1) {
		if (action == 'restore')
			return { status: 0, body: null };
		return { status: 0, body: { ok: true, changed: result.changed, wan_zone: zone } };
	}
	if (result.error === 'firewall_reload_failed' &&
	    type(result.rolledBack) == 'bool' && length(keys(result)) == 2) {
		if (action == 'restore')
			return { status: 1, body: null };
		return { status: 0, body: { ok: false, changed: false, wan_zone: zone, error: 'firewall_reload_failed' } };
	}
	return null;
};
