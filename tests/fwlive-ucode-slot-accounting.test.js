'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

// This wrapper uses the common JavaScript/ucode syntax subset. Execute the real
// registration with a controlled defer implementation, not a copy of its logic.
const source = fs.readFileSync(path.join(__dirname, '../experiments/ucode-rpcd/fwlive-prototype.uc'), 'utf8');
function setup(defer) {
	const bus = { defer };
	const registration = vm.runInNewContext(`(function() { ${source}\n})()`, {
		require: () => ({ connect: () => bus }),
		type: value => value === null ? 'null' : typeof value
	});
	return registration.fwlive_ucode_prototype.rules.call;
}
function caller(call) {
	const replies = [];
	const result = call({ reply: value => replies.push(value) });
	return { result, replies };
}
function error(result) { return result?.error; }

test('synchronous failure, missing worker and exception release one slot without replying twice', () => {
	for (const behavior of ['callback', 'missing', 'throw', 'callback-throw']) {
		const callbacks = [];
		let mode = behavior;
		const call = setup((object, method, input, cb) => {
			assert.equal(object, 'fwlive_ucode_prototype_worker');
			assert.equal(method, 'rules');
			assert.equal(Object.keys(input).length, 0);
			if (mode === 'callback' || mode === 'callback-throw') cb(1, null);
			if (mode === 'throw' || mode === 'callback-throw') throw Error('defer failed');
			if (mode !== 'pending') return null;
			callbacks.push(cb);
			return {};
		});
		const failed = caller(call);
		assert.equal(error(failed.result), behavior.startsWith('callback') ? 'prototype_worker_failed' : 'prototype_worker_unavailable');
		assert.equal(failed.replies.length, 0);
		mode = 'pending';
		caller(call); caller(call);
		assert.equal(error(caller(call).result), 'prototype_busy_or_unavailable');
		callbacks[0](0, { rules: {} });
		assert.equal(error(caller(call).result), undefined);
	}
});

test('delayed completion releases once, replies once, and handles failed and invalid replies', () => {
	const callbacks = [];
	const call = setup((object, method, input, cb) => { callbacks.push(cb); return {}; });
	const first = caller(call);
	const second = caller(call);
	assert.equal(error(caller(call).result), 'prototype_busy_or_unavailable');
	callbacks[0](0, { rules: {} });
	callbacks[0](1, null);
	assert.equal(first.replies.length, 1);
	assert.equal(first.replies[0].rules && typeof first.replies[0].rules, 'object');
	caller(call);
	assert.equal(error(caller(call).result), 'prototype_busy_or_unavailable');
	callbacks[1](0, 'invalid');
	assert.equal(error(second.replies[0]), 'prototype_worker_failed');
	const fourth = caller(call);
	callbacks[3](1, null);
	assert.equal(error(fourth.replies[0]), 'prototype_worker_failed');
});
