// SPDX-License-Identifier: Apache-2.0
'use strict';

// Use a new, private /tmp/fw1505.XXXXXXXX directory with just a lock file.
import { lstat, lsdir, open, readfile, symlink, unlink } from 'fs';
import { withLock, readGeneration, bumpGeneration, readBaseline, saveBaseline, dropBaseline } from './state.uc';

const dir = ARGV[0];
assert(type(dir) == 'string' && match(dir, /^\/tmp\/fw1505\.[a-zA-Z0-9]{8}(\/state)?$/) &&
       lstat(dir)?.type == 'directory' && !(lstat(dir).mode & 077) &&
       length(lsdir(dir)) == 1 && lstat(dir + '/lock')?.type == 'file', 'expected fresh fixture');

function reject(fn) {
	try { fn(); } catch (e) { return; }
	die('expected rejection');
}

function put(name, data) {
	const file = open(dir + '/' + name, 'wx', 0600);
	assert(file && file.write(data) === length(data) && file.close(), 'fixture write failed');
}

reject(() => withLock(dir, () => die('test exception')));
const result = withLock(dir, () => {
	assert(withLock(dir, () => die('reentered lock')).error == 'lock_failed', 'lock contention');
	assert(readGeneration(dir) === 0 && bumpGeneration(dir) === 1 && readGeneration(dir) === 1, 'generation');
	put('generation.new', 'left behind');
	reject(() => bumpGeneration(dir));
	assert(readGeneration(dir) === 1 && readfile(dir + '/generation.new') === 'left behind', 'generation clobbered');
	assert(unlink(dir + '/generation.new') && unlink(dir + '/generation'));
	put('generation', '2147483645\n');
	assert(bumpGeneration(dir) === 2147483646, 'last generation');
	reject(() => bumpGeneration(dir));
	assert(readGeneration(dir) === 2147483646 && unlink(dir + '/generation'), 'generation wrapped');
	for (let data in ['01\n', '-1', '2147483647', '2\n\n', '2' + chr(0)]) {
		put('generation', data);
		reject(() => readGeneration(dir));
		assert(unlink(dir + '/generation'));
	}

	assert(readBaseline(dir, 'wide') === null);
	const prefix = 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\nwide\n';
	for (let mask in ['', '0', '2', '4', '6', '08', '0000000000', '0000000010', '4294967296', '9999999998']) {
		assert(saveBaseline(dir, mask, 'wide') && readBaseline(dir, 'wide') === mask);
		assert(readfile(dir + '/baseline') === prefix + mask + '\n', 'baseline spelling changed');
		reject(() => saveBaseline(dir, mask, 'wide'));
		reject(() => dropBaseline(dir, mask === '' ? '0' : '', 'wide'));
		if (mask === '08')
			reject(() => dropBaseline(dir, '8', 'wide'));
		assert(dropBaseline(dir, mask, 'wide') && readBaseline(dir, 'wide') === null);
	}
	for (let mask in [null, 2, false])
		reject(() => saveBaseline(dir, mask, 'wide'));
	for (let mask in ['1', '03', '9999999999', '00000000000', '-2', '+2', '2 ', ' 2', '2.0',
	                  '2\n', '2\r', '2' + chr(0), '2' + chr(0) + '4', '０']) {
		reject(() => saveBaseline(dir, mask, 'wide'));
		put('baseline', prefix + mask + '\n');
		reject(() => readBaseline(dir, 'wide'));
		assert(unlink(dir + '/baseline'));
	}
	for (let data in [prefix, prefix + '2', prefix + '2\nextra\n']) {
		put('baseline', data);
		reject(() => readBaseline(dir, 'wide'));
		assert(unlink(dir + '/baseline'));
	}
	put('baseline.legacy', '2\n');
	reject(() => saveBaseline(dir, '2', 'wide'));
	assert(unlink(dir + '/baseline.legacy'));
	put('baseline', 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth8\nwide\n2\n');
	reject(() => readBaseline(dir, 'wide'));
	reject(() => dropBaseline(dir, '2', 'wide'));
	assert(unlink(dir + '/baseline'));
	assert(symlink('missing', dir + '/baseline'));
	reject(() => saveBaseline(dir, '2', 'wide'));
	assert(unlink(dir + '/baseline'));
	return 42;
});
assert(result === 42 && withLock(dir, () => true) && length(lsdir(dir)) == 1, 'state cleanup');
print('PASS private WAN state, contention, generation and marker guards\n');
