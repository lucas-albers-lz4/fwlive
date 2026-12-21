// SPDX-License-Identifier: Apache-2.0
'use strict';

// Keep the original mapping except where compensation could not be proved.
import { installedReply as originalReply, validZoneSelector as valid } from './original-map.uc';

export function validZoneSelector(zone) {
	return valid(zone);
};

export function installedReply(action, result, zone) {
	const reply = originalReply(action, result, zone);
	if (reply?.body?.error === 'firewall_reload_failed' && result.rolledBack === false)
		reply.body.changed = null;
	return reply;
};
