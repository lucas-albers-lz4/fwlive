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
for (let invalid in [-1, 6, '1', true, 1.5])
	reject(() => withLock(dir, () => true, null, invalid));
const result = withLock(dir, () => {
	assert(withLock(dir, () => true, () => die('zero budget retried'), 0).error == 'lock_failed', 'zero budget');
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

	assert(readBaseline(dir) === null);
	for (let mask in [2, 4, 6]) {
		assert(saveBaseline(dir, mask) && readBaseline(dir) === mask);
		reject(() => saveBaseline(dir, mask));
		reject(() => dropBaseline(dir, mask == 2 ? 4 : 2));
		assert(dropBaseline(dir, mask) && readBaseline(dir) === null);
	}
	reject(() => saveBaseline(dir, 3));
	put('baseline.legacy', '2\n');
	reject(() => saveBaseline(dir, 2));
	assert(unlink(dir + '/baseline.legacy'));
	put('baseline', 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth8\nwide\n2\n');
	reject(() => readBaseline(dir));
	reject(() => dropBaseline(dir, 2));
	assert(unlink(dir + '/baseline'));
	assert(symlink('missing', dir + '/baseline'));
	reject(() => saveBaseline(dir, 2));
	assert(unlink(dir + '/baseline'));
	return 42;
});
assert(result === 42 && withLock(dir, () => true) && length(lsdir(dir)) == 1, 'state cleanup');
print('PASS private WAN state, contention, generation and marker guards\n');
