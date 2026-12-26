// SPDX-License-Identifier: Apache-2.0
// Use the private owner export. No router or DOM needed.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const resources = path.join(process.argv[2], 'applications/luci-app-fwlive/htdocs/luci-static/resources');
const source = fs.readFileSync(path.join(resources, 'view/status/fwlive.js'), 'utf8');

async function scenario(mode) {
	let pending, timer, writes = 0, reads = 0;
	const view = vm.runInNewContext('(function(){' + source + '\n})()', {
		constants: {},
		L: { hasViewPermission: () => mode !== 'read-only' },
		view: { extend: obj => obj },
		rpc: { declare: () => () => {} },
		_: text => text,
		setTimeout(fn, delay) {
			assert.equal(delay, 8000);
			timer = fn;
			return 1;
		},
		clearTimeout(id) {
			assert.equal(id, 1);
			timer = null;
		}
	});
	const updates = [];
	view.updateLoggingToolbarUi = () => updates.push(view.loggingWaiting);
	view.updateEmptyStateUi = () => {};
	let outcome;
	view.loadLoggingStatus = async (_epoch, result) => {
		reads++;
		outcome = result;
	};
	const opts = {
		initialUi() {},
		call() {
			writes++;
			if (mode === 'read-only') return Promise.resolve({ ok: true });
			return new Promise((resolve, reject) => { pending = { resolve, reject }; });
		},
		successNotice: () => 'done',
		failureNotice: () => 'refused',
		catchNotice: () => 'unknown'
	};
	const result = view.runLoggingToggle(opts);
	if (mode === 'read-only') {
		assert.equal(timer, undefined);
		assert.equal(writes, 0);
		await result;
		assert.equal(reads, 0);
		assert.equal(writes, 0);
		console.log('PASS waiting notice', mode);
		return;
	}
	assert.equal(typeof timer, 'function');
	if (mode !== 'fast') {
		view.viewDisposed = mode === 'disposed';
		timer();
		if (!view.viewDisposed) {
			assert.deepEqual(updates, ['Still waiting for the router to confirm the WAN logging change.']);
			assert.equal(view.loggingNotice, '');
		} else assert.equal(updates.length, 0);
	}
	await view.runLoggingToggle(opts);
	assert.equal(writes, 1);
	if (mode === 'lost') pending.reject(new Error('lost'));
	else pending.resolve({ ok: mode !== 'refused' });
	await result;
	assert.equal(reads, 1);
	assert.equal(writes, 1);
	assert.equal(timer, null);
	assert.ok(!view.loggingWaiting && !view.loggingBusy);
	assert.equal(outcome.text, mode === 'lost' ? 'unknown' : mode === 'refused' ? 'refused' : 'done');
	console.log('PASS waiting notice', mode);
}

(async () => {
	for (const mode of ['read-only', 'fast', 'slow', 'lost', 'refused', 'disposed']) await scenario(mode);
})().catch(err => { console.error(err); process.exitCode = 1; });
