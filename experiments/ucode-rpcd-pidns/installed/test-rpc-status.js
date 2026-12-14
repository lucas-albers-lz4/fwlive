// SPDX-License-Identifier: Apache-2.0
'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { createFwliveView } = require('../../../tests/lib/load-fwlive-view');

function loadStockRpc(rpcPath, nextReply) {
	const source = readFileSync(rpcPath, 'utf8');
	assert.equal(createHash('sha256').update(source).digest('hex'),
		'97e31859f85c3f4e2ad506b0edd88e0efb4b87109a8830b0892110b9026d4ba7');
	const luci = {
		env: {}, url: () => '',
		isObject: (value) => Object.prototype.toString.call(value) === '[object Object]',
		raise: (name, message) => { throw new Error(`${name}: ${message}`); }
	};
	const request = {
		post: async (_url, body) => {
			assert.equal(body.params[1], 'fwlive');
			assert.equal(body.params[2], 'rules');
			return { ok: true, json: () => nextReply() };
		}
	};
	const load = new Function('baseclass', 'request', 'L', '_', source);
	return load({ extend: (members) => members }, request, luci, (text) => text);
}

function rulesExpiryReply(serial) {
	const line = /^RULES_EXPIRY_HTTP (.*)\r?$/m.exec(serial);
	assert.ok(line, 'missing exact rules expiry reply');
	const reply = JSON.parse(line[1]);
	assert.deepEqual(reply, { jsonrpc: '2.0', id: 1, result: [5] });
	return reply;
}

async function verifyStockExpiry(rpcPath, serial) {
	const wire = rulesExpiryReply(serial);
	const rpc = loadStockRpc(rpcPath, () => wire);
	const call = rpc.declare({ object: 'fwlive', method: 'rules' });
	assert.equal(await call(), 5);
	const { view } = createFwliveView({ rpcMocks: { 'fwlive.rules': call } });
	view.rulesMap = { 'wan-drop': 'WAN drop' };
	view.rulesMapTruncated = true;
	view.updateBackendUi = () => {};
	await view.loadRulesMap();
	assert.deepEqual(view.rulesMap, {});
	assert.equal(view.lastRulesError, null);
	assert.equal(view.nextRulesRetryAt, 0);
	assert.equal(view.rulesMapTruncated, false);
	console.log('PASS installed [5] fulfills stock Rules; view clears existing snapshot and does not retry');
}

if (require.main === module) {
	const [rpcPath, serialPath] = process.argv.slice(2);
	verifyStockExpiry(rpcPath, readFileSync(serialPath, 'utf8')).catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
}

module.exports = { loadStockRpc, rulesExpiryReply };
