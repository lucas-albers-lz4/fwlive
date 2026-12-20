// SPDX-License-Identifier: Apache-2.0
'use strict';

// Read-only compatibility decision. Never start a writer on a failed probe.
import { cursor } from 'uci';
import { installedIdentity } from './lifecycle.uc';
import { validZoneSelector } from './installed-map.uc';
import { bindingKind } from './owner-binding.uc';

const action = ARGV[0], zone = ARGV[1], id = ARGV[2];
assert(length(ARGV) === 7 && (action === 'enable' || action === 'disable') &&
	validZoneSelector(zone) && match(id, /^[a-zA-Z0-9_]+$/));

const expected = { id, name: ARGV[3], network: ARGV[4], device: ARGV[5], section: ARGV[6] };
const identity = installedIdentity(expected);
// Keep installed-entry.uc's argument limit. Larger identities stay local.
if (identity && length(sprintf('%J', identity)) < 16384) {
	if (bindingKind(identity) !== 'compatible')
		exit(1);
	print(identity);
	exit(0);
}

// A quoted list item can require the CLI reader. Empty elements cannot
// be distinguished from repeated spaces even by that reader.
const selected = identity ? json(identity) :
	cursor('/etc/config', '/tmp/.uci', '/var/run/uci')?.get_all('firewall', id);
if (!selected || selected['.type'] !== 'zone')
	exit(1);
for (let key in ['network', 'device'])
	if (type(selected[key]) === 'array' && index(selected[key], '') >= 0)
		exit(1);
print('stock');
