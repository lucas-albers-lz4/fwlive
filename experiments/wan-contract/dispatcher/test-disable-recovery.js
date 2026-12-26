// SPDX-License-Identifier: Apache-2.0
'use strict';

// Replay native dispatcher replies in the exported view. Only the status
// transport failure and delivery order are simulated here.
const assert = require('node:assert/strict');
const test = require('node:test');
const { createFwliveView } = require('./lib/load-fwlive-view');
const trace = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));

function text(node) {
	if (node.nodeType === 3) return node.textContent;
	return Array.from(node.childNodes || [], text).join('');
}

test('exported LuCI recovers an interrupted Disable without replaying a write', async () => {
	let release;
	const delayed = new Promise(resolve => { release = resolve; });
	const reads = [trace.enabled, delayed, null, trace.pending, trace.confirmed];
	const writes = [trace.interrupted, trace.retry];
	const calls = [];
	const read = 'fwlive.logging_status';
	const disable = 'fwlive.disable_wan_logging';
	const { view, document } = createFwliveView({
		defaultRpc(method) {
			calls.push(method);
			if (method === disable) return writes.shift();
			const status = reads.shift();
			if (!status) throw new Error('lost status reply');
			return status;
		}
	});
	const bar = document.getElementById('fwlive-logging-bar');
	function action(expected) {
		const buttons = bar.childNodes.filter(node => node.tagName === 'button');
		assert.deepEqual(buttons.map(node => node.getAttribute('data-fwlive-logging-action')),
			[expected], text(bar));
		return buttons[0];
	}

	await view.loadLoggingStatus();
	action('disable');
	const oldRead = view.loadLoggingStatus();
	await view.handleDisableLogging();
	assert.match(text(bar), /WAN logging may have changed/);
	// A queued second click must not write while the outcome is unknown.
	await view.handleDisableLogging();
	await action('refresh')._listeners.click[0]();
	assert.deepEqual(calls, [read, read, disable, read, read]);
	assert.match(text(bar), /Retry Disable/);
	assert.doesNotMatch(text(bar), /logging is off/);

	await action('disable')._listeners.click[0]();
	action('enable');
	assert.doesNotMatch(text(bar), /Retry Disable|unconfirmed|may have changed/);
	release(trace.enabled);
	await oldRead;
	action('enable');
	assert.equal(view.loggingStatus.wan_log, false);
	assert.deepEqual(calls, [read, read, disable, read, read, disable, read]);
});
