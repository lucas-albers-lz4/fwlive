// SPDX-License-Identifier: Apache-2.0
'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { createFwliveView } = require('../../../tests/lib/load-fwlive-view');
const { loadFwliveModule } = require('../../../tests/lib/load-fwlive-module');

const rulesUnavailable = {
	backend: 'unknown', rules: {}, targets: {}, target_folds: {}, truncated: false,
	error: 'rules_unavailable'
};
const resolveUnavailable = { names: {}, error: 'resolve_unavailable' };

for (const outcome of ['reply', 'rejection']) {
	test(`rules ${outcome} snapshot behavior`, async () => {
		const { view } = createFwliveView({
			rpcMocks: {
				'fwlive.rules': async () => {
					if (outcome === 'rejection') throw new Error('rpcd unavailable');
					return rulesUnavailable;
				}
			}
		});
		const rules = { 'lan-traffic': 'LAN Traffic' };
		const targets = { 'lan-traffic': 'ACCEPT' };
		const folds = { 'lan-traffic': true };
		view.rulesMap = rules;
		view.ruleTargets = targets;
		view.ruleTargetFolds = folds;
		view.rulesMapTruncated = true;
		view.firewallBackend = 'nft';
		view.updateBackendUi = () => {};
		await view.loadRulesMap();
		assert.equal(view.lastRulesError, 'rules_unavailable');
		assert.ok(view.nextRulesRetryAt > view.nowMs());
		if (outcome === 'reply') {
			assert.equal(view.rulesMap, rulesUnavailable.rules);
			assert.equal(view.ruleTargets, rulesUnavailable.targets);
			assert.equal(view.ruleTargetFolds, rulesUnavailable.target_folds);
			assert.equal(view.rulesMapTruncated, false);
			assert.equal(view.firewallBackend, 'unknown');
		} else {
			assert.equal(view.rulesMap, rules);
			assert.equal(view.ruleTargets, targets);
			assert.equal(view.ruleTargetFolds, folds);
			assert.equal(view.rulesMapTruncated, true);
			assert.equal(view.firewallBackend, 'nft');
		}
	});
}

test('typed resolver expiry keeps cached PTR and schedules global backoff', async () => {
	let calls = 0;
	const { view } = createFwliveView({
		rpcMocks: {
			'fwlive.resolve': async () => {
				calls++;
				return resolveUnavailable;
			}
		}
	});
	const now = 1000;
	const ttl = loadFwliveModule('hostname').FAIL_TTL_MS;
	view.nowMs = () => now;
	view.showHostnames = true;
	view.hostnameCache = new Map([['192.0.2.1', 'known.example']]);
	view.hostnameFailed = new Map();
	const entries = [{ id: '1', src: '192.0.2.1', dst: '198.51.100.1' }];
	await view.resolveHostnamesForEntries(entries);
	assert.equal(view.hostnameCache.get('192.0.2.1'), 'known.example');
	assert.equal(view.hostnameCache.size, 1);
	assert.equal(view.hostnameFailed.size, 0);
	assert.equal(view.resolveLoadShed, false);
	assert.equal(view.resolveErrorUntil, now + ttl);
	await view.resolveHostnamesForEntries(entries);
	assert.equal(calls, 1);
});
