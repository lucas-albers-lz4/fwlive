#!/usr/bin/env node
'use strict';

/**
 * View poll contract (#233 / #240 Tier 1.4): reply.error must reach lastPollError + status banner.
 */

const assert = require('node:assert/strict');
const { createFwliveView: loadFwliveView, loadFwliveView: loadFwliveViewAfterStartup } = require('./lib/load-fwlive-view');

const SAMPLE_ROW = {
	id: 1,
	time: 1704067200000,
	msg: 'fw4: IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP SPT=1234 DPT=443'
};

function fail(msg) {
	console.error(msg);
	process.exit(1);
}

async function testPollErrorField() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function() {
				return { log: [], error: 'filter_failed' };
			}
		}
	});
	const view = h.view;

	await view.fetchEntries();
	assert.strictEqual(view.lastPollError, true, 'reply.error must set lastPollError');

	view.updateStatus();
	const status = h.document.getElementById('fwlive-status');
	assert.ok(status, 'fwlive-status must exist after render');
	assert.match(status.textContent, /could not read the firewall log/i,
		'a typed error reply must show the router-read message');
	assert.strictEqual(view.lastBatchNewIdCount, 0,
		'failed poll must reset lastBatchNewIdCount');
	console.log('fwlive-view poll-error: reply.error banner OK');
}

async function testPollErrorResetsBatchNewIdCount() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function() {
				return { log: [], error: 'filter_failed' };
			}
		}
	});
	const view = h.view;
	view.lastBatchNewIdCount = 7;

	await view.fetchEntries();
	assert.strictEqual(view.lastPollError, true, 'reply.error must set lastPollError');
	assert.strictEqual(view.lastBatchNewIdCount, 0,
		'failPollReply must clear the previous batch new-id count');
	console.log('fwlive-view poll-error: lastBatchNewIdCount reset OK');
}

async function testPollHappyPath() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function() {
				return { log: [SAMPLE_ROW] };
			}
		}
	});
	const view = h.view;

	await view.fetchEntries();
	assert.strictEqual(view.lastPollError, false, 'happy poll must clear lastPollError');
	assert.deepStrictEqual(view.entries.map((row) => row.id), ['log:' + SAMPLE_ROW.id],
		'happy poll must contain exactly the returned row');
	console.log('fwlive-view poll-error: happy path OK');
}

async function testPollUsesLogdMilliseconds() {
	const samples = [
		{ ...SAMPLE_ROW, id: 1, time: 946684800015 },
		{ ...SAMPLE_ROW, id: 2, time: 1704067200000 },
		{ ...SAMPLE_ROW, id: 3, time: 'invalid' },
		{ id: 4, msg: SAMPLE_ROW.msg }
	];
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: samples };
			}
		}
	});

	await h.view.fetchEntries();
	assert.deepStrictEqual(h.view.entries.map((row) => row.timestamp), [
		946684800,
		1704067200,
		null,
		null
	]);
	assert.deepStrictEqual(h.view.entries.map((row) => row.timestamp_display), [
		'2000-01-01T00:00:00.000Z',
		'2024-01-01T00:00:00.000Z',
		'',
		''
	]);
	console.log('fwlive-view poll-error: logd millisecond timestamps OK');
}

function testResumeKeepsNewerSameSecondEventAfterLogdRestart() {
	const { view } = loadFwliveView();
	view.rowLimit = 25;
	const second = 1704067200000;
	const beforeRestart = Array.from({ length: view.rowLimit }, (_, index) => ({
		...SAMPLE_ROW,
		id: 100 + index,
		time: second + index
	}));
	const afterRestart = { ...SAMPLE_ROW, id: 1, time: second + 900 };
	const apply = (log, resumeMerge) => view.applyPollReply(
		{ reply: { log }, rtt: 20 },
		{ resumeMerge, pausedAtStart: false, fetchLines: 200, beforeLength: view.entries.length }
	);

	apply(beforeRestart, false);
	apply([afterRestart], true);
	assert.equal(view.entries.length, 25);
	assert.equal(view.entries.at(-1).log_id, afterRestart.id);
	assert.equal(view.entries[0].log_id, beforeRestart[1].id);
	assert.equal(view.lastBatchNewIdCount, 1);
	console.log('fwlive-view poll-error: resume keeps newer same-second event after logd restart OK');
}

async function testPollBadShape() {
	for (const bad of [null, [], { log: null }]) {
		const h = loadFwliveView({
			rpcMocks: {
				'fwlive.poll': async function() { return bad; }
			}
		});
		await h.view.fetchEntries();
		assert.strictEqual(h.view.lastPollError, true,
			'bad poll shape must set lastPollError: ' + JSON.stringify(bad));
	}
	console.log('fwlive-view poll-error: bad shape OK');
}

async function testPollTransportThrow() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function() {
				throw new Error('network down');
			}
		}
	});
	await h.view.fetchEntries();
	assert.strictEqual(h.view.lastPollError, true, 'transport throw must set lastPollError');
	console.log('fwlive-view poll-error: transport throw OK');
}

async function testLoggingToggleInvalidatesOlderStatusRead() {
	let startedOldRead;
	let releaseOldRead;
	let statusCalls = 0;
	const oldReadStarted = new Promise((resolve) => { startedOldRead = resolve; });
	const oldReadGate = new Promise((resolve) => { releaseOldRead = resolve; });
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.logging_status': async function() {
				statusCalls++;
				if (statusCalls === 1) {
					startedOldRead();
					await oldReadGate;
					return { wan_log: false, warnings: [] };
				}
				return { wan_zone: 'wan', wan_log: true, blockers: [], warnings: [] };
			}
		}
	});
	const view = h.view;
	view.loggingStatus = { wan_log: false, warnings: [] };

	/* Keep the poll epoch constant: this covers request ordering within one view epoch. */
	const oldRead = view.loadLoggingStatus(0);
	await oldReadStarted;
	await view.runLoggingToggle({
		wanLog: true,
		call: async function() { return { ok: true }; },
		initialUi: function() {},
		successNotice: function() { return ''; }
	});
	assert.equal(view.loggingStatus.wan_log, true,
		'the toggle refresh must commit its newer WAN logging state');

	releaseOldRead();
	await oldRead;
	assert.equal(view.loggingStatus.wan_log, true,
		'an older same-epoch recovery read must not overwrite a successful toggle');
	console.log('fwlive-view poll-error: logging toggle invalidates older status reads OK');
}

async function testLoggingWarningDoesNotOverridePollCause() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.logging_status': async function () {
				return { warnings: ['legacy_iptables_detected'] };
			}
		}
	});
	const view = h.view;
	view.lastPollError = true;
	view.lastPollErrorCode = 'filter_failed';
	await view.loadLoggingStatus();
	const status = h.document.getElementById('fwlive-status');
	assert.match(String(status.textContent), /could not read the firewall log/i,
		'logging warnings must not override the typed poll cause');
	assert.match(String(h.document.getElementById('fwlive-backend').textContent), /legacy iptables table/i);
	view.lastPollErrorCode = 'jsonfilter_missing';
	view.updateStatus();
	assert.equal(String(status.textContent), 'Installation is incomplete. Reinstall luci-app-fwlive.');
	await view.fetchEntries();
	view.updateStatus();
	assert.equal(view.lastPollError, false, 'a successful poll must clear the typed installation error');
	assert.doesNotMatch(String(status.textContent), /Installation is incomplete/i);
	console.log('fwlive-view poll-error: logging warnings and ordinary installation recovery OK');
}

async function testPollNonStringMsgSurvives() {
	const validMsg =
		'fw4: IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP SPT=1234 DPT=443';
	const shapes = [42, { nested: true }, ['arr'], true];
	const log = [];
	const expectedIds = [];
	for (let i = 0; i < shapes.length; i++) {
		log.push({ id: 100 + i, msg: shapes[i] });
		log.push({ id: 200 + i, time: 1704067200000, msg: validMsg });
		expectedIds.push('log:' + (200 + i));
	}

	const h = loadFwliveView();
	assert.doesNotThrow(() => h.view.normalizePollBatch(log));
	const batch = h.view.normalizePollBatch(log);
	assert.equal(batch.rows.length, shapes.length,
		'normalizePollBatch must keep one valid row after each non-string msg');
	assert.deepEqual(batch.rows.map((row) => row.id), expectedIds);

	const poll = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function() {
				return { log: log };
			}
		}
	});
	await poll.view.fetchEntries();
	assert.strictEqual(poll.view.lastPollError, false,
		'mixed non-string msg batch must not fail the poll');
	assert.deepEqual(
		poll.view.entries.map((row) => row.id),
		expectedIds,
		'fetchEntries must keep the valid firewall rows after each non-string msg'
	);
	console.log('fwlive-view poll-error: non-string msg batch OK');
}

async function testConstructorHintDoesNotPaintObjectSource() {
	const msg =
		'constructor: IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP SPT=1234 DPT=443';
	const h = loadFwliveView();
	h.view.rulesMap = {};
	h.view.ruleTargets = {};
	const batch = h.view.normalizePollBatch([{ id: 1, time: 1704067200000, msg: msg }]);
	assert.equal(batch.rows.length, 1, 'constructor-prefixed firewall line must stay a row');
	assert.equal(batch.rows[0].rule_hint, 'constructor');
	assert.equal(batch.rows[0].rule_label, 'constructor',
		'Rule label must not be the Object constructor source');
	assert.equal(batch.rows[0].rule_target, '',
		'Rule target must not be the Object constructor source');
	assert.equal(h.view.resolveRuleLabel('__proto__'), '__proto__');
	assert.equal(h.view.resolveRuleLabel('toString'), 'toString');
	assert.equal(h.view.resolveRuleTarget('__proto__'), '');
	assert.equal(h.view.resolveRuleTarget('constructor'), '');
	assert.equal(h.view.resolveRuleTarget('toString'), '');
	h.view.rulesMap = { constructor: 'Allow-ctor' };
	assert.equal(h.view.resolveRuleLabel('constructor'), 'Allow-ctor');
	h.view.ruleTargets = { constructor: 'DROP' };
	assert.equal(h.view.resolveRuleTarget('constructor'), 'DROP',
		'own constructor string is a real map entry');
	const row = {
		rule_hint: 'Kids-Bedtime',
		action: 'unknown',
		action_raw: 'UNKNOWN'
	};
	// A missing exact target must not fall back to a different rule's alias.
	h.view.rulesMap = { QuietGuest: 'QuietGuest', quietguest: 'QUIETGUEST', QUIETGUEST: 'QUIETGUEST' };
	h.view.ruleTargets = { quietguest: 'DROP', QUIETGUEST: 'DROP' };
	assert.equal(h.view.resolveRuleTarget('QuietGuest'), '');
	assert.equal(h.view.resolveRuleTarget('QUIETGUEST'), 'DROP');
	assert.equal(h.view.resolveRuleTarget('QuietGUEST'), 'DROP', 'legacy map retains folded lookup');
	h.view.ruleTargetFolds = {};
	assert.equal(h.view.resolveRuleTarget('QuietGUEST'), '', 'new map requires an authorized fold');
	h.view.ruleTargetFolds = { quietguest: true };
	assert.equal(h.view.resolveRuleTarget('QuietGUEST'), 'DROP', 'new map accepts an authorized fold');
	h.view.ruleTargets = { 'Kids-Bedtime': 'REJECT' };
	h.view.enrichEntry(row);
	assert.equal(row.rule_target, 'REJECT');
	assert.equal(row.action, 'unknown', 'enrichEntry must not set action from targets');
	assert.equal(row.action_raw, 'UNKNOWN', 'enrichEntry must not set action_raw from targets');
	console.log('fwlive-view poll-error: constructor rule hint OK');
}

async function testPollErrorClasses() {
	const h = loadFwliveView({});
	const view = h.view;
	const status = h.document.getElementById('fwlive-status');
	const cases = [
		[null, 'Connection lost — retrying…'],
		['poll_access_denied', 'Live polling requires permission to read the system log.'],
		['poll_auth_unavailable', 'Could not verify permissions for live polling — retrying…'],
		['poll_runtime_mismatch<svg/onload=PWNED>', 'The router could not read the firewall log — retrying…'],
		['log_read_failed', 'The router could not read the firewall log — retrying…'],
		['filter_failed', 'The router could not read the firewall log — retrying…'],
		['filter_tempfile_failed', 'The router could not read the firewall log — retrying…'],
		['jsonfilter_missing', 'Installation is incomplete. Reinstall luci-app-fwlive.'],
		['classifier_missing', 'Installation is incomplete. Reinstall luci-app-fwlive.']
	];
	view.lastPollError = true;
	for (const [code, expected] of cases) {
		view.lastPollErrorCode = code;
		view.updateStatus();
		assert.doesNotMatch(String(status.textContent), /PWNED/);
		assert.ok(String(status.textContent).startsWith(expected),
			`${code} must map to "${expected}", got "${status.textContent}"`);
	}
	console.log('fwlive-view poll-error: error classes OK');
}

async function testRuntimeFailureAndRepair() {
	for (const [code, message] of [
		['poll_runtime_mismatch', 'Incompatible versions. Reinstall luci-app-fwlive and luci-lib-fwlive from the same feed.'],
		['poll_runtime_unavailable', 'Installation is incomplete. Reinstall luci-lib-fwlive.']
	]) {
		let reply = { log: [SAMPLE_ROW] };
		const { view, document } = loadFwliveView({
			rpcMocks: { 'fwlive.poll': async () => reply }
		});
		const status = document.getElementById('fwlive-status');
		const body = document.getElementById('fwlive-table').querySelector('tbody');
		const poll = async () => {
			await view.fetchEntries();
			view.renderRows(true);
		};
		await poll();
		assert.deepStrictEqual(view.entries.map(row => row.id), ['log:1']);

		const displayed = body.childNodes[0];
		assert.ok(displayed);
		reply = { log: [], error: code };
		await poll();
		assert.strictEqual(view.lastPollErrorCode, code);
		assert.strictEqual(String(status.textContent), message);
		assert.deepStrictEqual(view.entries.map(row => row.id), ['log:1'], 'keep buffered events');
		assert.strictEqual(body.childNodes[0], displayed, 'keep the displayed row');

		reply = { log: [SAMPLE_ROW, { ...SAMPLE_ROW, id: 2, time: SAMPLE_ROW.time + 1 }] };
		await poll();
		assert.strictEqual(view.lastPollErrorCode, null);
		assert.strictEqual(view.lastPollError, false);
		assert.strictEqual(status.className, 'fwlive-status');
		assert.notStrictEqual(String(status.textContent), message);
		assert.deepStrictEqual(view.entries.map(row => row.id), ['log:1', 'log:2']);
		view.disposeView();
	}
	console.log('fwlive-view poll-error: runtime diagnostics, buffer and repair OK');
}

async function testStartupErrorSurvivesAddFooter() {
	const h = await loadFwliveViewAfterStartup({
		rpcMocks: {
			'fwlive.poll': async function() {
				return { log: [], error: 'filter_failed' };
			}
		}
	});
	const view = h.view;

	assert.equal(view.lastPollError, true, 'failed startup poll must set the error before render');
	assert.equal(view.lastPollErrorCode, 'filter_failed');
	view.addFooter();
	assert.equal(view.lastPollError, true, 'addFooter must preserve the startup poll result');
	assert.equal(view.lastPollErrorCode, 'filter_failed');
	assert.match(h.document.getElementById('fwlive-status').textContent,
		/could not read the firewall log/i,
		'the startup failure must remain visible after footer initialization');
	view.disposeView();
	console.log('fwlive-view poll-error: startup failure survives addFooter');
}

async function testSummaryPollErrorRefreshesStatus() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function() {
				return { log: [], error: 'filter_failed' };
			}
		}
	});
	const view = h.view;
	view.summaryMode = true;
	view.summaryRowsShown = false;

	await view.runPollRequest(view.currentPollEpoch());
	const status = h.document.getElementById('fwlive-status');
	assert.match(status.textContent, /could not read the firewall log/i,
		'summary-mode poll errors must refresh the status line');
	console.log('fwlive-view poll-error: summary error status OK');
}

(async function main() {
	try {
		await testPollErrorField();
		await testPollErrorResetsBatchNewIdCount();
		await testPollHappyPath();
		await testPollUsesLogdMilliseconds();
		testResumeKeepsNewerSameSecondEventAfterLogdRestart();
		await testPollBadShape();
		await testPollTransportThrow();
		await testLoggingToggleInvalidatesOlderStatusRead();
		await testLoggingWarningDoesNotOverridePollCause();
		await testPollNonStringMsgSurvives();
		await testConstructorHintDoesNotPaintObjectSource();
		await testPollErrorClasses();
		await testRuntimeFailureAndRepair();
		await testStartupErrorSurvivesAddFooter();
		await testSummaryPollErrorRefreshesStatus();
		console.log('fwlive-view poll-error tests passed');
	} catch (e) {
		fail(e && e.stack ? e.stack : String(e));
	}
})();
