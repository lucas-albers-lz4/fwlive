// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host lab only. The caller owns a private fixture directory and holds
// withLock() across each state transition. Never replace the lock inode.
import { lstat, lsdir, open, readfile, rename, unlink } from 'fs';
import { acquire, contentionText } from './lock.uc';

const MAX_GENERATION = 2147483646;
const PREFIX = 'FWLIVE_WAN_LOG_BASELINE_V2\n';
const RELOAD_INTENT_LIMIT = 32768;

function info(dir, name) {
	const entry = lstat(dir + '/' + name);
	if (!entry) {
		// lstat also returns null on errors. Confirm absence independently.
		const files = lsdir(dir, name);
		assert(type(files) == 'array' && !length(files), 'cannot inspect fixture state');
		return null;
	}
	assert(entry.type == 'file' && entry.nlink == 1 && !(entry.mode & 077), 'invalid state file');
	return entry;
}

// Host fixture only. Retry contention on the same descriptor, never a
// setup error or the transaction itself. Unrecognized fs errors stop.
export function withLock(dir, fn, onRetry, retries) {
	retries = retries ?? (onRetry != null ? 1 : 0);
	const entry = info(dir, 'lock');
	assert(entry, 'expected existing fixture lock');
	const lock = open(dir + '/lock', 'r+');
	assert(lock, 'cannot open fixture lock');
	let result;
	try {
		if (acquire(lock, retries, onRetry, () => contentionText(dir))) {
			const current = info(dir, 'lock');
			assert(current && current.inode === entry.inode &&
			       current.dev.major === entry.dev.major && current.dev.minor === entry.dev.minor,
			       'fixture lock changed');
			result = fn();
		} else {
			result = { error: 'lock_failed' };
		}
	} catch (e) {
		lock.close();
		die(e.message);
	}
	assert(lock.close(), 'cannot close fixture lock');
	return result;
};

function readState(dir, name, limit) {
	const entry = info(dir, name);
	if (!entry)
		return null;
	assert(entry.size > 0 && entry.size <= limit, 'invalid state size');
	const data = readfile(dir + '/' + name, limit + 1);
	assert(type(data) == 'string' && length(data) == entry.size, 'incomplete state read');
	return data;
}

// Callers hold the lock. The older ucode fs module inverts flush() success,
// so verify the bytes after close.
function publish(dir, name, data) {
	const tmp = name + '.new';
	const path = dir + '/' + tmp;
	const file = open(path, 'wx', 0600);
	assert(file, 'cannot create private state file');
	const written = file.write(data) === length(data);
	const closed = file.close();
	try {
		assert(written && closed && readState(dir, tmp, length(data)) === data, 'state write failed');
		assert(rename(path, dir + '/' + name), 'state publication failed');
	} catch (e) {
		unlink(path);
		die(e.message);
	}
}

export function readGeneration(dir) {
	const data = readState(dir, 'generation', 11);
	if (data === null)
		return 0;
	const n = int(data, 10);
	assert(type(n) == 'int' && n >= 0 && n <= MAX_GENERATION &&
	       (data === '' + n || data === n + '\n'), 'invalid generation');
	return n;
};

export function bumpGeneration(dir) {
	const next = readGeneration(dir) + 1;
	assert(next <= MAX_GENERATION, 'generation exhausted');
	publish(dir, 'generation', next + '\n');
	return next;
};

function validMask(raw) {
	return type(raw) == 'string' && (raw === '' || match(raw, /^[0-9]{1,10}$/));
}

function reloadIntentBytes(plan) {
	assert(type(plan) == 'object', 'invalid reload intent');
	const generation = plan.generation, action = plan.action, identity = plan.identity;
	const previous = plan.previous, target = plan.target, baseline = plan.baseline;
	assert(type(generation) == 'int' && generation > 0 && generation <= MAX_GENERATION &&
	       index(['enable', 'disable', 'restore'], action) >= 0 &&
	       type(identity) == 'string' && length(identity) > 0 &&
	       validMask(previous) && validMask(target) &&
	       (baseline === null || (validMask(baseline) && !(int(baseline || '0', 10) & 1))),
	       'invalid reload intent');
	const data = sprintf('%J', { generation, action, identity, previous, target, baseline }) + '\n';
	assert(length(data) <= RELOAD_INTENT_LIMIT, 'oversized reload intent');
	return data;
}

export function readReloadIntent(dir) {
	const data = readState(dir, 'reload-intent', RELOAD_INTENT_LIMIT);
	if (data === null)
		return null;
	const intent = json(data);
	assert(data === reloadIntentBytes(intent), 'invalid reload intent encoding');
	return intent;
};

export function saveReloadIntent(dir, plan) {
	const data = reloadIntentBytes(plan);
	// A terminated publisher may leave its unfinished temporary file.
	// The committed record remains the only source of recovery state.
	if (info(dir, 'reload-intent.new'))
		assert(unlink(dir + '/reload-intent.new'), 'cannot remove unfinished reload intent');
	publish(dir, 'reload-intent', data);
};

export function clearReloadIntent(dir, generation) {
	assert(readReloadIntent(dir)?.generation === generation, 'reload intent changed');
	assert(unlink(dir + '/reload-intent'), 'cannot clear reload intent');
};

function markerPrefix(binding) {
	// V2 stores one field per line. Keep list order and spacing exactly
	// as supplied by the caller, including empty network or device lines.
	assert(type(binding) == 'object', 'expected zone binding');
	for (let field in ['name', 'network', 'device', 'section']) {
		const value = binding[field];
		assert(type(value) == 'string' && index(value, chr(0)) < 0 &&
		       index(value, '\r') < 0 && index(value, '\n') < 0, 'invalid zone binding');
	}
	assert(length(binding.name) > 0, 'empty zone name');
	assert(binding.section === '-' || match(binding.section, /^[a-zA-Z0-9_]+$/), 'invalid section');
	return PREFIX + binding.name + '\n' + binding.network + '\n' +
	       binding.device + '\n' + binding.section + '\n';
}

function baselineBytes(mask, binding) {
	// Keep the original spelling. The empty field means unset, not zero.
	assert(type(mask) == 'string' && index(mask, chr(0)) < 0 &&
	       (mask === '' || match(mask, /^[0123456789]{0,9}[02468]$/)), 'unsupported baseline mask');
	return markerPrefix(binding) + mask + '\n';
}

export function hasBaseline(dir) {
	assert(!info(dir, 'baseline.legacy'), 'legacy baseline present');
	return !!info(dir, 'baseline');
};

export function readBaseline(dir, binding) {
	const prefix = markerPrefix(binding);
	if (!hasBaseline(dir))
		return null;
	const data = readState(dir, 'baseline', length(prefix) + 11);
	if (data === null)
		return null;
	assert(length(data) > length(prefix), 'missing baseline field');
	const mask = substr(data, length(prefix), length(data) - length(prefix) - 1);
	assert(data === baselineBytes(mask, binding), 'invalid baseline');
	return mask;
};

export function saveBaseline(dir, mask, binding) {
	assert(readBaseline(dir, binding) === null, 'existing baseline');
	publish(dir, 'baseline', baselineBytes(mask, binding));
	return true;
};

export function dropBaseline(dir, mask, binding) {
	const data = baselineBytes(mask, binding);
	assert(readBaseline(dir, binding) === mask && readfile(dir + '/baseline', length(data) + 1) === data,
	       'baseline mismatch');
	assert(unlink(dir + '/baseline'), 'cannot remove baseline');
	return true;
};
