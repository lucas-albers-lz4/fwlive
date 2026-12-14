#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { launchLabBrowser } from '../../../../../tests/lib/playwright-lab.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(here, '../../../../..');
const fixture = path.join(repo, 'tests/fixtures');
const assetPrefix = '/openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources';
const [extractedPackage, captureFile,
	expectedView = '3f79e2c09f6a77c15230962411116eeba7b39a1a768b6665a0fce64a848ca10e',
	expectedRpc = '97e31859f85c3f4e2ad506b0edd88e0efb4b87109a8830b0892110b9026d4ba7'] = process.argv.slice(2);
assert.ok(extractedPackage && captureFile, 'usage: playwright-rules.mjs EXTRACTED_APK SERIAL_LOG [VIEW_SHA256 [RPC_SHA256]]');
const assets = path.join(extractedPackage, 'www/luci-static/resources');
const serial = readFileSync(captureFile, 'utf8');

function capture(name) {
	const match = new RegExp(`^${name} ([A-Za-z0-9+/=]+)\\r?$`, 'm').exec(serial);
	assert.ok(match, `missing guest capture ${name}`);
	return Buffer.from(match[1], 'base64');
}

function digest(bytes) {
	return createHash('sha256').update(bytes).digest('hex');
}

const rpcSource = capture('RPC_JS_B64');
assert.equal(digest(rpcSource), expectedRpc);
assert.equal(digest(readFileSync(path.join(assets, 'view/status/fwlive.js'))), expectedView);
const ordinary = JSON.parse(capture('RULES_SUCCESS_B64'));
const expiry = JSON.parse(capture('RULES_EXPIRY_B64'));
const partial = JSON.parse(capture('RULES_PARTIAL_B64'));
assert.deepEqual(expiry, { jsonrpc: '2.0', id: 1, result: [5] });
assert.equal(ordinary.result[0], 0);
assert.equal(partial.result[0], 0);
assert.equal(partial.result[1].error, 'no_backend');
const hint = 'allow-dhcp-renew';
const label = ordinary.result[1].rules[hint];
const target = ordinary.result[1].targets[hint];
assert.ok(label && target);
assert.equal(partial.result[1].rules[hint], label);
assert.equal(partial.result[1].targets[hint], target);

function replaceOne(source, before, after) {
	assert.equal(source.split(before).length, 2);
	return source.replace(before, after);
}

let boot = readFileSync(path.join(fixture, 'luci-view-boot.js'), 'utf8');
boot = replaceOne(boot, 'const rpc = {', 'const mockRpc = {');
boot = replaceOne(boot, 'const viewDesc = viewFn(', 'const rpc = await rulesRpcBridge(baseclass, mockRpc, poll);\n\t\tconst viewDesc = viewFn(');
const requireStrip = "\n\t\t\t.replace(/^'require [^']+';[^\\n]*\\n/gm, '');";
assert.equal(boot.split(requireStrip).length, 3, 'the minified package keeps its LuCI directive strings');
boot = boot.replaceAll(requireStrip, ';');
boot = replaceOne(boot, 'log: CANNED_LOGS.slice(),', 'log: window.rulesReplayLogs,');
boot = replaceOne(boot, 'messages_received: CANNED_LOGS.length,', 'messages_received: window.rulesReplayLogs.length,');
boot = replaceOne(boot, "'fwlive.poll': function() {", "'fwlive.poll': function() {\n\t\t\twindow.rulesReplayPollTimes.push(performance.now());");
boot = readFileSync(path.join(here, 'rules-rpc-bridge.js'), 'utf8') + '\n' + boot;

const replies = [ordinary, expiry, partial, ordinary];
const statuses = [];
const requestFailures = [];
const served = new Set();
function response(res, status, type, data) {
	res.writeHead(status, { 'Content-Type': type, 'Cache-Control': 'no-store' });
	res.end(data);
}

async function replay(req, res) {
	const chunks = [];
	let bytes = 0;
	for await (const chunk of req) {
		bytes += chunk.length;
		assert.ok(bytes <= 4096, 'oversized browser fixture request');
		chunks.push(chunk);
	}
	const call = JSON.parse(Buffer.concat(chunks).toString('utf8'));
	assert.equal(call.method, 'call');
	assert.deepEqual(call.params, ['00000000000000000000000000000000', 'fwlive', 'rules', {}]);
	const reply = replies[statuses.length];
	assert.ok(reply, 'unexpected Rules request');
	statuses.push(reply.result[0]);
	response(res, 200, 'application/json', JSON.stringify({ ...reply, id: call.id }));
}

const server = createServer(async (req, res) => {
	try {
		const url = new URL(req.url, 'http://127.0.0.1');
		const file = url.pathname;
		served.add(file);
		if (req.method === 'POST' && file === '/ubus-replay') return await replay(req, res);
		if (req.method !== 'GET') return response(res, 405, 'text/plain', 'Only fixture reads and replay are supported');
		if (file === '/captured/rpc.js') return response(res, 200, 'text/javascript', rpcSource);
		if (file === '/tests/fixtures/luci-view-boot.js') return response(res, 200, 'text/javascript', boot);
		if (/^\/tests\/fixtures\/(luci-view-harness\.html|luci-dom-shim\.js|rpc-expect\.js)$/.test(file))
			return response(res, 200, file.endsWith('.html') ? 'text/html' : 'text/javascript',
				readFileSync(path.join(fixture, path.basename(file))));
		const relative = file.startsWith(assetPrefix + '/') ? file.slice(assetPrefix.length + 1) : '';
		if (/^(fwlive\/[a-z-]+\.(js|css)|view\/status\/fwlive\.js)$/.test(relative))
			return response(res, 200, file.endsWith('.css') ? 'text/css' : 'text/javascript',
				readFileSync(path.join(assets, relative)));
		return response(res, 404, 'text/plain', 'Unknown fixture resource');
	} catch (error) {
		requestFailures.push(error.message);
		if (!res.headersSent) response(res, 500, 'text/plain', 'Fixture request failed');
	}
});

await new Promise((resolve, reject) => {
	server.once('error', reject);
	server.listen(0, '127.0.0.1', resolve);
});
const origin = `http://127.0.0.1:${server.address().port}`;
let browser;
try {
	const live = await launchLabBrowser();
	browser = live.browser;
	const { page } = live;
	const pageErrors = [];
	page.on('pageerror', (error) => pageErrors.push(error.message));
	await page.route('**/*', (route) => route.request().url().startsWith(origin + '/') ? route.continue() : route.abort());
	await page.addInitScript(() => {
		window.rulesReplayPollTimes = [];
		window.rulesReplayLogs = [{ id: 1, time: 1704067200000,
			msg: 'allow-dhcp-renew: IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 LEN=60 PROTO=UDP SPT=67 DPT=68' }];
	});
	const clockStart = new Date('2026-12-13T00:00:00Z');
	await page.clock.install({ time: clockStart });
	await page.clock.pauseAt(new Date(clockStart.getTime() + 1000));
	await page.goto(origin + '/tests/fixtures/luci-view-harness.html', { waitUntil: 'domcontentloaded' });
	await page.waitForFunction(() => window.fwliveView != null, null, { polling: 50 });
	// Use the real detail-mode UI so Rules labels and target text are visible.
	await page.click('#fwlive-view-detail');
	const rule = page.locator('#fwlive-table tbody .fwlive-rule');
	const labelText = async () => (await rule.innerText()).replace(/\s+/g, ' ').trim();
	const snapshot = () => page.evaluate(() => {
		const v = window.fwliveView;
		return { rules: v.rulesMap, targets: v.ruleTargets, target_folds: v.ruleTargetFolds,
			truncated: v.rulesMapTruncated, backend: v.firewallBackend };
	});
	assert.equal(await labelText(), `${label} · ${target}`);
	const original = await snapshot();
	assert.deepEqual(original, ordinary.result[1]);
	assert.deepEqual(statuses, [0]);

	// The first refresh receives the captured real HTTP 200 / ubus [5].
	await page.evaluate(() => window.fwliveView.loadRulesMap());
	assert.deepEqual(statuses, [0, 5]);
	assert.deepEqual(await snapshot(), original);
	assert.equal(await labelText(), `${label} · ${target}`);
	const timing = await page.evaluate(() => {
		const v = window.fwliveView;
		return { delay: v.nextRulesRetryAt - v.nowMs(), error: v.lastRulesError, attempt: v.rulesRetryAttempt,
			deadline: v.nextRulesRetryAt };
	});
	const { deadline, ...retry } = timing;
	assert.deepEqual(retry, { delay: 5000, error: 'rules_unavailable', attempt: 1 });
	assert.match(await page.locator('#fwlive-rules-details-body').textContent(), /previously loaded names are still shown/);
	await page.clock.runFor(4999);
	assert.deepEqual(statuses, [0, 5]);
	const earlyPoll = await page.evaluate(async () => {
		const before = window.rulesReplayPollTimes.length;
		await window.rulesReplayPollOnce();
		return { before, after: window.rulesReplayPollTimes.length, at: window.rulesReplayPollTimes.at(-1) };
	});
	assert.equal(earlyPoll.after, earlyPoll.before + 1);
	assert.equal(earlyPoll.at, deadline - 1);
	assert.deepEqual(statuses, [0, 5]);
	await page.clock.runFor(1);
	await page.waitForFunction(() => window.fwliveView.lastRulesError === 'no_backend', null, { polling: 50 });
	assert.deepEqual(statuses, [0, 5, 0]);
	assert.deepEqual(await page.evaluate(() => ({ poll: window.rulesReplayPollTimes.at(-1),
		rules: window.rulesReplayRuleTimes.at(-1) })), { poll: deadline, rules: deadline });
	const { error, ...partialSnapshot } = partial.result[1];
	assert.deepEqual(await snapshot(), partialSnapshot);
	assert.equal(await labelText(), `${label} · ${target}`);
	assert.match(await page.locator('#fwlive-rules-details-body').textContent(), /Could not read the active firewall rules/);
	assert.equal(await page.evaluate(() => window.fwliveView.nextRulesRetryAt), 0);

	await page.evaluate(() => window.fwliveView.loadRulesMap());
	assert.deepEqual(statuses, [0, 5, 0, 0]);
	assert.deepEqual(await snapshot(), original);
	assert.equal(await labelText(), `${label} · ${target}`);
	assert.equal(await page.locator('#fwlive-rules-details').isVisible(), false);
	assert.equal(await page.evaluate(() => window.fwliveView.lastRulesError), null);
	assert.deepEqual(requestFailures, []);
	assert.deepEqual(pageErrors, []);
	assert.ok(served.has('/captured/rpc.js'));
	assert.ok(served.has(assetPrefix + '/view/status/fwlive.js'));
	console.log(`PASS Chromium ${browser.version()}; rendered ${label} · ${target} survived real status [5]`);
	console.log('PASS registered poll at 4999 ms sent no Rules RPC; timer poll at 5000 ms applied the captured UCI partial reply');
	console.log('PASS the next ordinary reply cleared the diagnostic and preserved the rendered rule');
} finally {
	try {
		if (browser) await browser.close();
	} finally {
		await new Promise((resolve) => server.close(resolve));
	}
}
