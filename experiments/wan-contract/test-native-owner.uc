// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host worker only. Both routes use the same private libuci transaction.
import { open, rename, unlink } from 'fs';
import { fixtureUci } from './direct.uc';
import { checkedIdentity, transactWithState } from './lifecycle.uc';
import { fixtureState } from './state.uc';
import { installedReply } from './installed-map.uc';
import { captureToggle } from './preflight.uc';
import { runToggle } from './native-owner.uc';

const dir = ARGV[0], route = ARGV[1], action = ARGV[2], event = ARGV[3];
const uci = fixtureUci(dir, true), state = fixtureState(dir);
const proc = { ipv4Log: dir + '/ipv4', ipv6Log: dir + '/ipv6', ipv6Addresses: dir + '/addresses' };
const trace = open(dir + '/trace', 'wx', 0600);
assert(trace && (route === 'control' || route === 'owner'));
assert(action === 'enable' || action === 'disable');

function mark(name) {
	assert(trace.write(name + '\n') === length(name) + 1 && trace.flush());
}

function check(expected, method) {
	if (event === 'capture-throw')
		die('capture interrupted');
	return checkedIdentity(uci, state, expected, method);
}

function reload() {
	const peer = open(state.lock, 'r+');
	assert(peer && peer.lock('xn') && peer.close(), 'lock held during reload');
	mark('reload');
	return event !== 'rollback';
}

function transaction(method, expected) {
	mark('handoff');
	assert(method === action && expected.identity);
	if (event === 'legacy' || event === 'replace')
		assert(expected.legacy && expected.selector === 'wide');
	if (event === 'pending' || event === 'busy' || event === 'clear')
		assert(expected.staged);

	// A second open description holds the actual fixture lock. Mutate
	// only after capture has completed and the owner has tried to lock.
	const wait = index(['policy', 'mask', 'reshape', 'replace', 'clear'], event) >= 0;
	let peer;
	if (wait || event === 'busy') {
		peer = open(state.lock, 'r+');
		assert(peer && peer.lock('xn'));
	}
	function edit() {
		mark('retry');
		if (event === 'clear')
			assert(unlink(uci.observer + '/firewall'));
		else if (event === 'replace')
			assert(rename(dir + '/after', state.legacy));
		else
			assert(rename(dir + '/after', uci.config + '/firewall'));
		assert(peer.close());
	}
	const result = transactWithState(dir, state, action, reload,
		wait ? edit : null, wait ? 1 : 0, null, null, expected);
	if (event === 'busy')
		assert(peer.close());
	if (event === 'lost')
		die('lost reply after the transaction returned');
	if (event === 'unmapped')
		return { unexpected: true };
	return result;
}

// Model preflight-entry.uc with fixture paths and a stub reload. The caller
// runs this control through the real shell toggle adapter.
if (route === 'control') {
	const capture = captureToggle(action, uci, check, proc);
	if (capture === null)
		print('fallback');
	else if (capture.body)
		printf('%J', capture.body);
	else {
		const result = transaction(action, capture.expected);
		printf('%J', installedReply(action, result, capture.zone)?.body ?? {
			ok: false, changed: false, wan_zone: capture.zone, error: 'rollback_tracking_failed'
		});
	}
} else {
	const result = runToggle(action, uci, proc, check, transaction);
	printf('%J', result);
}
