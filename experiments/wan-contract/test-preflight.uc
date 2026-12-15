// SPDX-License-Identifier: Apache-2.0
'use strict';

// Copied beside the prepared current-package worker by test-preflight.sh.
import { open, readfile, writefile, unlink } from 'fs';
import { fixtureUci, observeUci } from './direct.uc';
import { checkedIdentity, transactWithState } from './lifecycle.uc';
import { fixtureState } from './state.uc';
import { installedReply } from './installed-map.uc';
import { captureToggle } from './preflight.uc';

const dir = ARGV[0], action = ARGV[1], event = ARGV[2];
const uci = fixtureUci(dir, true), state = fixtureState(dir);
const result = captureToggle(action, uci, function(expected) {
	assert(event !== 'early', 'unexpected identity read');
	let identity;
	try {
		identity = checkedIdentity(uci, state, expected);
	} catch (e) {
		assert(event === 'legacy' && index(e.message, 'legacy baseline present') >= 0, e.message);
		return null;
	}
	if (event === 'delta-race') {
		const path = uci.observer + '/firewall';
		const original = readfile(path);
		const changed = replace(original, 'DROP', 'KEEP');
		assert(original !== changed && writefile(path, changed) === length(original));
	}
	if (event === 'race') {
		const path = uci.config + '/firewall';
		const original = readfile(path);
		const changed = replace(original, 'eth9', 'eth8');
		assert(original !== changed && writefile(path, changed) === length(original));
	}
	return event === 'unsupported' ? null : identity;
}, {
	ipv4Log: dir + '/ipv4', ipv6Log: dir + '/ipv6', ipv6Addresses: dir + '/addresses'
});
if (result?.expected?.staged) {
	assert(observeUci(uci, result.expected).error === 'firewall_changes_pending');
	const clear = event === 'clear' || event === 'rebind';
	const peer = open(state.lock, 'r+');
	assert(peer && (!clear || peer.lock('xn')));
	let retries = 0, reloads = 0;
	const retry = () => {
		assert(++retries === 1 && unlink(uci.observer + '/firewall') && peer.lock('u'));
	};
	const reply = transactWithState(dir, state, action, () => {
		assert(peer.lock('xn') && peer.lock('u'), 'reload under lock');
		reloads++;
		return true;
	}, clear ? retry : null, clear ? 1 : 0, null, null, result.expected);
	assert(peer.close() && retries === (clear ? 1 : 0));
	assert(reloads === (event === 'clear' ? 1 : 0), 'unexpected reload count');
	const mapped = installedReply(action, reply, result.zone);
	assert(mapped?.body, sprintf('%J', reply));
	printf('%J', mapped.body);
	exit(0);
}
if (result?.expected) {
	const check = observeUci(uci, result.expected);
	assert(check.identity && check.identity === result.expected.identity);
	delete result.expected.identity;
}
printf('%J', result?.body ?? result);
