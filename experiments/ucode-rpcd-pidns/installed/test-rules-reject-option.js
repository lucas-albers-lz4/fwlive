// SPDX-License-Identifier: Apache-2.0
'use strict';

const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { createFwliveView } = require('../../../tests/lib/load-fwlive-view');
const { loadStockRpc, rulesExpiryReply } = require('./test-rpc-status');

function capturedReply(serial, kind) {
	const line = serial.split(/\r?\n/).find((entry) => entry.startsWith(`${kind} `));
	assert.ok(line, `missing installed Rules reply ${kind}`);
	const response = JSON.parse(Buffer.from(line.slice(kind.length + 1), 'base64').toString('utf8'));
	assert.equal(response.jsonrpc, '2.0');
	assert.equal(response.result[0], 0);
	return response;
}

async function checkRulesOption(rpcPath, serial) {
	const ordinary = capturedReply(serial, 'RULES_SUCCESS_B64');
	const partial = capturedReply(serial, 'RULES_PARTIAL_B64');
	const expiry = rulesExpiryReply(serial);
	let wire = ordinary;
	const rpc = loadStockRpc(rpcPath, () => wire);
	const rejectRulesFailure = rpc.declare({ object: 'fwlive', method: 'rules', reject: true });
	const { view } = createFwliveView({ rpcMocks: { 'fwlive.rules': rejectRulesFailure } });
	view.updateBackendUi = () => {};
	assert.equal(await rejectRulesFailure(), ordinary.result[1]);
	await view.loadRulesMap();
	const snapshot = ordinary.result[1];
	assert.ok(Object.keys(snapshot.rules).length > 0);
	assert.equal(view.rulesMap, snapshot.rules);
	assert.equal(view.firewallBackend, snapshot.backend);

	wire = expiry;
	await assert.rejects(rejectRulesFailure(), /RPCError/);
	await view.loadRulesMap();
	assert.equal(view.rulesMap, snapshot.rules);
	assert.equal(view.ruleTargets, snapshot.targets);
	assert.equal(view.ruleTargetFolds, snapshot.target_folds);
	assert.equal(view.rulesMapTruncated, snapshot.truncated);
	assert.equal(view.firewallBackend, snapshot.backend);
	assert.equal(view.lastRulesError, 'rules_unavailable');
	assert.ok(view.nextRulesRetryAt > view.nowMs());

	wire = partial;
	assert.equal(await rejectRulesFailure(), partial.result[1]);
	await view.loadRulesMap();
	const partialSnapshot = partial.result[1];
	assert.equal(partialSnapshot.error, 'no_backend');
	assert.ok(Object.keys(partialSnapshot.rules).length > 0);
	assert.ok(Object.keys(partialSnapshot.targets).length > 0);
	assert.equal(view.rulesMap, partialSnapshot.rules);
	assert.equal(view.ruleTargets, partialSnapshot.targets);
	assert.equal(view.ruleTargetFolds, partialSnapshot.target_folds);
	assert.equal(view.lastRulesError, 'no_backend');
	assert.equal(view.nextRulesRetryAt, 0);
	console.log('PASS Rules-only reject option retains prior snapshot on installed [5] and applies ordinary and partial replies');
}

const [rpcPath, serialPath] = process.argv.slice(2);
checkRulesOption(rpcPath, readFileSync(serialPath, 'utf8')).catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
