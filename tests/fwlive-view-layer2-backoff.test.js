#!/usr/bin/env node
'use strict';

/**
 * #306 Layer 2 — visibility pause, poll epoch discard, RTT cadence hysteresis,
 * adaptive:0 gate, resolve disabled:load.
 */

const assert = require('node:assert/strict');
const { createFwliveView: loadFwliveView, waitFor } = require('./lib/load-fwlive-view');
const { loadFwliveModule } = require('./lib/load-fwlive-module');

function fail(msg) {
	console.error(msg);
	process.exit(1);
}

function sleep(ms) {
	return new Promise(function (r) {
		setTimeout(r, ms);
	});
}

function collectText(node) {
	if (!node) return '';
	if (node.nodeType === 3) return String(node.textContent || '');
	const kids = node.childNodes || [];
	let out = '';
	for (let i = 0; i < kids.length; i++) out += collectText(kids[i]);
	return out;
}

async function testRttKindHelpers() {
	const h = loadFwliveView();
	const v = h.view;
	const c = loadFwliveModule('constants');
	assert.strictEqual(v.rttKindFromMs(100, false), 'fast');
	assert.strictEqual(v.rttKindFromMs(c.POLL_RTT_FAST_MS, false), 'mid');
	assert.strictEqual(v.rttKindFromMs(c.POLL_RTT_SLOW_MS, false), 'mid');
	assert.strictEqual(v.rttKindFromMs(c.POLL_RTT_SLOW_MS + 1, false), 'slow');
	assert.strictEqual(v.rttKindFromMs(10, true), 'slow');
	assert.strictEqual(v.cadenceForKind('fast'), c.POLL_CADENCE_FAST_S);
	assert.strictEqual(v.cadenceForKind('mid'), c.POLL_CADENCE_MID_S);
	assert.strictEqual(v.cadenceForKind('slow'), c.POLL_CADENCE_SLOW_S);
	console.log('fwlive-view layer2: rtt helpers OK');
}

async function testLikelyIpShape() {
	const v = loadFwliveView().view;
	const cases = [
		['192.0.2.1', true],
		['2001:0db8:85a3:0000:0000:8a2e:0370:7334', true],
		['2001:db8::1', true],
		['::', true],
		['::ffff:192.0.2.1', true],
		['cafe', false],
		['12345', false],
		['dead', false],
		[':', false],
		['...', false],
		['abc.def', false],
		['cafe:1', false],
		['256.0.0.1', false],
		['1:2:3:4:5:6:7', false],
		['1:2:3:4:5:6:7:8:9', false],
		['2001:::1', false],
		['2001::db8::1', false],
		[':1:2:3:4:5:6:7:8', false],
		['1:2:3:4:5:6:7:8:', false],
		[':1::2', false],
		['1::2:', false],
		['::1:', false],
		[':ffff::192.0.2.1', false],
		['fe80::1%eth0', true],
		['fe80::1%br-lan', true],
		['2001:db8::1%2', true],
		['%eth0', false],
		['fe80::1%eth0%foo', false]
	];

	for (let i = 0; i < cases.length; i++)
		assert.strictEqual(v.isLikelyIp(cases[i][0]), cases[i][1], cases[i][0]);

	assert.deepStrictEqual(
		v.collectIpsFromEntries([
			{ src: 'cafe', dst: '192.0.2.1' },
			{ src: 'cafe:1', dst: '2001:db8::1' },
			{ src: '256.0.0.1', dst: '::ffff:192.0.2.1' },
			{ src: 'fe80::1%eth0', dst: '2001:db8::2%lan' }
		]),
		['192.0.2.1', '2001:db8::1', '::ffff:192.0.2.1', 'fe80::1', '2001:db8::2']
	);
	console.log('fwlive-view layer2: likely IP shape OK');
}

async function testWeakDeviceDisplayCap() {
	let rejectStatus = false;
	let status = { weak_device: true, ready: true, blockers: [], warnings: [] };
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.logging_status': async function () {
				if (rejectStatus) throw new Error('logging status unavailable');
				return status;
			}
		}
	});
	const v = h.view;
	v.updateBackendUi = function () {};
	v.updateLoggingToolbarUi = function () {};
	v.updateEmptyStateUi = function () {};
	v.applyRowLimit(2000);
	v.entries = Array.from({ length: 1000 }, function (_, i) {
		return { id: i + 1, msg: 'fw4: ACCEPT IN=wan SRC=192.0.2.1' };
	});
	await v.loadLoggingStatus();
	assert.strictEqual(v.weakDevice, true);
	assert.strictEqual(v.displayRowCap(), 250);
	assert.strictEqual(v.filteredRows().length, 250);
	assert.match(v.statusSuffix(), /display limited to 250 rows/);

	status = { weak_device: false, ready: true, blockers: [], warnings: [] };
	await v.loadLoggingStatus();
	assert.strictEqual(v.weakDevice, false);
	assert.strictEqual(v.displayRowCap(), 2000);
	assert.strictEqual(v.filteredRows().length, 1000);

	status = { ready: true, blockers: [], warnings: [] };
	await v.loadLoggingStatus();
	assert.strictEqual(v.weakDevice, false, 'missing weak-device flag must not enable the cap');
	assert.strictEqual(v.displayRowCap(), 2000);

	status = { weak_device: 'true', ready: true, blockers: [], warnings: [] };
	await v.loadLoggingStatus();
	assert.strictEqual(v.weakDevice, false, 'string weak-device flag must not enable the cap');
	assert.strictEqual(v.displayRowCap(), 2000);

	status = { weak_device: true, ready: true, blockers: [], warnings: [] };
	await v.loadLoggingStatus();
	assert.strictEqual(v.weakDevice, true);
	assert.strictEqual(v.displayRowCap(), 250);

	rejectStatus = true;
	await v.loadLoggingStatus();
	assert.strictEqual(v.weakDevice, true, 'status failure must preserve weak-device state');
	assert.strictEqual(v.displayRowCap(), 250, 'status failure must preserve the display cap');
	assert.strictEqual(v.filteredRows().length, 250);
	console.log('fwlive-view layer2: weak-device display cap OK');
}

async function testLoggingStatusFailurePreservesToolbar() {
	let rejectStatus = false;
	let writes = 0;
	const goodStatus = {
		wan_zone: 'wan',
		wan_log: false,
		wan_log_limit: null,
		blockers: [],
		warnings: []
	};
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.logging_status': async function () {
				if (rejectStatus) throw new Error('logging status unavailable');
				return goodStatus;
			},
			'fwlive.enable_wan_logging': async function () {
				writes++;
				return { ok: true, changed: true };
			}
		}
	});
	const v = h.view;
	v.updateBackendUi = function () {};
	v.updateEmptyStateUi = function () {};
	const bar = h.document.getElementById('fwlive-logging-bar');
	bar.style = { display: '' };
	await v.loadLoggingStatus();
	assert.deepStrictEqual(v.loggingStatus, goodStatus);
	assert.strictEqual(bar.childNodes[0].tagName, 'button');

	rejectStatus = true;
	await v.loadLoggingStatus();
	assert.deepStrictEqual(
		v.loggingStatus,
		goodStatus,
		'status failure must keep the last good state'
	);
	assert.match(String(v.loggingNotice), /last known state/);
	assert.strictEqual(bar.childNodes[0].tagName, 'button', 'toolbar must remain actionable');
	assert.match(collectText(bar), /last known state/, 'toolbar must show the last-known notice');
	const noticeEl = bar.childNodes[1];
	assert.ok(noticeEl, 'toolbar must append a notice node after the button');
	assert.strictEqual(noticeEl.tagName, 'span');
	assert.deepEqual(noticeEl._innerHTMLWrites || [], [], 'toolbar notice must be a text node');

	await v.handleEnableLogging();
	assert.equal(
		v.loggingStatus && v.loggingStatus.wan_log,
		false,
		'failed refresh after enable must keep last-known wan_log'
	);
	assert.match(collectText(bar), /Refresh logging status/);
	assert.doesNotMatch(collectText(bar), /Enable logging|WAN drop\/reject logging is on/);
	assert.equal(v.shouldShowLoggingConsent(), false, 'stale status must not offer another write');
	await v.handleEnableLogging();
	assert.equal(writes, 1, 'stale controls must not repeat a write');

	rejectStatus = false;
	goodStatus.wan_log = true;
	await v.refreshLoggingStatus();
	assert.equal(writes, 1);
	assert.match(collectText(bar), /WAN logging on/);
	assert.equal(
		String(v.loggingNotice),
		'',
		'a later successful status refresh must clear the consumed toggle notice'
	);
	assert.equal(v.loggingStatus && v.loggingStatus.wan_log, true);
	assert.equal(collectText(bar).indexOf('last known state'), -1);
	console.log('fwlive-view layer2: logging status failure preserves toolbar OK');
}

async function testVisibilityStopsPoll() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.ensurePollCoordinator().startPolling();
	v.setPollCadence(1);
	h.poll.clearOps();

	h.setHidden(true);
	const ops = h.poll.ops();
	assert.ok(
		ops.some(function (o) {
			return o.op === 'remove';
		}),
		'hidden must remove poll'
	);

	await v.requestPoll();
	assert.strictEqual(
		v.ensurePollCoordinator().getState().inFlight,
		false,
		'hidden request is a no-op'
	);

	h.poll.clearOps();
	h.setHidden(false);
	const ops2 = h.poll.ops();
	assert.ok(
		ops2.some(function (o) {
			return o.op === 'add';
		}),
		'visible must re-add poll'
	);
	console.log('fwlive-view layer2: visibility gate OK');
}

async function testEpochDiscardsStale() {
	let release;
	const gate = new Promise(function (r) {
		release = r;
	});
	let calls = 0;
	const row = {
		id: 42,
		time: 1717675742,
		msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=192.168.1.150 DST=8.8.8.8 PROTO=TCP SPT=49210 DPT=443'
	};
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				calls++;
				await gate;
				return { log: [row], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.tablePaused = true;
	const p = v.requestPoll();
	assert.strictEqual(calls, 1);
	const epochAtStart = v.currentPollEpoch();
	v.ensurePollCoordinator().startPolling();
	h.setHidden(true);
	assert.notStrictEqual(v.currentPollEpoch(), epochAtStart);
	release();
	await p;
	assert.strictEqual(v.entries.length, 0, 'stale epoch must not apply rows');
	/* The stale request is still the only request, so its completion releases
	 * the coordinator. A later visible catch-up can then start normally. */
	assert.strictEqual(
		v.ensurePollCoordinator().getState().inFlight,
		false,
		'completed stale poll must release the guard'
	);

	/* Control: visible catch-up ingests. */
	h.setRpcMock('fwlive.poll', async function () {
		return { log: [row], adaptive: 1 };
	});
	h.setHidden(false);
	await waitFor(() => v.entries.length >= 1);
	assert.ok(v.entries.length >= 1, 'fresh epoch must apply rows');
	console.log('fwlive-view layer2: epoch discard OK');
}

async function testHideShowWhileInFlightNoOverlap() {
	let release1;
	let release2;
	const gate1 = new Promise(function (r) {
		release1 = r;
	});
	const gate2 = new Promise(function (r) {
		release2 = r;
	});
	let calls = 0;
	const row = {
		id: 99,
		time: 1717675742,
		msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=192.168.1.150 DST=8.8.8.8 PROTO=TCP SPT=49210 DPT=443'
	};
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				calls++;
				if (calls === 1) await gate1;
				else await gate2;
				return { log: [row], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.ensurePollCoordinator().startPolling();
	v.tablePaused = true;

	const first = v.requestPoll();
	assert.strictEqual(calls, 1);
	assert.strictEqual(v.ensurePollCoordinator().getState().inFlight, true);

	/* Hide while RPC outstanding — bumps epoch; stale must not clear catch-up guard. */
	h.setHidden(true);
	assert.ok(v.currentPollEpoch() >= 1);

	/* Show queues catch-up while the first request is still gated. */
	h.setHidden(false);
	assert.strictEqual(calls, 1, 'resume catch-up must not overlap the hidden request');
	assert.strictEqual(
		v.ensurePollCoordinator().getState().inFlight,
		true,
		'hidden request retains the in-flight guard'
	);

	/* Stale first completes — the queued catch-up may now start. */
	release1();
	await first;
	assert.strictEqual(
		v.ensurePollCoordinator().getState().inFlight,
		true,
		'queued catch-up owns the in-flight guard'
	);
	assert.strictEqual(calls, 2, 'stale completion must start the queued catch-up');

	release2();
	await waitFor(() => !v.ensurePollCoordinator().getState().inFlight);
	assert.strictEqual(
		v.ensurePollCoordinator().getState().inFlight,
		false,
		'catch-up finally clears its own guard'
	);
	assert.ok(v.entries.length >= 1);
	const ids = {};
	for (let i = 0; i < v.entries.length; i++) ids[v.entries[i].id] = true;
	assert.strictEqual(
		Object.keys(ids).length,
		1,
		'must not double-apply the same row from stale+catch-up'
	);
	console.log('fwlive-view layer2: hide/show while in-flight OK');
}

async function testRefreshTriggersSerialize() {
	const gates = [];
	const releases = [];
	for (let i = 0; i < 3; i++) {
		gates.push(
			new Promise(function (resolve) {
				releases.push(resolve);
			})
		);
	}
	let calls = 0;
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				const n = calls++;
				await gates[n];
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.updateStreamControlsUi = function () {};
	v.updateStatus = function () {};
	v.renderRows = function () {};
	v.updateHash = function () {};
	v.saveRowLimit = function () {};
	v.tablePaused = false;

	const first = v.requestPoll();
	v.onPauseClick();
	v.onRowLimitChange({ target: { value: '50' } });
	assert.strictEqual(calls, 1, 'Pause and Limit must not overlap the active request');

	releases[0]();
	await first;
	await waitFor(() => calls === 2);
	assert.strictEqual(calls, 2, 'Pause and Limit must coalesce into one follow-up');

	/* Resume arrives while the queued follow-up is active. */
	v.onPauseClick();
	assert.strictEqual(calls, 2, 'Resume must also queue behind the active request');
	releases[1]();
	await waitFor(() => calls === 3);
	assert.strictEqual(calls, 3, 'Resume must start only after the prior request completes');
	releases[2]();
	await waitFor(() => !v.ensurePollCoordinator().getState().inFlight);
	assert.strictEqual(
		v.ensurePollCoordinator().getState().inFlight,
		false,
		'all serialized requests must settle'
	);

	/* Startup uses the same coordinator entry point. */
	const h2 = loadFwliveView();
	const v2 = h2.view;
	let startupRequests = 0;
	v2.loadRulesMap = function () {
		return Promise.resolve();
	};
	v2.loadLoggingStatus = function () {
		return Promise.resolve();
	};
	v2.catchUpPoll = function () {
		startupRequests++;
		return Promise.resolve();
	};
	await v2.load();
	assert.strictEqual(startupRequests, 1, 'startup must use the coordinator');
	console.log('fwlive-view layer2: refresh triggers serialize OK');
}

async function testCadenceHysteresis() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	const c = loadFwliveModule('constants');
	v.ensurePollCoordinator().startPolling();
	v.serverAdaptive = 1;
	v.setPollCadence(c.POLL_CADENCE_FAST_S);
	h.poll.clearOps();

	for (let i = 0; i < c.POLL_RTT_STREAK; i++) v.notePollRtt(c.POLL_RTT_SLOW_MS + 50, false);

	assert.strictEqual(v.ensurePollCoordinator().getState().cadenceSec, c.POLL_CADENCE_SLOW_S);
	assert.strictEqual(v.degradedSampling, true);
	assert.ok(
		h.poll.ops().some(function (o) {
			return o.op === 'add' && o.interval === c.POLL_CADENCE_SLOW_S;
		})
	);

	v.resetRttHistory();
	for (let i = 0; i < c.POLL_RTT_STREAK; i++) v.notePollRtt(50, false);
	assert.strictEqual(v.ensurePollCoordinator().getState().cadenceSec, c.POLL_CADENCE_FAST_S);
	assert.strictEqual(v.degradedSampling, false);
	console.log('fwlive-view layer2: cadence hysteresis OK');
}

async function testAdaptiveOffDisablesBackoff() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 0, truncated: 1, shed: { level: 'hot', limit: 250 } };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	const c = loadFwliveModule('constants');
	v.ensurePollCoordinator().startPolling();
	await v.fetchEntries();
	assert.strictEqual(v.serverAdaptive, 0);
	assert.strictEqual(v.serverTruncated, 1);
	v.notePollRtt(5000, false);
	v.notePollRtt(5000, false);
	v.notePollRtt(5000, false);
	assert.strictEqual(
		v.ensurePollCoordinator().getState().cadenceSec,
		c.POLL_CADENCE_FAST_S,
		'adaptive:0 keeps 1s'
	);
	assert.strictEqual(v.degradedSampling, false);
	v.diagnosticMode = true;
	v.updateAdaptiveBanner();
	const el = h.document.getElementById('fwlive-adaptive');
	assert.ok(el);
	assert.strictEqual(el.style.display, 'block', 'adaptive:0 states protection is disabled');
	assert.match(el.textContent, /protection is disabled/i);
	assert.match(v.statusSuffix(), /server limited fetch/, 'status line matches banner at adaptive:0');
	assert.match(el.textContent, /Server limited fetch/, 'banner reports the same poll cap');
	console.log('fwlive-view layer2: adaptive:0 gate OK');
}

async function testFileByteLimitShownWithoutDiagnostics() {
	const replies = [
		{ log: [], adaptive: 0, truncated: 1, file_byte_limited: 1 },
		{ log: [], adaptive: 0 },
		{ log: [], adaptive: 1, truncated: 1, file_byte_limited: 1 },
		{ log: [], error: 'log_read_failed' }
	];
	const h = loadFwliveView({
		rpcMocks: { 'fwlive.poll': async () => replies.shift() }
	});
	const v = h.view;
	v.ensurePollCoordinator().startPolling();
	v.diagnosticMode = false;
	const status = h.document.getElementById('fwlive-status');
	await v.fetchEntries();
	v.updateStatus();
	assert.match(status.textContent, /server limited fetch/, 'file cap appears with no live rows');
	await v.fetchEntries();
	v.updateStatus();
	assert.doesNotMatch(status.textContent, /server limited fetch/, 'a short file clears the cap label');
	v.tablePaused = true;
	await v.fetchEntries();
	v.updateStatus();
	assert.match(status.textContent, /server limited fetch/, 'adaptive-on file cap appears with no paused rows');
	v.diagnosticMode = true;
	v.summaryMode = false;
	await v.fetchEntries();
	assert.strictEqual(v.serverTruncated, 0, 'failed poll clears the prior sample truncation state');
	assert.strictEqual(v.serverFileByteLimited, false, 'failed poll clears the prior file-cap state');
	assert.doesNotMatch(v.statusSuffix(), /server limited fetch/, 'failed read clears the cap label');
	const failedBanner = h.document.getElementById('fwlive-adaptive');
	assert.doesNotMatch(
		failedBanner.textContent,
		/Configured System Log file exceeded the byte limit|Server limited fetch:/,
		'failed poll does not retain a stale cap or adaptive-limit explanation'
	);
	// Diagnostics must describe the file cap independently of adaptive shedding.
	const banner = h.document.getElementById('fwlive-adaptive');
	v.serverTruncated = 1;
	v.serverFileByteLimited = true;
	v.serverShed = null;
	v.lastPollRequestedLines = 1000;
	v.lastPollEffectiveLimit = 1000;
	v.updateAdaptiveBanner();
	assert.match(banner.textContent, /Configured System Log file exceeded the byte limit/);
	assert.doesNotMatch(banner.textContent, /Server limited fetch:/);
	v.serverShed = { level: 'hot', limit: 250 };
	v.lastPollEffectiveLimit = 250;
	v.updateAdaptiveBanner();
	assert.match(banner.textContent, /Configured System Log file exceeded the byte limit/);
	assert.match(banner.textContent, /Server limited fetch: the router is under load/);
	v.serverShed = null;
	v.updateAdaptiveBanner();
	assert.match(banner.textContent, /Server limited fetch: this poll returned fewer lines/);
	v.serverFileByteLimited = false;
	v.serverTruncated = 0;
	v.lastPollEffectiveLimit = 1000;
	v.updateAdaptiveBanner();
	assert.doesNotMatch(banner.textContent, /byte limit|Server limited fetch:/);
	v.diagnosticMode = false;
	v.serverFileByteLimited = true;
	v.updateAdaptiveBanner();
	assert.strictEqual(banner.textContent, '', 'diagnostic banner stays hidden without diag=1');
	console.log('fwlive-view layer2: file byte cap shown without diagnostics OK');
}

/* One name per load condition: each status-line tag opens its banner sentence. */
async function testLoadConditionVocabulary() {
	const cases = [
		['polling slowed', 'fwlive-adaptive', (v) => (v.degradedSampling = true)],
		['server limited fetch', 'fwlive-adaptive', (v) => (v.serverTruncated = 1)],
		[
			'server limited fetch',
			'fwlive-adaptive',
			(v) => {
				v.serverTruncated = 1;
				v.serverShed = { level: 'hot', limit: 25 };
			}
		],
		['hostname lookup paused', 'fwlive-adaptive', (v) => (v.resolveLoadShed = true)],
		[
			'display limited to 250 rows',
			'fwlive-adaptive',
			(v) => {
				v.weakDevice = true;
				v.rowLimit = 1000;
			}
		],
		[
			'table refresh throttled',
			'fwlive-flood',
			(v) => (v.ensureRenderScheduler().isFloodSuppressed = () => true)
		]
	];
	for (const [tag, bannerId, apply] of cases) {
		const h = loadFwliveView();
		const v = h.view;
		v.serverAdaptive = 1;
		v.diagnosticMode = true;
		apply(v);
		v.updateAdaptiveBanner();
		v.updateFloodBanner();
		const banner = String(h.document.getElementById(bannerId).textContent);
		assert.ok(v.statusSuffix().includes(tag), `status line must carry "${tag}"`);
		assert.ok(
			banner.includes(tag) || banner.includes(tag.charAt(0).toUpperCase() + tag.slice(1)),
			`banner must use the status tag "${tag}": ${banner}`
		);
	}
	console.log('fwlive-view layer2: load-condition vocabulary OK');
}

async function testShippedHidesUnactionableDiagnostics() {
	const h = loadFwliveView();
	const v = h.view;
	v.serverAdaptive = 1;
	v.degradedSampling = true;
	v.serverTruncated = 1;
	v.resolveLoadShed = true;
	v.weakDevice = true;
	v.rowLimit = 1000;
	v.ensureRenderScheduler().isFloodSuppressed = () => true;
	v.updateAdaptiveBanner();
	v.updateFloodBanner();
	const adaptive = h.document.getElementById('fwlive-adaptive');
	const suffix = v.statusSuffix();
	assert.strictEqual(v.diagnosticMode, false);
	assert.strictEqual(adaptive.style.display, 'none', 'shipped UI hides the gray adaptive banner');
	assert.strictEqual(adaptive.textContent, '');
	assert.ok(suffix.includes('display limited to 250 rows'));
	assert.ok(suffix.includes('table refresh throttled'));
	assert.ok(!suffix.includes('polling slowed'));
	assert.ok(!suffix.includes('server limited fetch'));
	assert.ok(!suffix.includes('hostname lookup paused'));
	assert.match(
		String(h.document.getElementById('fwlive-flood').textContent),
		/table refresh throttled/i
	);

	v.diagnosticMode = true;
	v.updateAdaptiveBanner();
	v.updateFloodBanner();
	const revealed = v.statusSuffix();
	assert.ok(revealed.includes('polling slowed'), 'diag=1 must show polling slowed');
	assert.ok(revealed.includes('server limited fetch'), 'diag=1 must show server limited fetch');
	assert.ok(
		revealed.includes('hostname lookup paused'),
		'diag=1 must show hostname lookup paused'
	);
	assert.match(
		String(h.document.getElementById('fwlive-adaptive').textContent),
		/polling slowed|Polling slowed/i
	);
	assert.match(
		String(h.document.getElementById('fwlive-flood').textContent),
		/table refresh throttled/i,
		'actionable flood banner stays visible with diag=1'
	);
	console.log('fwlive-view layer2: shipped UI hides unactionable diagnostics OK');
}

async function testResolveLoadShed() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {}, disabled: 'load' };
			}
		}
	});
	const v = h.view;
	v.showHostnames = true;
	v.hostnameCache = new Map();
	v.hostnameFailed = new Map();
	await v.resolveHostnamesForEntries([{ id: '1', src: '192.0.2.1', dst: '198.51.100.1' }]);
	assert.strictEqual(v.resolveLoadShed, true);
	assert.strictEqual(v.hostnameCache.size, 0, 'must not cache names on load shed');
	assert.strictEqual(v.hostnameFailed.size, 0, 'must not mark DNS fails on load shed');
	console.log('fwlive-view layer2: resolve disabled:load OK');
}

async function testResolveReplyShapes() {
	const h = loadFwliveView();
	const v = h.view;
	assert.deepStrictEqual(v.resolveNamesFromReply({ names: { '192.0.2.1': 'router.example' } }), {
		'192.0.2.1': 'router.example'
	});
	assert.deepStrictEqual(v.resolveNamesFromReply({ '198.51.100.1': 'host.example' }), {
		'198.51.100.1': 'host.example'
	});
	assert.strictEqual(v.resolveNamesFromReply(null), null);
	assert.strictEqual(v.resolveNamesFromReply([]), null);
	console.log('fwlive-view layer2: resolve reply shapes OK');
}

async function testWarmHostnameTogglePaintsCache() {
	const h = loadFwliveView();
	const v = h.view;
	const ip = '192.0.2.1';
	const renders = [];
	let resolves = 0;
	v.entries = [{ id: 'warm', src: ip, dst: '198.51.100.1' }];
	v.hostnameCache = new Map([[ip, 'router.example']]);
	v.hostnameFailed = new Map();
	v.renderRows = function (force) {
		renders.push(force);
	};
	v.resolveHostnamesForEntries = function () {
		resolves++;
		return Promise.resolve();
	};

	v.onShowHostnamesChange({ target: { checked: false } });
	assert.deepStrictEqual(renders, [true], 'turning names off must repaint');
	renders.length = 0;
	v.onShowHostnamesChange({ target: { checked: true } });
	assert.deepStrictEqual(
		renders,
		[true],
		'turning names on must repaint immediately from the warm cache'
	);
	assert.strictEqual(resolves, 1, 'toggle-on must still resolve cache misses');

	renders.length = 0;
	resolves = 0;
	v.tablePaused = true;
	v.onShowHostnamesChange({ target: { checked: false } });
	assert.deepStrictEqual(
		renders,
		[true],
		'hostname toggle must repaint from cache while paused'
	);
	console.log('fwlive-view layer2: warm hostname toggle paints cache OK');
}

async function testShedSurfacing() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return {
					log: [],
					adaptive: 1,
					truncated: 1,
					shed: { level: 'hot', limit: 250 }
				};
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	await v.fetchEntries();
	assert.strictEqual(v.serverTruncated, 1);
	assert.strictEqual(v.serverShed.limit, 250);
	v.degradedSampling = true;
	v.diagnosticMode = true;
	v.updateAdaptiveBanner();
	const el = h.document.getElementById('fwlive-adaptive');
	assert.strictEqual(el.style.display, 'block');
	assert.ok(String(el.textContent).indexOf('250') >= 0, 'banner must show the shed limit');
	console.log('fwlive-view layer2: shed surfacing OK');
}

async function testSlowStartupMountsSummary() {
	let pollCalls = 0;
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				pollCalls++;
				return { log: [], adaptive: 1, summary: {
					top_talkers: [{ value: '203.0.113.1', count: 2 }],
					top_drops: [], top_rules: []
				} };
			}
		}
	}, true);
	let clock = 0;
	h.view.nowMs = function () { clock += 1601; return clock; };
	await h.view.load();
	assert.strictEqual(pollCalls, 1, 'startup must use one poll');
	assert.strictEqual(h.view.summaryMode, true);
	assert.strictEqual(h.document.getElementById('fwlive-summary'), null);
	h.render();
	h.view.addFooter();
	assert.strictEqual(h.document.getElementById('fwlive-summary').style.display, 'block');
	assert.match(h.document.getElementById('fwlive-summary-body').textContent, /203\.0\.113\.1/);
	assert.strictEqual(h.document.getElementById('fwlive-scroll').style.display, 'none');
	assert.strictEqual(h.document.getElementById('fwlive-empty').style.display, 'none');
	assert.strictEqual(pollCalls, 1, 'summary must hydrate without a second poll');
	h.view.disposeView();
	console.log('fwlive-view layer2: slow startup mounts summary OK');
}

async function testSummaryFallbackAndRecovery() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return {
					log: [],
					adaptive: 1,
					summary: {
						scope: 'top of shown sample',
						top_talkers: [{ value: '203.0.113.1', count: 2 }],
						top_drops: [{ value: 'drop', count: 2 }],
						top_rules: []
					}
				};
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	let clock = 0;
	v.nowMs = function () {
		clock += 1601;
		return clock;
	};
	await v.fetchEntries();
	assert.strictEqual(v.summaryMode, true, 'first slow RTT must enter summary mode');
	assert.strictEqual(h.document.getElementById('fwlive-summary').style.display, 'block');
	assert.strictEqual(h.document.getElementById('fwlive-scroll').style.display, 'none');
	assert.ok(
		h.document.getElementById('fwlive-summary-body').textContent.indexOf('203.0.113.1') >= 0
	);

	let renders = 0;
	v.renderRows = function () {
		renders++;
	};
	v.entries = [{ id: '1', src: '203.0.113.1', dst: '198.51.100.1' }];
	const emptyEl = h.document.getElementById('fwlive-empty');
	emptyEl.style.display = 'none';
	v.tablePaused = true;
	for (let i = 0; i < 3; i++) v.notePollRtt(50, false);
	assert.strictEqual(v.summaryMode, false, 'three fast RTTs must restore rows');
	assert.strictEqual(renders, 0, 'summary recovery must not reveal rows while paused');
	assert.strictEqual(h.document.getElementById('fwlive-summary').style.display, 'none');
	assert.strictEqual(
		emptyEl.style.display,
		'none',
		'empty panel must stay hidden when filtered rows exist while paused'
	);
	console.log('fwlive-view layer2: summary fallback/recovery OK');
}

function applySummaryPoll(view, id, ip, rtt, summary, includeSummary) {
	const reply = {
		adaptive: 1,
		log: [{
			id: id,
			time: 1704067200 + id,
			msg: 'fw4: DROP IN=wan OUT= SRC=' + ip + ' DST=192.0.2.2 PROTO=TCP DPT=22'
		}]
	};
	if (includeSummary) reply.summary = summary;
	view.applyPollReply({ rtt: rtt, reply: reply }, {
		resumeMerge: false,
		pausedAtStart: false,
		fetchLines: 200,
		beforeLength: view.entries.length
	});
}

function summaryFor(ip, count) {
	return {
		top_talkers: [{ value: ip, count: count }],
		top_drops: [{ value: 'drop-' + count, count: count }],
		top_rules: []
	};
}

async function testSummaryLabelsUnfilteredSample() {
	const h = loadFwliveView();
	const v = h.view;
	h.document.getElementById('fwlive-src').value = '192.0.2.1';
	const reply = {
		adaptive: 1,
		log: ['192.0.2.1', '192.0.2.2'].map(function (ip, i) {
			return { id: i + 1, time: 1704067200 + i,
				msg: 'fw4: DROP IN=wan SRC=' + ip + ' DST=198.51.100.1 PROTO=TCP' };
		}),
		summary: { top_talkers: [{ value: '192.0.2.2', count: 1 }], top_drops: [], top_rules: [] }
	};
	v.applyPollReply({ rtt: 1601, reply: reply }, {
		resumeMerge: false, pausedAtStart: false, fetchLines: 200, beforeLength: 0
	});
	assert.deepStrictEqual(v.filteredRows().map((row) => row.src), ['192.0.2.1']);
	const summary = h.document.getElementById('fwlive-summary-body').textContent;
	assert.match(summary, /Fetched sample, before table filters and display limits\./);
	assert.match(summary, /192\.0\.2\.2/);
	console.log('fwlive-view layer2: summary labels unfiltered sample OK');
}

async function testActiveSummaryRefreshAndInvalidation() {
	const h = loadFwliveView();
	const v = h.view;
	v.nowMs = function () { return 10000; };
	applySummaryPoll(v, 1, '203.0.113.1', 1601, summaryFor('203.0.113.1', 1), true);
	assert.strictEqual(v.summaryMode, true, 'slow successful poll must enter summary mode');

	for (let id = 2; id <= 4; id++) {
		applySummaryPoll(v, id, '203.0.113.2', 700, summaryFor('203.0.113.2', id), true);
		assert.strictEqual(v.summaryMode, true, 'middle-band poll must keep summary mode active');
		assert.strictEqual(v.summaryData.top_talkers[0].value, '203.0.113.2');
		assert.strictEqual(v.summaryData.top_talkers[0].count, id);
		assert.match(h.document.getElementById('fwlive-summary-body').textContent, /203\.0\.113\.2/);
	}
	assert.strictEqual(v.entries[v.entries.length - 1].src, '203.0.113.2');

	applySummaryPoll(v, 5, '203.0.113.2', 700, undefined, false);
	assert.strictEqual(v.summaryData, null, 'a successful reply with no summary must invalidate prior data');
	assert.match(
		h.document.getElementById('fwlive-summary-body').textContent,
		/Summary data is unavailable/
	);
	assert.doesNotMatch(
		h.document.getElementById('fwlive-summary-body').textContent,
		/203\.0\.113\.2/,
		'missing summary must not leave old values visible'
	);

	applySummaryPoll(v, 6, '203.0.113.2', 700, {
		top_talkers: [],
		top_drops: [],
		top_rules: []
	}, true);
	const body = h.document.getElementById('fwlive-summary-body').textContent;
	assert.match(body, /Top talkers:\nnone/);
	assert.doesNotMatch(body, /203\.0\.113\.2/, 'empty summary must replace previous values');
	console.log('fwlive-view layer2: active summary refresh/invalidation OK');
}

async function testSummaryFastRecoveryUsesSuccessfulReplies() {
	const h = loadFwliveView();
	const v = h.view;
	v.nowMs = function () { return 10000; };
	applySummaryPoll(v, 1, '203.0.113.1', 1601, summaryFor('203.0.113.1', 1), true);
	applySummaryPoll(v, 2, '203.0.113.2', 100, summaryFor('203.0.113.2', 2), true);
	assert.strictEqual(v.summaryMode, true, 'first fast reply must not end recovery hysteresis');
	assert.strictEqual(v.summaryData.top_talkers[0].value, '203.0.113.2');
	applySummaryPoll(v, 3, '203.0.113.3', 100, summaryFor('203.0.113.3', 3), true);
	assert.strictEqual(v.summaryMode, true, 'second fast reply must not end recovery hysteresis');
	assert.strictEqual(v.summaryData.top_talkers[0].value, '203.0.113.3');
	applySummaryPoll(v, 4, '203.0.113.4', 100, summaryFor('203.0.113.4', 4), true);
	assert.strictEqual(v.summaryMode, false, 'third fast reply must restore normal rows');
	assert.strictEqual(v.summaryData, null, 'leaving summary mode must clear compact data');
	console.log('fwlive-view layer2: successful fast-poll summary recovery OK');
}

async function testSummaryShowRowsRepaintOnPoll() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return {
					log: [{ id: '1', src: '203.0.113.1', dst: '198.51.100.1' }],
					adaptive: 1,
					summary: {
						scope: 'top of shown sample',
						top_talkers: [{ value: '203.0.113.1', count: 2 }],
						top_drops: [{ value: 'drop', count: 2 }],
						top_rules: []
					}
				};
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.summaryMode = true;
	v.summaryRowsShown = true;
	v.tablePaused = false;
	const paints = [];
	v.scheduleRenderRows = function (force) {
		paints.push(!!force);
	};

	await v.runPollRequest(v.currentPollEpoch());
	assert.ok(paints.length >= 1, 'Show rows in summary must schedule row paint on later polls');

	paints.length = 0;
	v.summaryRowsShown = false;
	await v.runPollRequest(v.currentPollEpoch());
	assert.strictEqual(paints.length, 0, 'summary without Show rows must not paint the table');
	console.log('fwlive-view layer2: summary Show rows poll paint OK');
}

async function testSummaryEmptyStaysHiddenOnRepaint() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return {
					log: [],
					adaptive: 1,
					summary: {
						scope: 'top of shown sample',
						top_talkers: [],
						top_drops: [],
						top_rules: []
					}
				};
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	const empty = h.document.getElementById('fwlive-empty');
	const tableEl = h.document.getElementById('fwlive-table');
	const tbody = { childNodes: [] };
	tableEl.querySelector = function (sel) {
		return sel === 'tbody' ? tbody : null;
	};
	v.entries = [];
	v.updateLoggingToolbarUi = function () {};
	v.renderFilterChips = function () {};
	v.updateStatus = function () {};
	v.updateHash = function () {};
	v.enterSummaryMode({
		scope: 'top of shown sample',
		top_talkers: [],
		top_drops: [],
		top_rules: []
	});
	assert.strictEqual(empty.style.display, 'none', 'summary must hide empty-state');
	v.renderRows(true);
	assert.strictEqual(
		empty.style.display,
		'none',
		'summary repaint must not re-reveal empty-state'
	);
	v.summaryRowsShown = true;
	v.updateSummaryUi();
	assert.strictEqual(empty.style.display, 'block', 'Show rows with no matches shows empty-state');
	console.log('fwlive-view layer2: summary empty-state stays hidden OK');
}

async function testStreakResetOnAdaptiveOff() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	const c = loadFwliveModule('constants');
	v.ensurePollCoordinator().startPolling();
	v.serverAdaptive = 1;
	v.setPollCadence(c.POLL_CADENCE_FAST_S);
	h.poll.clearOps();

	/* Two slow samples: below the N=3 streak, no trip. */
	v.notePollRtt(c.POLL_RTT_SLOW_MS + 50, false);
	v.notePollRtt(c.POLL_RTT_SLOW_MS + 50, false);
	assert.strictEqual(v.ensurePollCoordinator().getState().cadenceSec, c.POLL_CADENCE_FAST_S);

	/* adaptive:0 window must drop the partial streak. */
	v.serverAdaptive = 0;
	v.notePollRtt(c.POLL_RTT_SLOW_MS + 50, false);
	assert.strictEqual(v.rttStreakCount, 0);

	/* Re-enable: two slows must still not trip; the third does. */
	v.serverAdaptive = 1;
	v.notePollRtt(c.POLL_RTT_SLOW_MS + 50, false);
	v.notePollRtt(c.POLL_RTT_SLOW_MS + 50, false);
	assert.strictEqual(v.ensurePollCoordinator().getState().cadenceSec, c.POLL_CADENCE_FAST_S);
	v.notePollRtt(c.POLL_RTT_SLOW_MS + 50, false);
	assert.strictEqual(v.ensurePollCoordinator().getState().cadenceSec, c.POLL_CADENCE_SLOW_S);
	console.log('fwlive-view layer2: adaptive:0 streak reset OK');
}

async function testResolveShedCooldown() {
	let calls = 0;
	let shed = true;
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				calls++;
				return shed ? { names: {}, disabled: 'load' } : { names: {} };
			}
		}
	});
	const v = h.view;
	v.showHostnames = true;
	v.hostnameCache = new Map();
	v.hostnameFailed = new Map();
	assert.strictEqual(v.resolveShedUntil, 0, 'resolve shed deadline starts declared and clear');
	const entries = [{ id: '1', src: '192.0.2.1', dst: '198.51.100.1' }];
	await v.resolveHostnamesForEntries(entries);
	assert.strictEqual(v.resolveLoadShed, true);
	assert.strictEqual(calls, 1);

	/* Cooldown: same poll must not re-ask while the router sheds load. */
	await v.resolveHostnamesForEntries(entries);
	assert.strictEqual(calls, 1, 'shed cooldown must skip resolve retry');

	/* After cooldown with a healthy reply, shed clears. */
	shed = false;
	v.resolveShedUntil = v.nowMs() - 1;
	await v.resolveHostnamesForEntries(entries);
	assert.strictEqual(calls, 2);
	assert.strictEqual(v.resolveLoadShed, false);
	console.log('fwlive-view layer2: resolve shed cooldown OK');
}

async function testResolveRpcErrorNoFailMark() {
	for (const code of ['no_resolver', 'jshn_missing']) {
		const h = loadFwliveView({
			rpcMocks: {
				'fwlive.poll': async function () {
					return { log: [], adaptive: 1 };
				},
				'fwlive.resolve': async function () {
					return { names: {}, error: code };
				}
			}
		});
		const v = h.view;
		v.showHostnames = true;
		v.hostnameCache = new Map();
		v.hostnameFailed = new Map();
		await v.resolveHostnamesForEntries([{ id: '1', src: '192.0.2.1', dst: '198.51.100.1' }]);
		assert.strictEqual(v.resolveLoadShed, false, code + ': rpc error is not load shed');
		assert.strictEqual(
			v.hostnameFailed.size,
			0,
			code + ': must not mark DNS fails on rpc error'
		);
		assert.strictEqual(v.hostnameCache.size, 0, code + ': must not cache names on rpc error');
	}
	console.log('fwlive-view layer2: resolve rpc error OK');
}

async function testResolveRpcErrorBacksOff() {
	for (const failure of ['no_resolver', 'resolve_unavailable', 'invalid_input', 'throw']) {
		let calls = 0;
		let healthy = false;
		const h = loadFwliveView({
			rpcMocks: {
				'fwlive.poll': async function () {
					return { log: [], adaptive: 1 };
				},
				'fwlive.resolve': async function () {
					calls++;
					if (healthy) return { names: { '192.0.2.1': 'host.example' } };
					if (failure === 'throw') throw new Error('rpc unavailable');
					return { names: {}, error: failure };
				}
			}
		});
		const v = h.view;
		v.showHostnames = true;
		v.hostnameCache = new Map();
		v.hostnameFailed = new Map();
		const entries = [{ id: '1', src: '192.0.2.1', dst: '198.51.100.1' }];
		await v.resolveHostnamesForEntries(entries);
		await v.resolveHostnamesForEntries(entries);
		await v.resolveHostnamesForEntries(entries);
		assert.strictEqual(calls, 1, failure + ': resolver failures must not retry every poll');
		assert.strictEqual(v.hostnameFailed.size, 0, failure + ': back-off is not a DNS miss');

		v.resolveErrorUntil = v.nowMs() - 1;
		await v.resolveHostnamesForEntries(entries);
		assert.strictEqual(calls, 2, failure + ': resolve retries after the back-off');

		v.onShowHostnamesChange({ target: { checked: false } });
		v.onShowHostnamesChange({ target: { checked: true } });
		assert.strictEqual(v.resolveErrorUntil, 0, failure + ': re-enabling hostnames clears the back-off');
		await v.resolveHostnamesForEntries(entries);
		assert.strictEqual(calls, 3, failure + ': re-enabling hostnames retries immediately');

		healthy = true;
		v.resolveErrorUntil = 0;
		await v.resolveHostnamesForEntries(entries);
		assert.strictEqual(v.resolveErrorUntil, 0, failure + ': success clears the back-off');
		assert.strictEqual(v.hostnameCache.get('192.0.2.1'), 'host.example');
	}
	console.log('fwlive-view layer2: resolve rpc error back-off OK');
}

async function testResolveShedLabelClears() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {}, disabled: 'load' };
			}
		}
	});
	const v = h.view;
	v.showHostnames = true;
	v.hostnameCache = new Map();
	v.hostnameFailed = new Map();
	await v.resolveHostnamesForEntries([{ id: '1', src: '192.0.2.1', dst: '198.51.100.1' }]);
	assert.strictEqual(v.resolveLoadShed, true);

	/* Cooldown expired and nothing needs resolving: no reply can clear it. */
	v.resolveShedUntil = v.nowMs() - 1;
	await v.resolveHostnamesForEntries([]);
	assert.strictEqual(v.resolveLoadShed, false, 'expired shed must not stay paused without a lookup');
	assert.ok(!/hostname lookup paused/.test(v.statusSuffix()));

	await v.resolveHostnamesForEntries([{ id: '2', src: '192.0.2.2', dst: '198.51.100.1' }]);
	assert.strictEqual(v.resolveLoadShed, true);
	v.onShowHostnamesChange({ target: { checked: false } });
	assert.strictEqual(v.resolveLoadShed, false, 'turning hostnames off clears the paused state');
	assert.ok(!/hostname lookup paused/.test(v.statusSuffix()));
	console.log('fwlive-view layer2: resolve shed label clears OK');
}

async function testResolveTruncatedNoFailMark() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return {
					names: { '192.0.2.1': 'one.example', '198.51.100.1': '' },
					truncated: true
				};
			}
		}
	});
	const v = h.view;
	v.showHostnames = true;
	v.hostnameCache = new Map();
	v.hostnameFailed = new Map();
	await v.resolveHostnamesForEntries([
		{ id: '1', src: '192.0.2.1', dst: '198.51.100.1' },
		{ id: '2', src: '203.0.113.1', dst: '192.0.2.1' }
	]);
	assert.strictEqual(v.hostnameCache.get('192.0.2.1'), 'one.example');
	assert.strictEqual(
		v.hostnameFailed.has('198.51.100.1'),
		true,
		'truncated NXDOMAIN that was looked up must be fail-marked'
	);
	assert.strictEqual(
		v.hostnameFailed.has('203.0.113.1'),
		false,
		'truncated remainder must stay retryable'
	);
	assert.strictEqual(v.hostnameCache.has('198.51.100.1'), false);
	assert.strictEqual(v.hostnameCache.has('203.0.113.1'), false);
	console.log('fwlive-view layer2: resolve truncated reply OK');
}

async function testResumeStaleSkipsRender() {
	async function run(stale) {
		let release;
		const gate = new Promise(function (r) {
			release = r;
		});
		const h = loadFwliveView({
			rpcMocks: {
				'fwlive.poll': async function () {
					await gate;
					return { log: [], adaptive: 1 };
				},
				'fwlive.resolve': async function () {
					return { names: {} };
				}
			}
		});
		const v = h.view;
		v.updateStreamControlsUi = function () {};
		let renders = 0;
		v.renderRows = function () {
			renders++;
		};
		v.tablePaused = true;
		v.onPauseClick();
		v.ensurePollCoordinator().startPolling();
		if (stale) h.setHidden(true);
		release();
		await waitFor(() => !v.ensurePollCoordinator().getState().inFlight);
		return renders;
	}
	assert.strictEqual(await run(true), 0, 'stale resume completion must not paint');
	assert.strictEqual(await run(false), 1, 'fresh resume completion must paint');
	console.log('fwlive-view layer2: stale resume render guard OK');
}

async function testResumeMergeSurvivesVisibilityRace() {
	async function run(staleFirst) {
		let releaseResume;
		let releaseCatchup;
		const resumeGate = new Promise(function (r) {
			releaseResume = r;
		});
		const catchupGate = new Promise(function (r) {
			releaseCatchup = r;
		});
		let calls = 0;
		const h = loadFwliveView({
			rpcMocks: {
				'fwlive.poll': async function () {
					calls++;
					if (calls === 1) await resumeGate;
					else await catchupGate;
					return {
						log: [
							{
								id: calls,
								time: 1717675742 + calls,
								msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=192.168.1.150 DST=8.8.8.8 PROTO=TCP SPT=49210 DPT=443'
							}
						],
						adaptive: 1
					};
				},
				'fwlive.resolve': async function () {
					return { names: {} };
				}
			}
		});
		const v = h.view;
		v.updateStreamControlsUi = function () {};
		v.entries = [{ id: 'pause-only', log_id: 0, timestamp: 1 }];
		v.tablePaused = true;
		v.ensurePollCoordinator().startPolling();

		/* Resume starts the first request with the pause-buffer merge obligation. */
		v.onPauseClick();
		assert.strictEqual(calls, 1);
		assert.strictEqual(v.resumeMerge, true);

		/* Hide/show abandons the first epoch and queues catch-up behind it. */
		h.setHidden(true);
		h.setHidden(false);
		assert.strictEqual(calls, 1, 'visibility catch-up must not overlap resume request');

		releaseResume();
		await waitFor(() => calls === 2);
		assert.strictEqual(calls, 2, 'queued visibility catch-up must start after resume request');
		assert.strictEqual(v.resumeMerge, true, 'stale completion must preserve merge obligation');
		releaseCatchup();

		await waitFor(() => v.resumeMerge === false);
		assert.strictEqual(
			v.resumeMerge,
			false,
			'current catch-up clears applied merge obligation'
		);
		assert.ok(
			v.entries.some(function (e) {
				return e.id === 'pause-only';
			}),
			'successful resume/catch-up must retain pause-only rows'
		);
	}

	await run(true);
	await run(false);
	console.log('fwlive-view layer2: resume merge visibility race OK');
}

async function testUnpauseDuringPausedPollRetainsBuffer() {
	let releaseFirst;
	let releaseCatchup;
	const firstGate = new Promise(function (r) {
		releaseFirst = r;
	});
	const catchupGate = new Promise(function (r) {
		releaseCatchup = r;
	});
	let calls = 0;
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				calls++;
				if (calls === 1) await firstGate;
				if (calls === 2) await catchupGate;
				return {
					log: [
						{
							id: calls,
							time: 1717675742 + calls,
							msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=192.168.1.150 DST=8.8.8.8 PROTO=TCP SPT=49210 DPT=443'
						}
					],
					adaptive: 1
				};
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.updateStreamControlsUi = function () {};
	v.rowLimit = 2;
	v.entries = [
		{ id: 'pause-only-old', log_id: 0, timestamp: 1 },
		{ id: 'pause-only-new', log_id: 1, timestamp: 2 }
	];
	v.tablePaused = true;
	v.ensurePollCoordinator().startPolling();

	const first = v.requestPoll();
	await waitFor(() => calls === 1);
	assert.strictEqual(calls, 1, 'paused poll must be active before unpause');

	v.onPauseClick();
	assert.strictEqual(v.tablePaused, false, 'unpause must change the table state immediately');
	releaseFirst();
	await first;
	await waitFor(() => calls === 2);
	assert.strictEqual(calls, 2, 'unpause must leave one queued catch-up poll');
	assert.ok(
		v.entries.some(function (e) {
			return e.id === 'pause-only-new';
		}),
		'poll started while paused must retain its buffer rows after unpause'
	);
	assert.ok(v.entries.length <= v.rowLimit, 'live row limit must apply after unpause');

	releaseCatchup();
	await waitFor(() => v.resumeMerge === false);
	assert.strictEqual(v.resumeMerge, false, 'catch-up poll must clear resumeMerge');
	assert.ok(
		v.entries.some(function (e) {
			return e.id === 'log:2';
		}),
		'catch-up poll must apply its live rows'
	);
	console.log('fwlive-view layer2: unpause during paused poll retains buffer OK');
}

async function testPauseDuringLivePollRetainsBuffer() {
	let releaseFirst;
	let releaseCatchup;
	const firstGate = new Promise(function (r) {
		releaseFirst = r;
	});
	const catchupGate = new Promise(function (r) {
		releaseCatchup = r;
	});
	let calls = 0;
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				calls++;
				if (calls === 1) await firstGate;
				if (calls === 2) await catchupGate;
				return {
					log: [
						{
							id: calls,
							time: 1717675742 + calls,
							msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=192.168.1.150 DST=8.8.8.8 PROTO=TCP SPT=49210 DPT=443'
						}
					],
					adaptive: 1
				};
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.updateStreamControlsUi = function () {};
	v.entries = [{ id: 'live-only', log_id: 0, timestamp: 1 }];
	v.tablePaused = false;
	v.ensurePollCoordinator().startPolling();

	const first = v.requestPoll();
	await waitFor(() => calls === 1);
	assert.strictEqual(calls, 1, 'live poll must be active before pause');

	v.onPauseClick();
	assert.strictEqual(v.tablePaused, true, 'pause must change the table state immediately');
	releaseFirst();
	await first;
	await waitFor(() => calls === 2);
	assert.strictEqual(calls, 2, 'pause must leave one queued catch-up poll');
	assert.ok(
		v.entries.some(function (e) {
			return e.id === 'live-only';
		}),
		'poll started while live must retain its existing rows after pause'
	);
	assert.ok(
		v.entries.some(function (e) {
			return e.id === 'log:1';
		}),
		'poll started while live must apply its new rows after pause'
	);

	releaseCatchup();
	await waitFor(() => !v.ensurePollCoordinator().getState().inFlight);
	console.log('fwlive-view layer2: pause during live poll retains buffer OK');
}

async function testResumeClearsPauseBufferLoading() {
	let release;
	const gate = new Promise(function (resolve) {
		release = resolve;
	});
	const h = loadFwliveView();
	const v = h.view;
	v.updateStreamControlsUi = function () {};
	v.renderRows = function () {};
	v.requestPoll = function () {
		return gate;
	};
	v.tablePaused = false;
	v.entries = [];

	v.onPauseClick();
	assert.strictEqual(v.pauseBufferLoading, true, 'Pause must mark the empty buffer as loading');
	v.onPauseClick();
	assert.strictEqual(
		v.pauseBufferLoading,
		false,
		'Resume must clear the pause loading state before the gated poll settles'
	);

	release();
	await gate;
	console.log('fwlive-view layer2: resume clears pause loading OK');
}

async function testStaleAnimationFrameIsDropped() {
	const frames = [];
	const h = loadFwliveView({
		requestAnimationFrame: function (fn) {
			frames.push(fn);
			return frames.length;
		},
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	let renders = 0;
	v.renderRows = function () {
		renders++;
	};

	v.scheduleRenderRows(true);
	assert.strictEqual(frames.length, 1);
	v.ensurePollCoordinator().startPolling();
	h.setHidden(true);
	frames.shift()();
	assert.strictEqual(renders, 0, 'old visibility epoch must not paint');

	/* A current-epoch request after the stale callback still gets a frame. */
	v.scheduleRenderRows(true);
	assert.strictEqual(frames.length, 1);
	frames.shift()();
	assert.strictEqual(renders, 1, 'current epoch must still paint');

	/* If the new request arrives before the old callback, requeue it. */
	v.scheduleRenderRows(true);
	h.setHidden(false);
	v.scheduleRenderRows(false);
	frames.shift()();
	assert.strictEqual(renders, 1, 'stale callback must not paint queued rows');
	assert.strictEqual(frames.length, 1, 'current request must be requeued');
	frames.shift()();
	assert.strictEqual(renders, 2);
	v.scheduleRenderRows(true);
	v.disposeView();
	frames.shift()();
	assert.strictEqual(renders, 2, 'disposed view must drop pending paint');
	console.log('fwlive-view layer2: stale animation frame guard OK');
}

async function testAnimationFrameAdaptersPreserveWindowReceiver() {
	const frames = [];
	let requestReceiver = null;
	let cancelReceiver = null;
	const h = loadFwliveView({
		requestAnimationFrame: function (fn) {
			requestReceiver = this;
			frames.push(fn);
			return 42;
		},
		cancelAnimationFrame: function (id) {
			cancelReceiver = this;
			assert.strictEqual(id, 42);
		}
	});

	h.view.scheduleRenderRows(true);
	h.view.disposeView();
	assert.strictEqual(
		requestReceiver,
		h.window,
		'requestAnimationFrame must keep window as receiver'
	);
	assert.strictEqual(
		cancelReceiver,
		h.window,
		'cancelAnimationFrame must keep window as receiver'
	);
	assert.strictEqual(frames.length, 1);
	console.log('fwlive-view layer2: animation-frame adapters preserve window receiver OK');
}

async function testLimitRefreshPreservesQueuedForce() {
	const frames = [];
	const h = loadFwliveView({
		requestAnimationFrame: (fn) => {
			frames.push(fn);
			return frames.length;
		}
	});
	const v = h.view;
	const renders = [];
	v.renderRows = (force) => renders.push(force);
	v.requestPoll = () =>
		Promise.resolve().then(() => {
			/* Model hostname resolution queuing a forced repaint before the
			 * refresh completion cleanup runs. */
			v.scheduleRenderRows(true);
		});

	v.scheduleRenderRows(false);
	v.onRowLimitChange({ target: { value: '500' } });
	assert.deepStrictEqual(renders, [true], 'Limit paints the current buffer immediately');
	await waitFor(() => renders.length === 2);
	assert.deepStrictEqual(renders, [true, true], 'Limit paints again after refresh');
	frames.shift()();
	assert.deepStrictEqual(
		renders,
		[true, true, true],
		'Limit cleanup cannot erase a force queued before cleanup'
	);
	console.log('fwlive-view layer2: Limit preserves queued force OK');
}

async function testLimitPaintDoesNotWaitForHostnames() {
	const frames = [];
	const h = loadFwliveView({
		requestAnimationFrame: (fn) => {
			frames.push(fn);
			return frames.length;
		}
	});
	const v = h.view;
	const renders = [];
	let releaseNames;
	let resolving = false;
	const names = new Promise((resolve) => {
		releaseNames = resolve;
	});
	v.fetchEntries = async () => {};
	v.resolveHostnamesForEntries = () => {
		resolving = true;
		return names;
	};
	v.renderRows = (force) => renders.push(force);
	const requestPoll = v.requestPoll.bind(v);
	let refresh;
	v.requestPoll = () => {
		refresh = requestPoll();
		return refresh;
	};

	v.onRowLimitChange({ target: { value: '500' } });
	await Promise.resolve();
	assert.strictEqual(resolving, true, 'poll must be waiting for hostname resolution');
	assert.strictEqual(frames.length, 1, 'fresh rows have a frame before names return');
	frames.shift()();
	assert.deepStrictEqual(
		renders,
		[true, true],
		'Limit refresh bypasses throttle before names return'
	);
	releaseNames();
	await refresh;
	await Promise.resolve();
	assert.deepStrictEqual(
		renders,
		[true, true, true],
		'completion preserves the final forced paint'
	);
	console.log('fwlive-view layer2: Limit paints before hostname completion OK');
}

async function testResolveCompletionDefersPaintWhilePaused() {
	let release;
	const gate = new Promise(function (r) {
		release = r;
	});
	const ip = '192.0.2.1';
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				await gate;
				return { names: { [ip]: 'router.example' } };
			}
		}
	});
	const v = h.view;
	v.showHostnames = true;
	v.hostnameCache = new Map();
	v.hostnameFailed = new Map();
	v.entries = [{ id: '1', src: ip, dst: '198.51.100.1' }];
	v.tablePaused = true;

	const renders = [];
	const scheduled = [];
	v.renderRows = function (force) {
		renders.push(force);
	};
	v.scheduleRenderRows = function (force) {
		scheduled.push(force);
	};

	const resolve = v.resolveHostnamesForEntries(v.filteredRows());
	/* This negative assertion observes an in-flight interval, so let the
	 * resolver enter its pending state before checking for an absent paint. */
	await sleep(10);
	assert.strictEqual(renders.length, 0, 'resolve must not paint while paused and in flight');
	assert.strictEqual(
		scheduled.length,
		0,
		'resolve must not schedule paint while paused and in flight'
	);
	assert.strictEqual(v.resolvePaintPending, false, 'pending flag waits for resolve completion');

	release();
	await resolve;
	assert.strictEqual(renders.length, 0, 'resolve completion must not paint while paused');
	assert.strictEqual(
		scheduled.length,
		0,
		'resolve completion must not schedule paint while paused'
	);
	assert.strictEqual(
		v.resolvePaintPending,
		true,
		'resolve completion must coalesce while paused'
	);
	assert.strictEqual(
		v.hostnameCache.get(ip),
		'router.example',
		'cache must still update while paused'
	);

	v.updateStreamControlsUi = function () {};
	v.requestPoll = function () {
		return Promise.resolve();
	};
	v.onPauseClick();
	assert.strictEqual(v.tablePaused, false, 'resume must unpause');
	await waitFor(() => renders.length === 1);
	assert.strictEqual(renders.length, 1, 'resume must apply coalesced hostname paint');
	assert.strictEqual(v.resolvePaintPending, false, 'resume paint must clear pending flag');
	console.log('fwlive-view layer2: resolve completion defers paint while paused OK');
}

function testLeaveSummaryModeClearsResolvePaintPending() {
	const h = loadFwliveView();
	const v = h.view;
	v.summaryMode = true;
	v.tablePaused = false;
	v.resolvePaintPending = true;
	let painted = false;
	v.renderRows = function (force) {
		painted = !!force;
	};
	v.updateSummaryUi = function () {};
	v.leaveSummaryMode();
	assert.strictEqual(v.summaryMode, false);
	assert.strictEqual(
		v.resolvePaintPending,
		false,
		'unpaused leaveSummaryMode must clear pending flag'
	);
	assert.strictEqual(painted, true, 'unpaused leaveSummaryMode must repaint rows');
	console.log('fwlive-view layer2: leaveSummaryMode clears resolve paint pending OK');
}

async function testCatchupPollForcesPendingHostnamePaint() {
	const frames = [];
	const h = loadFwliveView({
		requestAnimationFrame: function (fn) {
			frames.push(fn);
			return frames.length;
		},
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.tablePaused = false;
	v.summaryMode = false;
	const paints = [];
	const renderRows = v.renderRows;
	v.renderRows = function (force) {
		paints.push(!!force);
		return renderRows.call(this, force);
	};
	v.scheduleResolvePaint();
	assert.strictEqual(
		v.resolvePaintPending,
		true,
		'scheduleResolvePaint must keep pending until the scheduled paint lands'
	);
	assert.ok(frames.length, 'visible resolve paint must queue a frame');
	frames.shift()();
	assert.deepStrictEqual(paints, [true], 'visible resolve paint must be forced');
	assert.strictEqual(v.resolvePaintPending, false, 'the visible paint must clear the pending flag');

	v.fetchEntries = async function () {};
	v.resolveHostnamesForEntries = async function () {};
	await v.runPollRequest(v.currentPollEpoch());
	while (frames.length) frames.shift()();
	assert.deepStrictEqual(paints, [true, false], 'the next poll must not force a second paint');
	assert.strictEqual(v.resolvePaintPending, false, 'catch-up poll must clear pending flag');
	console.log('fwlive-view layer2: visible resolve paint consumes pending force once OK');
}

async function testHiddenTabKeepsPendingResolvePaint() {
	const frames = [];
	const h = loadFwliveView({
		requestAnimationFrame: function (fn) {
			frames.push(fn);
			return frames.length;
		},
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				return { names: {} };
			}
		}
	});
	const v = h.view;
	v.tablePaused = false;
	v.summaryMode = false;
	v.scheduleResolvePaint();
	assert.strictEqual(v.resolvePaintPending, true, 'pending must survive the scheduled frame');
	assert.ok(frames.length >= 1, 'resolve paint must queue a frame');
	v.fetchEntries = async function () {};
	v.resolveHostnamesForEntries = async function () {};
	await v.runPollRequest(v.currentPollEpoch());
	assert.strictEqual(v.resolvePaintPending, true, 'coalescing a poll must not consume the queued paint');
	v.ensurePollCoordinator().startPolling();
	h.setHidden(true);
	while (frames.length) frames.shift()();
	assert.strictEqual(
		v.resolvePaintPending,
		true,
		'dropped hidden-tab frame must keep the pending paint'
	);
	const scheduled = [];
	v.scheduleRenderRows = function (force) {
		scheduled.push(!!force);
	};
	v.fetchEntries = async function () {};
	v.resolveHostnamesForEntries = async function () {};
	await v.runPollRequest(v.currentPollEpoch());
	assert.deepStrictEqual(scheduled, [true], 'return poll must force the kept hostname paint');
	assert.strictEqual(v.resolvePaintPending, true, 'scheduling alone must not consume the pending flag');
	console.log('fwlive-view layer2: hidden-tab resolve paint pending survives epoch bump OK');
}

async function testHostnameToggleAsyncResolveDefersPaintWhilePaused() {
	let release;
	const gate = new Promise(function (r) {
		release = r;
	});
	const ip = '192.0.2.1';
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.poll': async function () {
				return { log: [], adaptive: 1 };
			},
			'fwlive.resolve': async function () {
				await gate;
				return { names: { [ip]: 'router.example' } };
			}
		}
	});
	const v = h.view;
	v.entries = [{ id: '1', src: ip, dst: '198.51.100.1' }];
	v.hostnameCache = new Map();
	v.hostnameFailed = new Map();
	v.tablePaused = true;

	const renders = [];
	const scheduled = [];
	v.renderRows = function (force) {
		renders.push(force);
	};
	v.scheduleRenderRows = function (force) {
		scheduled.push(force);
	};

	v.onShowHostnamesChange({ target: { checked: true } });
	assert.strictEqual(renders.length, 1, 'toggle-on must paint cached hostnames while paused');
	assert.strictEqual(scheduled.length, 0, 'toggle-on must not schedule paint while paused');

	/* Keep the async resolver pending while checking that no paint occurs. */
	await sleep(10);
	assert.strictEqual(
		renders.length,
		1,
		'toggle async resolve must not paint while paused and in flight'
	);

	release();
	await waitFor(() => v.resolvePaintPending === true);
	assert.strictEqual(
		renders.length,
		1,
		'toggle async resolve completion must not paint while paused'
	);
	assert.strictEqual(
		scheduled.length,
		0,
		'toggle async resolve completion must not schedule paint while paused'
	);
	assert.strictEqual(
		v.resolvePaintPending,
		true,
		'toggle async resolve must coalesce while paused'
	);
	assert.strictEqual(v.hostnameCache.get(ip), 'router.example');
	console.log('fwlive-view layer2: hostname toggle async resolve defers paint while paused OK');
}

async function testPausedDisplayControlsPaint() {
	const h = loadFwliveView();
	const v = h.view;
	const renders = [];
	v.tablePaused = true;
	v.renderRows = (force) => renders.push(force);
	v.updateMessageLayoutUi = () => {};
	v.requestPoll = () => Promise.resolve();

	v.onRowLimitChange({ target: { value: '500' } });
	assert.deepStrictEqual(renders, [true], 'paused Limit changes must repaint immediately');
	v.setMessageLayout('oneline');
	assert.deepStrictEqual(
		renders,
		[true, true],
		'paused message-layout changes must repaint immediately'
	);
	console.log('fwlive-view layer2: paused display controls paint OK');
}

(async function main() {
	try {
		await testRttKindHelpers();
		await testLikelyIpShape();
		await testWeakDeviceDisplayCap();
		await testLoggingStatusFailurePreservesToolbar();
		await testVisibilityStopsPoll();
		await testEpochDiscardsStale();
		await testHideShowWhileInFlightNoOverlap();
		await testRefreshTriggersSerialize();
		await testCadenceHysteresis();
		await testAdaptiveOffDisablesBackoff();
		await testFileByteLimitShownWithoutDiagnostics();
		await testResolveLoadShed();
		await testResolveReplyShapes();
		await testWarmHostnameTogglePaintsCache();
		await testShedSurfacing();
		await testSlowStartupMountsSummary();
		await testSummaryFallbackAndRecovery();
		await testSummaryLabelsUnfilteredSample();
		await testActiveSummaryRefreshAndInvalidation();
		await testSummaryFastRecoveryUsesSuccessfulReplies();
		await testSummaryShowRowsRepaintOnPoll();
		await testSummaryEmptyStaysHiddenOnRepaint();
		await testStreakResetOnAdaptiveOff();
		await testResolveShedCooldown();
		await testResolveRpcErrorNoFailMark();
	await testResolveRpcErrorBacksOff();
	await testResolveShedLabelClears();
		await testResolveTruncatedNoFailMark();
		await testResumeStaleSkipsRender();
		await testResumeMergeSurvivesVisibilityRace();
		await testUnpauseDuringPausedPollRetainsBuffer();
		await testPauseDuringLivePollRetainsBuffer();
		await testResumeClearsPauseBufferLoading();
		await testStaleAnimationFrameIsDropped();
		await testAnimationFrameAdaptersPreserveWindowReceiver();
		await testLimitRefreshPreservesQueuedForce();
		await testLimitPaintDoesNotWaitForHostnames();
		await testResolveCompletionDefersPaintWhilePaused();
		testLeaveSummaryModeClearsResolvePaintPending();
		await testCatchupPollForcesPendingHostnamePaint();
		await testHiddenTabKeepsPendingResolvePaint();
		await testHostnameToggleAsyncResolveDefersPaintWhilePaused();
		await testPausedDisplayControlsPaint();
		await testLoadConditionVocabulary();
		await testShippedHidesUnactionableDiagnostics();
		console.log('fwlive-view layer2 backoff tests passed');
	} catch (e) {
		fail(e && e.stack ? e.stack : String(e));
	}
})();
