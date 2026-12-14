// SPDX-License-Identifier: Apache-2.0
'use strict';

// Acquire the peer lock on an independent open file description. Release
// only when the writer has actually failed its first nonblocking attempt.
import { open, readfile, rename } from 'fs';
import { bumpGeneration, fixtureState } from './state.uc';
import { checkFixture } from './direct.uc';
import { transactFixture } from './lifecycle.uc';

const dir = ARGV[0], action = ARGV[1], mode = ARGV[2];
checkFixture(dir);
const budget = ARGV[3] == '5' ? 5 : null;
assert(length(ARGV) == 3 || (length(ARGV) == 4 && budget === 5), 'invalid test budget');
const expected = budget ?? 1;
assert(index(['handoff', 'timeout', 'replace', 'rollback', 'cleanup', 'superseded', 'rollback-timeout', 'cleanup-timeout'], mode) >= 0, 'unknown mode');
const failed = mode == 'rollback-timeout' || mode == 'rollback' || mode == 'superseded';
const late = failed || mode == 'cleanup' || mode == 'cleanup-timeout';
const path = dir + '/lock';
const peer = open(path, 'r+');
assert(peer, 'peer open');
let retries = 0, reloads = 0, snapshot, started;

function state() {
	return map(['config/firewall', 'generation', 'baseline', 'delta/firewall', 'writer/firewall'],
	           (name) => readfile(dir + '/' + name));
}

function hold() {
	assert(peer.lock('xn'), 'peer contention');
	snapshot = sprintf('%J', state());
}

function retry(attempt) {
	assert(++retries === attempt && attempt <= expected, 'retry budget exceeded');
	assert(reloads == (late ? 1 : 0), 'wrong retry phase');
	assert(sprintf('%J', state()) === snapshot, 'state changed before lock');
	if (attempt == 1)
		started = clock(true);
	if (attempt < expected)
		return;
	if (mode == 'superseded')
		assert(bumpGeneration(fixtureState(dir)) === 2, 'advance peer intent');
	if (index(['timeout', 'rollback-timeout', 'cleanup-timeout'], mode) >= 0)
		return;
	if (mode == 'replace') {
		assert(rename(path, path + '.old'), 'move lock');
		const replacement = open(path, 'wx', 0600);
		assert(replacement && replacement.close(), 'replace lock');
	}
	assert(peer.lock('u'), 'release peer');
}

function reload() {
	assert(++reloads == 1, 'extra reload');
	if (late)
		hold();
	return !failed;
}

if (!late)
	hold();
const result = transactFixture(dir, action, reload, retry, budget);
assert(peer.close() && retries == expected, 'missing retry');
const ended = clock(true);
const elapsed = (ended[0] - started[0]) * 1000 + (ended[1] - started[1]) / 1000000;
assert(elapsed >= 950 * expected, 'missing retry delay');
printf('%J\n', { result, reloads });
