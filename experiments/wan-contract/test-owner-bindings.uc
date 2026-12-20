// SPDX-License-Identifier: Apache-2.0
'use strict';

// Copied beside the prepared WAN modules in a private host fixture.
import { open } from 'fs';
import { fixtureUci, observeUci } from './direct.uc';
import { checkedIdentity, transactWithState } from './lifecycle.uc';
import { fixtureState } from './state.uc';
import { captureToggle } from './preflight.uc';

const dir = ARGV[0], mode = ARGV[1];
const uci = fixtureUci(dir, true), state = fixtureState(dir);
function check(expected, action) {
	try {
		return checkedIdentity(uci, state, expected, action);
	} catch (e) {
		// installedIdentity() also refuses malformed or mismatched markers.
		return null;
	}
}

// Compare the selected zone's original list elements before authorizing
// a handoff. Never normalize or re-serialize the identity sent to the writer.
function compatible(identity) {
	if (type(identity) !== 'string' || !length(identity) || length(sprintf('%J', identity)) >= 16384)
		return false;
	let zone;
	try {
		zone = json(identity);
	} catch (e) {
		return false;
	}
	if (type(zone) !== 'object' || zone['.type'] !== 'zone')
		return false;
	for (let key in ['network', 'device']) {
		const value = zone[key];
		if (value === null || type(value) === 'string')
			continue;
		if (type(value) !== 'array')
			return false;
		for (let part in value)
			if (type(part) !== 'string' || !length(part) || match(part, /[ \t\r\n]/))
				return false;
	}
	return true;
}

function commit(action, expected) {
	let reloads = 0;
	const result = transactWithState(dir, state, action, () => {
		const peer = open(state.lock, 'r+');
		assert(peer && peer.lock('xn') && peer.close(), 'reload under lock');
		reloads++;
		return true;
	}, null, 0, null, null, expected);
	assert(result.changed === true && !result.error && reloads === 1, sprintf('%J', result));
}

if (mode === 'handoff') {
	// The separate --check path receives the actual CLI binding fields.
	const expected = json(ARGV[2]);
	assert(expected.id === 'wide' && expected.name === 'wan' && expected.section === 'wide');
	const observed = observeUci(uci, expected);
	if (ARGV[3] === 'quoted') {
		assert(observed.error === 'wan_zone_identity_changed' && !check(expected));
	} else if (ARGV[3] === 'empty') {
		const current = check(expected);
		assert(!observed.error && current && !compatible(current), 'empty element passed handoff');
	} else {
		assert(!observed.error && compatible(check(expected)));
	}
} else if (mode === 'restore' || mode === 'probe') {
	if (ARGV[2] != null) {
		// Verify that an identity pinned before the edit would still fail
		// revalidation. No restore transaction is attempted on this input.
		assert(mode === 'probe');
		assert(observeUci(uci, { identity: ARGV[2] }).error === 'wan_zone_identity_changed');
		const fresh = observeUci(uci);
		assert(fresh.identity && !compatible(fresh.identity), 'changed list escaped guard');
	}
	const identity = check(null);
	const accepted = !!identity && length(sprintf('%J', identity)) < 16384;
	if (mode === 'probe') {
		print(!accepted ? 'refused' : compatible(identity) ? 'compatible' : 'ambiguous');
		exit(0);
	}
	assert(accepted && compatible(identity), 'restore refused');
	commit('restore', { identity });
} else {
	assert(mode === 'enable' || mode === 'delegate' || mode === 'empty');
	const capture = captureToggle('enable', uci, check, {
		ipv4Log: dir + '/ipv4', ipv6Log: dir + '/ipv6', ipv6Addresses: dir + '/addresses'
	});
	if (mode === 'empty') {
		assert(capture?.expected?.identity && !compatible(capture.expected.identity),
		       'empty element passed native capture guard');
		exit(0);
	}
	if (mode === 'delegate') {
		assert(capture === null, 'expected explicit delegation');
		exit(0);
	}
	assert(compatible(capture?.expected?.identity), 'expected compatible capture');
	commit('enable', capture.expected);
	assert(observeUci(uci, capture.expected).identity === capture.expected.identity,
	       'ordinary mask commit changed selected identity');
	print(capture.expected.identity);
}
