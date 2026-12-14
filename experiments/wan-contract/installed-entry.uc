// SPDX-License-Identifier: Apache-2.0
'use strict';

import { transactInstalled } from './lifecycle.uc';
import { installedReply, validZoneSelector } from './installed-map.uc';

const [action, zone, id, name, network, device, section] = ARGV;
const toggle = action === 'enable' || action === 'disable';
assert(toggle ? length(ARGV) === 7 && validZoneSelector(zone) && match(id, /^[a-zA-Z0-9_]+$/) :
       action === 'restore' && length(ARGV) === 1,
       'unexpected WAN transaction arguments');
const expected = toggle ? { id, name, network, device, section } : null;
const result = transactInstalled(action, () =>
	system(['/bin/sh', '-c', 'exec /etc/init.d/firewall reload >&2']) === 0,
	expected);
const reply = installedReply(action, result, zone);
if (!reply) {
	fprintf(stderr, 'Unmapped native WAN outcome: %s\n', result.error ?? 'unexpected result');
	exit(1);
}
if (reply.body)
	printf('%J', reply.body);
exit(reply.status);
