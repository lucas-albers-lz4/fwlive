// SPDX-License-Identifier: Apache-2.0
'use strict';

// Copied beside the prepared current-package worker by test-preflight.sh.
import { readfile, writefile } from 'fs';
import { fixtureUci, observeUci } from './direct.uc';
import { captureToggle } from './preflight.uc';

const dir = ARGV[0], action = ARGV[1], event = ARGV[2];
const uci = fixtureUci(dir);
const result = captureToggle(action, uci, function(expected) {
	assert(event !== 'early', 'unexpected identity read');
	const zone = observeUci(uci, expected);
	if (event === 'race') {
		const path = uci.config + '/firewall';
		const original = readfile(path);
		const changed = replace(original, 'eth9', 'eth8');
		assert(original !== changed && writefile(path, changed) === length(original));
	}
	return event === 'unsupported' ? null : zone.identity;
}, {
	ipv4Log: dir + '/ipv4', ipv6Log: dir + '/ipv6', ipv6Addresses: dir + '/addresses'
});
if (result?.expected) {
	const check = observeUci(uci, result.expected);
	assert(check.identity && check.identity === result.expected.identity);
	delete result.expected.identity;
}
printf('%J', result?.body ?? result);
