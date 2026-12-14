// SPDX-License-Identifier: Apache-2.0
'use strict';

// Use a new, private /tmp/fw1505.XXXXXXXX directory with just a lock file.
import { lstat, lsdir, open, readfile, symlink, unlink } from 'fs';
import { acquire, contentionText } from './lock.uc';
import { withLock, readGeneration, bumpGeneration, readBaseline, saveBaseline, dropBaseline } from './state.uc';
import { readReloadIntent, saveReloadIntent, clearReloadIntent } from './state.uc';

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

// A probe is only needed after a failed attempt with budget remaining.
// Use synthetic messages to exercise different libc or locale wording.
function noProbe() { die('unexpected probe'); }
function noWait() { die('unexpected retry'); }
const available = { lock: () => true };
const denied = { lock: () => false, error: () => 'busy here' };
assert(acquire(available, 5, noWait, noProbe));
assert(!acquire(denied, 0, noWait, noProbe));
for (let value in [null, '', 'other error'])
	assert(!acquire(denied, 5, noWait, () => value));
let attempts = 0, waits = 0, probes = 0;
const changing = {
	lock: () => { attempts++; return false; },
	error: () => attempts == 1 ? 'ocupado' : 'invalid mode'
};
assert(!acquire(changing, 5, () => ++waits, () => { probes++; return 'ocupado'; }));
assert(attempts == 2 && waits == 1 && probes == 1, 'retry after a different error');
assert(contentionText(dir + '/missing') === null, 'unavailable probe');
const sample = contentionText(dir);
assert(type(sample) == 'string' && length(sample), 'missing contention sample');
for (let i = 0; i < 32; i++)
	assert(contentionText(dir) === sample, 'unstable contention probe');
assert(length(lsdir(dir)) == 1, 'probe left a file');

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

	const intent = { generation: 1, action: 'enable', identity: 'zone identity', previous: '002', target: '3', baseline: '002' };
	assert(readReloadIntent(dir) === null);
	put('reload-intent.new', 'incomplete');
	saveReloadIntent(dir, intent);
	assert(!lstat(dir + '/reload-intent.new'));
	assert(sprintf('%J', readReloadIntent(dir)) === sprintf('%J', intent));
	reject(() => clearReloadIntent(dir, 2));
	clearReloadIntent(dir, 1);
	assert(readReloadIntent(dir) === null);
	for (let bad in [{ ...intent, generation: 0 }, { ...intent, action: 'unknown' },
	                 { ...intent, previous: '-2' }, { ...intent, baseline: '3' }])
		reject(() => saveReloadIntent(dir, bad));
	put('reload-intent', '{}\n');
	reject(() => readReloadIntent(dir));
	assert(unlink(dir + '/reload-intent'));
	assert(symlink('missing', dir + '/reload-intent'));
	reject(() => readReloadIntent(dir));
	assert(unlink(dir + '/reload-intent'));
	assert(symlink('missing', dir + '/reload-intent.new'));
	reject(() => saveReloadIntent(dir, intent));
	assert(unlink(dir + '/reload-intent.new'));

	const binding = { name: 'wan', network: 'wan', device: 'eth9', section: 'wide' };
	for (let invalid in [null, 'wide', {}, { name: 'wan', section: '-' }]) {
		reject(() => readBaseline(dir, invalid));
		reject(() => saveBaseline(dir, '2', invalid));
	}
	for (let field in ['name', 'network', 'device', 'section']) {
		for (let value in [2, null, 'x\ry', 'x\ny', 'x' + chr(0) + 'y']) {
			const bad = { ...binding };
			bad[field] = value;
			reject(() => saveBaseline(dir, '2', bad));
		}
	}
	reject(() => saveBaseline(dir, '2', { ...binding, name: '' }));
	for (let section in ['', '@zone[0]', 'a-b', '--', 'a.b', 'a b'])
		reject(() => saveBaseline(dir, '2', { ...binding, section }));

	const anonymous = { name: 'internet', network: 'wan wan6', device: 'eth9 ppp+', section: '-' };
	assert(saveBaseline(dir, '02', anonymous));
	const expected = 'FWLIVE_WAN_LOG_BASELINE_V2\ninternet\nwan wan6\neth9 ppp+\n-\n02\n';
	assert(readfile(dir + '/baseline') === expected, 'anonymous marker spelling');
	for (let changed in [{ ...anonymous, name: 'external' }, { ...anonymous, network: 'wan6 wan' },
	                    { ...anonymous, device: 'eth9  ppp+' }, { ...anonymous, section: 'wide' }]) {
		reject(() => readBaseline(dir, changed));
		reject(() => dropBaseline(dir, '02', changed));
		assert(readfile(dir + '/baseline') === expected, 'removed another binding');
	}
	assert(readBaseline(dir, anonymous) === '02' && dropBaseline(dir, '02', anonymous));
	const empty = { name: 'wan', network: '', device: '', section: 'WAN_12' };
	assert(saveBaseline(dir, '', empty) && readBaseline(dir, empty) === '');
	assert(readfile(dir + '/baseline') === 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\n\n\nWAN_12\n\n');
	assert(dropBaseline(dir, '', empty));

	assert(readBaseline(dir, binding) === null);
	const prefix = 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\nwide\n';
	for (let mask in ['', '0', '2', '4', '6', '08', '0000000000', '0000000010', '4294967296', '9999999998']) {
		assert(saveBaseline(dir, mask, binding) && readBaseline(dir, binding) === mask);
		assert(readfile(dir + '/baseline') === prefix + mask + '\n', 'baseline spelling changed');
		reject(() => saveBaseline(dir, mask, binding));
		reject(() => dropBaseline(dir, mask === '' ? '0' : '', binding));
		if (mask === '08')
			reject(() => dropBaseline(dir, '8', binding));
		assert(dropBaseline(dir, mask, binding) && readBaseline(dir, binding) === null);
	}
	for (let mask in [null, 2, false])
		reject(() => saveBaseline(dir, mask, binding));
	for (let mask in ['1', '03', '9999999999', '00000000000', '-2', '+2', '2 ', ' 2', '2.0',
	                  '2\n', '2\r', '2' + chr(0), '2' + chr(0) + '4', '０']) {
		reject(() => saveBaseline(dir, mask, binding));
		put('baseline', prefix + mask + '\n');
		reject(() => readBaseline(dir, binding));
		assert(unlink(dir + '/baseline'));
	}
	for (let data in [prefix, prefix + '2', prefix + '2\nextra\n']) {
		put('baseline', data);
		reject(() => readBaseline(dir, binding));
		assert(unlink(dir + '/baseline'));
	}
	put('baseline.legacy', '2\n');
	reject(() => saveBaseline(dir, '2', binding));
	assert(unlink(dir + '/baseline.legacy'));
	put('baseline', 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth8\nwide\n2\n');
	reject(() => readBaseline(dir, binding));
	reject(() => dropBaseline(dir, '2', binding));
	assert(unlink(dir + '/baseline'));
	assert(symlink('missing', dir + '/baseline'));
	reject(() => saveBaseline(dir, '2', binding));
	assert(unlink(dir + '/baseline'));
	return 42;
});
assert(result === 42 && withLock(dir, () => true) && length(lsdir(dir)) == 1, 'state cleanup');
print('PASS private WAN state, contention, generation and marker guards\n');
