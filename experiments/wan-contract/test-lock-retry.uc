// SPDX-License-Identifier: Apache-2.0
'use strict';

// Acquire the peer lock on an independent open file description. Release
// only when the writer has actually failed its first nonblocking attempt.
import { open, readfile, rename } from 'fs';
import { bumpGeneration } from './state.uc';
import { checkFixture } from './direct.uc';
import { transactFixture } from './lifecycle.uc';

const dir = ARGV[0], action = ARGV[1], mode = ARGV[2];
checkFixture(dir);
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

function retry() {
	assert(++retries == 1, 'retry budget exceeded');
	assert(reloads == (late ? 1 : 0), 'wrong retry phase');
	assert(sprintf('%J', state()) === snapshot, 'state changed before lock');
	started = clock(true);
	if (mode == 'superseded')
		assert(bumpGeneration(dir) === 2, 'advance peer intent');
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
const result = transactFixture(dir, action, reload, retry);
assert(peer.close() && retries == 1, 'missing retry');
const ended = clock(true);
const elapsed = (ended[0] - started[0]) * 1000 + (ended[1] - started[1]) / 1000000;
assert(elapsed >= 950, 'missing retry delay');
printf('%J\n', { result, reloads });
