// SPDX-License-Identifier: Apache-2.0
'use strict';

// Copied beside the view harness by test-integration.py. All status
// responses come from the private assembled worker.
const assert = require('node:assert/strict');
const { createFwliveView } = require('./lib/load-fwlive-view');
const cases = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));
const { view, document } = createFwliveView();

function inspect(node, actions) {
	if (node.nodeType === 3) return node.textContent;
	const action = node.getAttribute && node.getAttribute('data-fwlive-logging-action');
	if (action === 'enable' || action === 'disable') actions.push(action);
	return Array.from(node.childNodes || [], (child) => inspect(child, actions)).join('');
}

for (const [label, status, expected] of cases) {
	view.loggingStatus = status;
	view.updateLoggingToolbarUi();
	view.updateEmptyStateUi();
	for (const id of ['fwlive-logging-bar', 'fwlive-empty']) {
		const actions = [];
		const text = inspect(document.getElementById(id), actions);
		const notice =
			'To enable logging, keep firewall settings and pending edits within 256 KiB.';
		assert.equal(text.includes(notice), expected === 'size', label + ' ' + id + ' ' + text);
		assert.equal(text.includes('firewall reload is unconfirmed'), expected === 'retry');
		if (expected === 'disable') assert.doesNotMatch(text, /Retry Disable/);
		if (id === 'fwlive-logging-bar' && expected === 'retry') {
			assert.deepEqual(actions, ['disable']);
			assert.match(text, /Retry Disable/);
		} else if (id === 'fwlive-logging-bar')
			assert.deepEqual(
				actions,
				['enable', 'disable'].includes(expected) ? [expected] : [],
				label
			);
		else if (expected !== 'enable') assert.deepEqual(actions, [], label);
	}
	console.log('PASS size notice', label);
}
