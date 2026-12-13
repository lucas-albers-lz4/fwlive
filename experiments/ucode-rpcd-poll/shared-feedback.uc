// SPDX-License-Identifier: Apache-2.0
'use strict';

// Disposable lab only. The harness provisions a private directory with a stable
// lock file and a separate, atomically replaced state file.
import { lstat, open, readfile, rename, unlink } from 'fs';
import { MAX_LINES } from './poll-contract.uc';
import { recordPoll } from './adaptive.uc';

function snapshot(path) {
	const raw = readfile(path, 1025);
	if (raw === 'null')
		return null; // explicit initial state
	assert(type(raw) == 'string' && length(raw) <= 1024 && index(raw, chr(0)) < 0, 'invalid state bytes');
	const state = json(raw);
	assert(type(state) == 'object' && length(keys(state)) == 7 &&
	       type(state.duration_ms) == 'int' && state.duration_ms >= 0 &&
	       index(['cold', 'cool', 'warm', 'hot'], state.bucket) >= 0 &&
	       state.completed_cs === 1 && state.shed === (state.bucket == 'hot' ? 1 : 0) &&
	       state.warm_halved === (state.bucket == 'warm' ? 1 : 0), 'invalid poll state');
	for (let value in [state.limit, state.recovery_limit])
		assert(type(value) == 'int' && value > 0 && value <= MAX_LINES, 'invalid poll cap');
	return state;
}

function publish(path, state) {
	const data = sprintf('%J', state);
	const temp = path + '.new';
	// Only the lock holder reaches here. A previous writer may have exited
	// after creating its temporary file but before renaming it.
	if (lstat(temp)?.type == 'file' && !unlink(temp))
		return false;
	const file = open(temp, 'wx', 0600);
	if (!file)
		return false;
	// fs.flush() reports opposite success values on two host builds.
	// Close, then verify every byte before replacing the last good state.
	const written = file.write(data) === length(data);
	file.close();
	if (written && readfile(temp, length(data) + 1) === data && rename(temp, path))
		return true;
	unlink(temp);
	return false;
}

export function sharedFeedback(dir) {
	const info = lstat(dir);
	const path = dir + '/state';
	const lockPath = dir + '/lock';
	assert(info?.type == 'directory' && (info.mode & 077) == 0 &&
	       lstat(path)?.type == 'file' && lstat(lockPath)?.type == 'file', 'expected private fixture');
	return {
		// Planning can read either complete generation. No lock spans log I/O.
		snapshot: () => snapshot(path),
		complete: function(plan, ms, tryOnce) {
			if (type(ms) != 'int' || ms < 0)
				return 'no-clock';

			const lock = open(lockPath, 'r+');
			if (!lock)
				return 'unavailable';
			let status = 'busy';
			try {
				for (let attempt = 0; attempt <= 10; attempt++) {
					if (lock.lock('xn')) {
						const current = snapshot(path);
						const next = recordPoll(current, plan, ms);
						status = next === current ? 'unchanged' :
						         publish(path, next) ? 'published' : 'unavailable';
						break;
					}
					if (tryOnce)
						break;
					if (attempt < 10)
						sleep(5);
				}
			} catch (e) {
				status = 'unavailable';
			}
			lock.close();
			return status;
		}
	};
};
