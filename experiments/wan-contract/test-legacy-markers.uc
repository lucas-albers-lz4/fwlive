// SPDX-License-Identifier: Apache-2.0
'use strict';

// Installed preflight with private configuration/state and a stub reload.
import { open, readfile, writefile, rename } from 'fs';
import { cursor } from 'uci';
import { fixtureUci } from './direct.uc';
import { fixtureState, readReloadIntent, bumpGeneration } from './state.uc';
import { checkedIdentity, transactWithState } from './lifecycle.uc';
import { installedReply } from './installed-map.uc';
import { captureToggle } from './preflight.uc';

const dir = ARGV[0], action = ARGV[1], event = ARGV[2];
const uci = fixtureUci(dir, true), state = fixtureState(dir);
const request = captureToggle(action, uci, (expected, method) =>
	checkedIdentity(uci, state, expected, method), {
	ipv4Log: dir + '/ipv4', ipv6Log: dir + '/ipv6', ipv6Addresses: dir + '/addresses'
});
if (event === 'fallback') {
	assert(!request, 'expected pre-transaction fallback');
	exit(0);
}
if (request?.body) {
	printf('%J', request.body);
	exit(0);
}
assert(request?.expected?.legacy, 'legacy request did not use native preflight');

function replaceMarker() {
	const data = readfile(state.legacy);
	assert(writefile(state.legacy + '.replace', data) === length(data));
	assert(rename(state.legacy + '.replace', state.legacy));
}

if (event === 'before-lock')
	replaceMarker();
const afterStage = event === 'stage' ? replaceMarker : null;
const reply = transactWithState(dir, state, action, () => {
	const peer = open(state.lock, 'r+');
	assert(peer && peer.lock('xn') && peer.close(), 'reload under lock');
	const intent = readReloadIntent(state);
	assert(intent.action === 'disable' && intent.baseline === null);
	assert(writefile(dir + '/reloads', 'reload\n') === 7);
	if (event === 'marker')
		replaceMarker();
	if (event === 'v2')
		assert(writefile(state.baseline, 'operator\n') === 9);
	if (event === 'generation')
		bumpGeneration(state);
	if (index(event, 'operator-') === 0) {
		const operator = cursor(uci.config, uci.observer, uci.overrides);
		const id = request.expected.id;
		assert(operator.load('firewall') && operator.get('firewall', id, 'log') === '2');
		if (event === 'operator-ordinal')
			assert(operator.reorder('firewall', 'local', 0));
		if (event === 'operator-rebind')
			assert(operator.set('firewall', id, 'device', 'eth8'));
		if (event === 'operator-input')
			assert(operator.set('firewall', id, 'input', 'DROP'));
		assert(operator.set('firewall', id, 'log', '3') && operator.commit('firewall'));
	}
	if (event === 'intent' || event === 'intent-success' || event === 'operator-compete') {
		const competing = sprintf('%J', { ...intent, action: 'enable' }) + '\n';
		assert(writefile(state.intent, competing) === length(competing));
	}
	return event === 'ok' || event === 'intent-success' || (index(event, 'operator-') === 0 && event !== 'operator-fail');
}, null, 0, afterStage, null, request.expected);
const mapped = installedReply(action, reply, request.zone);
assert(mapped?.body, sprintf('%J', reply));
printf('%J', mapped.body);
