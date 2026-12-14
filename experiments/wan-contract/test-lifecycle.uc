// SPDX-License-Identifier: Apache-2.0
'use strict';

import { open, lstat, readfile } from 'fs';
import { cursor } from 'uci';
import { transactFixture } from './lifecycle.uc';

const dir = ARGV[0], action = ARGV[1], mode = ARGV[2];
assert(length(ARGV) == 3 && index(['ok', 'fail', 'hold-ok', 'hold-fail', 'hold-result', 'hold-stage', 'interrupted', 'race-ok', 'race-fail'], mode) >= 0,
       'unexpected arguments');
const raced = mode == 'race-ok' || mode == 'race-fail';

function pauseStage() {
	const file = open(dir + '/stage-ready', 'wx', 0600);
	assert(file && file.close(), 'cannot signal staged delta');
	for (let i = 0; i < 1000 && !lstat(dir + '/resume'); i++)
		sleep(10);
	assert(lstat(dir + '/resume')?.type == 'file', 'stage barrier expired');
}

function operatorCommit() {
	const operator = cursor(dir + '/config', dir + '/delta', dir + '/overrides');
	assert(operator && operator.load('firewall'), 'cannot read committed fixture');
	assert(operator.get('firewall', 'wide', 'log') === (action == 'enable' ? '3' : '2'), 'expected our committed mask');
	assert(operator.set('firewall', 'wide', 'log', '7') && operator.commit('firewall'), 'operator commit failed');
}

function reload() {
	if (mode == 'interrupted')
		exit(44);
	if (raced) {
		const lock = open(dir + '/lock', 'r+');
		assert(lock && lock.lock('xn') && lock.close(), 'reload must run outside the lock');
	}
	const path = dir + '/reloads';
	const info = lstat(path);
	assert(!info || (info.type == 'file' && info.nlink == 1), 'invalid reload fixture');
	const file = open(path, 'a', 0600);
	assert(file && file.write('reload\n') === 7, 'cannot record reload');
	file.close();
	if (mode == 'hold-ok' || mode == 'hold-fail' || mode == 'hold-result') {
		for (let i = 0; i < 1000 && !lstat(dir + '/resume'); i++)
			sleep(10);
		assert(lstat(dir + '/resume')?.type == 'file', 'reload barrier expired');
	}
	if (mode == 'hold-result') {
		const status = readfile(dir + '/resume', 16);
		assert(status === 'ok\n' || status === 'failed\n', 'missing reload status');
		return status === 'ok\n';
	}
	return mode == 'ok' || mode == 'hold-ok' || mode == 'hold-stage' || mode == 'race-ok';
}

printf('%J\n', transactFixture(dir, action, reload, null, null,
	mode == 'hold-stage' ? pauseStage : null, raced ? operatorCommit : null));
