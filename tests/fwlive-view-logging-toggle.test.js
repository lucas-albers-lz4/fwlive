#!/usr/bin/env node
'use strict';

/**
 * View logging handlers: preserve their intentionally different UI and
 * side-effect sequencing before any shared-runner extraction.
 */

const assert = require('node:assert/strict');
const { createFwliveView: loadFwliveView, waitFor } = require('./lib/load-fwlive-view');

const STORAGE_KEY = 'fwlive-logging-consent-v1';
const WRONG_TYPE_REPLIES = [null, [], 'bad', 7];

const LOGGING_STATUS_DEFAULT = {
	wan_zone: null,
	wan_zone_candidates: [],
	wan_log: false,
	wan_log_limit: null,
	nf_log_ipv4: false,
	nf_log_ipv6: false,
	ready: false,
	weak_device: false,
	blockers: [],
	warnings: []
};

const WAN_STATUS = { ...LOGGING_STATUS_DEFAULT, wan_zone: 'wan' };

function makeHarness(method, reply, storage, options) {
	options = options || {};
	let calls = 0;
	let statusLoads = 0;
	let mockWanLog = LOGGING_STATUS_DEFAULT.wan_log;
	const h = loadFwliveView({
		storage: storage,
		rawRpcKeys: options.rawReply ? { ['fwlive.' + method]: true } : undefined,
		rpcMocks: {
			['fwlive.' + method]: async function () {
				calls++;
				if (reply instanceof Error) throw reply;
				if (reply && reply.ok) {
					if (method === 'enable_wan_logging') mockWanLog = true;
					if (method === 'disable_wan_logging') mockWanLog = false;
				}
				return reply;
			},
			'fwlive.logging_status': async function () {
				statusLoads++;
				return Object.assign({}, WAN_STATUS, { wan_log: mockWanLog });
			}
		}
	});

	let emptyUpdates = 0;
	let toolbarUpdates = 0;
	h.view.updateBackendUi = function () {};
	h.view.updateEmptyStateUi = function () {
		emptyUpdates++;
	};
	h.view.updateLoggingToolbarUi = function () {
		toolbarUpdates++;
	};

	return {
		h: h,
		view: h.view,
		calls: function () {
			return calls;
		},
		statusLoads: function () {
			return statusLoads;
		},
		emptyUpdates: function () {
			return emptyUpdates;
		},
		toolbarUpdates: function () {
			return toolbarUpdates;
		}
	};
}

function notice(view) {
	return String(view.loggingNotice);
}

function rpcError(code, message) {
	const err = new Error(message || 'RPC failed');
	err.code = code;
	return err;
}

function findRoleStatus(node) {
	if (!node) return null;
	if (node.getAttribute && node.getAttribute('role') === 'status') return node;
	const kids = node.childNodes || [];
	for (let i = 0; i < kids.length; i++) {
		const hit = findRoleStatus(kids[i]);
		if (hit) return hit;
	}
	return null;
}

function findFirstButton(node) {
	if (!node) return null;
	if (node.tagName === 'button') return node;
	const kids = node.childNodes || [];
	for (let i = 0; i < kids.length; i++) {
		const hit = findFirstButton(kids[i]);
		if (hit) return hit;
	}
	return null;
}

function findLoggingAction(node, action) {
	if (!node) return null;
	if (node.getAttribute && node.getAttribute('data-fwlive-logging-action') === action)
		return node;
	const kids = node.childNodes || [];
	for (let i = 0; i < kids.length; i++) {
		const hit = findLoggingAction(kids[i], action);
		if (hit) return hit;
	}
	return null;
}

function nodeInside(node, host) {
	while (node) {
		if (node === host) return true;
		node = node.parentNode;
	}
	return false;
}

async function testEnableReply(reply, expectedNotice, shouldPersist) {
	const storage = {};
	const x = makeHarness('enable_wan_logging', reply, storage);
	await x.view.handleEnableLogging();

	assert.equal(notice(x.view), expectedNotice);
	assert.equal(
		!!x.view.loggingNoticeFail,
		reply instanceof Error || !reply || !reply.ok,
		'enable failure notices must use the fail class'
	);
	assert.equal(x.view.loggingBusy, false, 'enable finally must clear busy');
	assert.equal(x.calls(), 1);
	assert.equal(x.statusLoads(), 1, 'enable must refresh status once');
	assert.equal(
		x.emptyUpdates(),
		3,
		'enable updates empty state in preamble, refresh, and finally'
	);
	assert.equal(x.toolbarUpdates(), 3, 'enable updates toolbar in preamble, refresh, and finally');
	if (shouldPersist) assert.equal(x.h.localStorage.getItem(STORAGE_KEY), '1');
	else assert.equal(x.h.localStorage.getItem(STORAGE_KEY), null);
}

async function testEnableVariants() {
	for (const reply of WRONG_TYPE_REPLIES)
		await testEnableReply(reply, 'Could not enable logging.', false);
	await testEnableReply(
		{ ok: false, error: 'nf_log_missing' },
		'Cannot enable logging until kernel log modules are installed.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'firewall_changes_pending' },
		'Another change is staged for the firewall; apply or revert it first.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'wan_zone_limit_exceeded' },
		'WAN logging unavailable. The fallback scan can check up to eight firewall zones.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'no_wan_zone' },
		'No WAN zone found; cannot toggle logging without one.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'firewall_override_present' },
		'A temporary firewall configuration is active. WAN logging cannot be changed safely.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'wan_zone_identity_changed' },
		'WAN zone verification failed. Review pending firewall changes before retrying.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'lock_failed' },
		'Could not acquire the logging lock.',
		false
	);
	await testEnableReply(
		{ ok: false, changed: null, error: 'wan_logging_outcome_unknown' },
		'WAN logging may have changed. Check the current logging status before trying again.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'rollback_tracking_failed' },
		'WAN logging may have changed. Check the current logging status before trying again.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'legacy_baseline_present' },
		'Review the old WAN logging backup at /etc/fwlive/wan-log-baseline and move it to a safe location before enabling logging.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'baseline_identity_mismatch' },
		'The saved WAN logging backup belongs to a different zone. Review /etc/fwlive/wan-log-baseline-v2 and move it to a safe location before enabling logging.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'baseline_value_mismatch' },
		'The saved WAN logging backup differs from the current disabled setting. Review /etc/fwlive/wan-log-baseline-v2 and move it to a safe location before enabling logging.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'baseline_snapshot_failed' },
		'Could not snapshot the current logging state.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'firewall_reload_failed' },
		'The firewall did not reload; saved and live logging may differ.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'uci_set_failed' },
		'Could not write the WAN zone log option.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'uci_delete_failed' },
		'Could not clear the WAN zone log option.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'uci_commit_failed' },
		'Could not save the firewall configuration.',
		false
	);
	await testEnableReply(
		{ ok: false, error: 'firewall_commit_raced' },
		'Another change overwrote WAN logging after it was saved; check the current state.',
		false
	);
	await testEnableReply({ ok: false, error: 'other' }, 'Could not enable logging.', false);
	await testEnableReply(
		{ ok: true, changed: true },
		'WAN drop/reject logging is on. Blocked inbound traffic should appear here as it happens — not normal LAN browsing.',
		true
	);
	const enabled = makeHarness('enable_wan_logging', { ok: true, changed: true }, {});
	await enabled.view.handleEnableLogging();
	assert.equal(enabled.view.loggingStatus && enabled.view.loggingStatus.wan_log, true);
	await testEnableReply({ ok: true, changed: false }, 'WAN logging is already enabled.', true);
	await testEnableReply(
		new Error('permission denied'),
		'Could not reach the router; check the current logging state.',
		false
	);
	await testEnableReply(
		new Error('XHR request timed out'),
		'Could not reach the router; check the current logging state.',
		false
	);
	await testEnableReply(
		rpcError(6, 'RPC call to fwlive/enable_wan_logging failed with ubus code 6: xx'),
		'Administrator access is required to enable logging.',
		false
	);
	await testEnableReply(
		new Error('RPC call to fwlive/enable_wan_logging failed with error -32002: Access denied'),
		'Administrator access is required to enable logging.',
		false
	);
	await testEnableReply(
		new Error(
			'RPC call to fwlive/enable_wan_logging failed with ubus code 6: Permission denied'
		),
		'Administrator access is required to enable logging.',
		false
	);
	console.log('fwlive-view logging: enable variants and persistence OK');
}

async function testRawFalsyReply() {
	const x = makeHarness('enable_wan_logging', null, {}, { rawReply: true });
	await x.view.handleEnableLogging();
	assert.equal(notice(x.view), 'Could not enable logging.');
	assert.equal(x.view.loggingBusy, false, 'raw falsy reply must clear busy');
	assert.equal(x.h.localStorage.getItem(STORAGE_KEY), null);
	console.log('fwlive-view logging: raw falsy reply defensive path OK');
}

async function testDisableReply(reply, expectedNotice) {
	const storage = {};
	const x = makeHarness('disable_wan_logging', reply, storage);
	x.view.loggingNotice = 'stale notice';
	await x.view.handleDisableLogging();

	assert.equal(notice(x.view), expectedNotice);
	assert.equal(
		!!x.view.loggingNoticeFail,
		reply instanceof Error || !reply || !reply.ok,
		'disable failure notices must use the fail class'
	);
	assert.equal(x.view.loggingBusy, false, 'disable finally must clear busy');
	assert.equal(x.calls(), 1);
	assert.equal(x.statusLoads(), 1, 'disable must refresh status once');
	assert.equal(x.emptyUpdates(), 2, 'disable updates empty state in refresh and finally');
	assert.equal(
		x.toolbarUpdates(),
		3,
		'disable updates toolbar in preamble, refresh, and finally'
	);
	assert.equal(x.h.localStorage.getItem(STORAGE_KEY), null, 'disable never persists consent');
}

async function testDisableVariants() {
	for (const reply of WRONG_TYPE_REPLIES)
		await testDisableReply(reply, 'Could not disable logging.');
	await testDisableReply(
		{ ok: false, error: 'firewall_changes_pending' },
		'Another change is staged for the firewall; apply or revert it first.'
	);
	await testDisableReply(
		{ ok: false, error: 'wan_zone_limit_exceeded' },
		'WAN logging unavailable. The fallback scan can check up to eight firewall zones.'
	);
	await testDisableReply(
		{ ok: false, error: 'no_wan_zone' },
		'No WAN zone found; cannot toggle logging without one.'
	);
	await testDisableReply(
		{ ok: false, error: 'firewall_override_present' },
		'A temporary firewall configuration is active. WAN logging cannot be changed safely.'
	);
	await testDisableReply(
		{ ok: false, error: 'wan_zone_identity_changed' },
		'WAN zone verification failed. Review pending firewall changes before retrying.'
	);
	await testDisableReply(
		{ ok: false, error: 'lock_failed' },
		'Could not acquire the logging lock.'
	);
	await testDisableReply(
		{ ok: false, changed: null, error: 'wan_logging_outcome_unknown' },
		'WAN logging may have changed. Check the current logging status before trying again.'
	);
	await testDisableReply(
		{ ok: false, error: 'rollback_tracking_failed' },
		'WAN logging may have changed. Check the current logging status before trying again.'
	);
	await testDisableReply(
		{ ok: false, error: 'firewall_reload_failed' },
		'The firewall did not reload; saved and live logging may differ.'
	);
	await testDisableReply(
		{ ok: false, error: 'uci_set_failed' },
		'Could not write the WAN zone log option.'
	);
	await testDisableReply(
		{ ok: false, error: 'uci_delete_failed' },
		'Could not clear the WAN zone log option.'
	);
	await testDisableReply(
		{ ok: false, error: 'uci_commit_failed' },
		'Could not save the firewall configuration.'
	);
	await testDisableReply(
		{ ok: false, error: 'firewall_commit_raced' },
		'Another change overwrote WAN logging after it was saved; check the current state.'
	);
	await testDisableReply(
		{ ok: false, changed: true, error: 'baseline_cleanup_failed' },
		'WAN logging is off. The saved backup at /etc/fwlive/wan-log-baseline-v2 could not be removed.'
	);
	await testDisableReply({ ok: false, error: 'other' }, 'Could not disable logging.');
	await testDisableReply({ ok: true, changed: true }, 'WAN drop/reject logging is off.');
	await testDisableReply({ ok: true, changed: false }, '');
	const disabled = makeHarness('disable_wan_logging', { ok: true, changed: true }, {});
	await disabled.view.handleDisableLogging();
	assert.equal(disabled.view.loggingStatus && disabled.view.loggingStatus.wan_log, false);
	await testDisableReply(
		new Error('permission denied'),
		'Could not reach the router; check the current logging state.'
	);
	await testDisableReply(
		new Error('XHR request timed out'),
		'Could not reach the router; check the current logging state.'
	);
	await testDisableReply(
		rpcError(6, 'RPC call to fwlive/disable_wan_logging failed with ubus code 6: xx'),
		'Administrator access is required to disable logging.'
	);
	await testDisableReply(
		new Error('RPC call to fwlive/disable_wan_logging failed with error -32002: Access denied'),
		'Administrator access is required to disable logging.'
	);
	await testDisableReply(
		new Error(
			'RPC call to fwlive/disable_wan_logging failed with ubus code 6: Permission denied'
		),
		'Administrator access is required to disable logging.'
	);
	console.log('fwlive-view logging: disable variants and no-change behavior OK');
}

async function testLoggingStatusDefaultReply() {
	for (const reply of WRONG_TYPE_REPLIES) {
		const h = loadFwliveView({
			defaultRpc: async function (key) {
				if (key === 'fwlive.logging_status') return reply;
				return {};
			}
		});
		h.view.updateBackendUi = function () {};
		h.view.updateLoggingToolbarUi = function () {};
		h.view.updateEmptyStateUi = function () {};

		await h.view.loadLoggingStatus();
		assert.deepEqual(
			h.view.loggingStatus,
			LOGGING_STATUS_DEFAULT,
			'logging_status wrong-type reply must use the declared full default: ' +
				JSON.stringify(reply)
		);
		assert.equal(h.view.weakDevice, false);
	}
	console.log('fwlive-view logging: logging_status default shape OK');
}

function testMktempFailedBackendLabel() {
	const h = loadFwliveView();
	h.document.querySelector = function () {
		return null;
	};
	h.view.updateEmptyStateUi = function () {};
	const label = h.document.getElementById('fwlive-backend');
	assert.ok(label, 'backend label must render');
	label.classList = {
		toggle: function () {}
	};
	h.view.firewallBackend = 'nft';
	h.view.lastRulesError = 'mktemp_failed';
	h.view.updateBackendUi();
	assert.equal(
		String(label.textContent),
		'using fw4 \u00b7 Some rule names may be missing',
		'mktemp_failed must use the concise rule-name notice'
	);
	h.view.lastRulesError = 'no_backend';
	h.view.updateBackendUi();
	assert.equal(
		String(label.textContent),
		'using fw4 \u00b7 Some rule names may be missing',
		'other rules errors must keep the same concise rule-name notice'
	);
	console.log('fwlive-view logging: mktemp_failed backend label OK');
}

function testBackendDisplayLabels() {
	const h = loadFwliveView();
	h.document.querySelector = function () {
		return null;
	};
	h.view.updateEmptyStateUi = function () {};
	const label = h.document.getElementById('fwlive-backend');
	assert.ok(label, 'backend label must render');
	label.classList = {
		toggle: function () {}
	};
	h.view.lastRulesError = null;

	h.view.firewallBackend = 'nft';
	h.view.updateBackendUi();
	assert.equal(String(label.textContent), 'using fw4', 'nft backend label');

	h.view.firewallBackend = 'iptables';
	h.view.updateBackendUi();
	assert.equal(String(label.textContent), '', 'removed iptables backend has no using-* label');

	h.view.firewallBackend = 'unknown';
	h.view.updateBackendUi();
	assert.equal(String(label.textContent), '', 'unknown backend has no using-* label');

	h.view.lastRulesError = 'no_backend';
	h.view.updateBackendUi();
	assert.equal(
		String(label.textContent),
		'Some rule names may be missing',
		'unknown + no_backend must still render the error as text'
	);
	console.log('fwlive-view logging: nft/unknown backend labels OK');
}

function testLegacyIptablesWarning() {
	const h = loadFwliveView();
	h.document.querySelector = function () {
		return null;
	};
	h.view.updateEmptyStateUi = function () {};
	const label = h.document.getElementById('fwlive-backend');
	assert.ok(label, 'backend label must render');
	label.classList = {
		toggle: function (name, on) {
			this[name] = !!on;
		}
	};
	h.view.firewallBackend = 'nft';
	h.view.lastRulesError = null;
	h.view.loggingStatus = { warnings: [] };
	h.view.updateBackendUi();
	assert.equal(String(label.textContent), 'using fw4', 'absent warning leaves nft label');
	assert.equal(label.classList['fwlive-backend-warn'], false, 'absent warning is not warn-tint');

	h.view.loggingStatus = { warnings: ['legacy_iptables_detected'] };
	h.view.updateBackendUi();
	assert.equal(
		String(label.textContent),
		'using fw4 \u00b7 Live view may be incomplete — a legacy iptables table is registered',
		'legacy_iptables_detected must render as text beside the nft label'
	);
	assert.equal(label.classList['fwlive-backend-warn'], true, 'legacy warning uses warn-tint');
	assert.deepEqual(label._innerHTMLWrites || [], [], 'backend span must not write innerHTML');
	console.log('fwlive-view logging: legacy_iptables_detected warning OK');
}

async function testDisableNoChangeClearsLastKnownNotice() {
	let rejectStatus = false;
	const goodStatus = Object.assign({}, WAN_STATUS, { ready: true });
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.logging_status': async function () {
				if (rejectStatus) throw new Error('logging status unavailable');
				return goodStatus;
			},
			'fwlive.disable_wan_logging': async function () {
				return { ok: true, changed: false };
			}
		}
	});
	h.view.updateBackendUi = function () {};
	h.view.updateEmptyStateUi = function () {};
	h.view.updateLoggingToolbarUi = function () {};

	await h.view.loadLoggingStatus();
	assert.equal(h.view.loggingStatus && h.view.loggingStatus.ready, true);

	rejectStatus = true;
	await h.view.loadLoggingStatus();
	assert.match(String(h.view.loggingNotice), /last known state/);
	assert.equal(h.view.loggingNoticeFail, true);

	rejectStatus = false;
	await h.view.handleDisableLogging();
	assert.equal(String(h.view.loggingNotice), '');
	assert.equal(h.view.loggingNoticeFail, false);

	await h.view.loadLoggingStatus();
	assert.equal(String(h.view.loggingNotice), '');
	console.log('fwlive-view logging: disable no-change clears last-known notice OK');
}

async function testStatusReadOrder(duringWrite) {
	let release, finishWrite;
	let reads = 0;
	const h = loadFwliveView({ rpcMocks: {
		'fwlive.logging_status': () => {
			if (++reads === 1) return new Promise(resolve => { release = resolve; });
			return { ...WAN_STATUS, wan_log: true };
		},
		'fwlive.enable_wan_logging': () => new Promise(resolve => { finishWrite = resolve; })
	} });
	const stale = h.view.loadLoggingStatus();
	await waitFor(() => !!release);
	const toggle = h.view.handleEnableLogging();
	await waitFor(() => !!finishWrite);
	if (!duringWrite) {
		finishWrite({ ok: true, changed: true });
		await toggle;
	}
	// A write invalidates older reads immediately, even before the
	// confirmation read starts and advances the generation again.
	const current = h.view.loggingStatus;
	const notice = h.view.loggingNotice;
	release({ wan_log: false, weak_device: true });
	await stale;
	assert.equal(h.view.loggingStatus, current);
	assert.equal(h.view.weakDevice, false);
	assert.equal(h.view.loggingNotice, notice);
	assert.equal(h.view.loggingStatusStale, false);
	if (duringWrite) {
		finishWrite({ ok: true, changed: true });
		await toggle;
	}
	assert.equal(h.view.loggingStatus.wan_log, true);
}

async function testUnavailableToggleStatus() {
	for (const enabled of [true, false]) {
		let writes = 0;
		let status = { ...LOGGING_STATUS_DEFAULT, blockers: ['wan_status_unavailable'] };
		const h = loadFwliveView({
			rpcMocks: {
				[enabled ? 'fwlive.enable_wan_logging' : 'fwlive.disable_wan_logging']: async () => {
					writes++;
					return { ok: true, changed: true };
				},
				'fwlive.logging_status': async () => status
			}
		});
		const v = h.view;
		v.updateBackendUi = v.updateEmptyStateUi = function () {};
		const bar = h.document.getElementById('fwlive-logging-bar');
		bar.style = {};
		await v.loadLoggingStatus();
		assert.match(collectText(bar), /WAN logging status unavailable/);
		if (enabled) await v.handleEnableLogging();
		else await v.handleDisableLogging();
		for (const reply of [
			status,
			{ ...LOGGING_STATUS_DEFAULT, blockers: ['wan_zone_limit_exceeded'] },
			{ ...LOGGING_STATUS_DEFAULT, blockers: ['no_wan_zone'] },
			...WRONG_TYPE_REPLIES, {}, LOGGING_STATUS_DEFAULT,
			{ ...WAN_STATUS, wan_log: 0 }, { ...WAN_STATUS, blockers: 'invalid' }
		]) {
			status = reply;
			await v.refreshLoggingStatus();
			assert.deepEqual(findButtons(bar), ['Refresh logging status'], JSON.stringify(reply));
			assert.match(collectText(bar), /Could not confirm WAN logging status/);
			assert.doesNotMatch(collectText(bar), /logging is (on|off)|differs from/);
		}
		status = { ...WAN_STATUS, wan_log: enabled };
		await v.refreshLoggingStatus();
		assert.equal(writes, 1);
		assert.equal(v.loggingStatusStale, false);
		assert.equal(v.loggingStatus.wan_log, enabled);
		for (const [code, message] of [
			['wan_legacy_recovery', /legacy WAN backup/],
			['wan_backup_review', /backup no longer matches/]
		]) {
			status = { ...WAN_STATUS, wan_log: enabled, blockers: [code] };
			await v.loadLoggingStatus();
			assert.match(collectText(bar), message);
			assert.deepEqual(findButtons(bar), []);
			assert.equal(v.shouldShowLoggingConsent(), false);
			assert.equal(writes, 1);
		}
		if (!enabled) {
			status = { ...WAN_STATUS, blockers: ['wan_disable_unconfirmed'] };
			await v.handleDisableLogging();
			assert.match(collectText(bar), /Retry Disable/);
			assert.doesNotMatch(collectText(bar), /logging is off/);
		}
	}
}

async function testRecoveryNoticePriority() {
	let status;
	const h = loadFwliveView({ rpcMocks: { 'fwlive.logging_status': async () => status } });
	const v = h.view;
	const bar = h.document.getElementById('fwlive-logging-bar');
	const empty = h.document.getElementById('fwlive-empty');
	empty.style.display = 'block';
	v.updateBackendUi = function () {};
	const success = { text: 'Enabled', failed: false, enabled: true };
	const failure = { text: 'Write failed', failed: true };
	const retry = 'wan_disable_unconfirmed';
	const review = 'wan_backup_review';
	const legacy = 'wan_legacy_recovery';

	// Recovery guidance takes precedence even over a mismatch with the requested state.
	for (const [codes, message, buttons] of [
		[[retry, 'wan_enable_size_limit', 'nf_log_ipv4_missing'], /reload is unconfirmed/, ['Retry Disable']],
		[[review], /backup no longer matches/, []],
		[[legacy], /legacy WAN backup/, []],
		[[review, retry], /backup no longer matches/, []],
		[[legacy, review, retry], /legacy WAN backup/, []]
	]) {
		for (const blockers of codes.length > 1 ? [codes, codes.slice().reverse()] : [codes]) {
			status = { ...WAN_STATUS, blockers };
			await v.loadLoggingStatus(undefined, success);
			assert.equal(notice(v), '');
			assert.match(collectText(bar), message);
			assert.match(collectText(empty), message);
			assert.deepEqual(findButtons(bar), buttons);
			await v.loadLoggingStatus(undefined, failure);
			assert.equal(notice(v), failure.text);
			assert.equal(v.loggingNoticeFail, true);
		}
	}

	for (const [code, message] of [
		['wan_status_unavailable', /WAN logging status unavailable/],
		['wan_zone_limit_exceeded', /fallback scan/]
	]) {
		status = { ...WAN_STATUS, blockers: [retry, code] };
		await v.loadLoggingStatus();
		assert.match(collectText(bar), message);
		assert.deepEqual(findButtons(bar), []);
		await v.loadLoggingStatus(undefined, success);
		assert.deepEqual(findButtons(bar), ['Refresh logging status']);
		assert.match(notice(v), /Could not confirm/);
		await v.loadLoggingStatus(undefined, failure);
		assert.equal(notice(v), failure.text);
		status = WAN_STATUS;
		await v.refreshLoggingStatus();
		assert.equal(v.loggingStatusStale, false);
	}

	await v.loadLoggingStatus(undefined, success);
	assert.match(notice(v), /differs from the requested change/);
}

async function testToggleSuccessNoticeSurvivesRefresh() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.enable_wan_logging': async function () {
				return { ok: true, changed: true };
			},
			'fwlive.logging_status': async function () {
				return Object.assign({}, WAN_STATUS, { wan_log: true, ready: true });
			}
		}
	});
	h.view.updateBackendUi = function () {};
	h.view.updateEmptyStateUi = function () {};
	h.view.updateLoggingToolbarUi = function () {};

	await h.view.handleEnableLogging();
	assert.match(String(h.view.loggingNotice), /WAN drop\/reject logging is on/);
	await h.view.loadLoggingStatus();
	assert.equal(
		String(h.view.loggingNotice),
		'',
		'a later status refresh must be able to clear the toggle notice'
	);
	console.log('fwlive-view logging: toggle success notice survives owned refresh OK');
}

function collectText(node) {
	if (!node) return '';
	if (node.nodeType === 3) return String(node.textContent || '');
	const kids = node.childNodes || [];
	let out = '';
	for (let i = 0; i < kids.length; i++) out += collectText(kids[i]);
	return out;
}

function findButtons(node, acc) {
	acc = acc || [];
	if (!node) return acc;
	if (node.tagName === 'button') acc.push(collectText(node));
	const kids = node.childNodes || [];
	for (let i = 0; i < kids.length; i++) findButtons(kids[i], acc);
	return acc;
}

function hasConsent(node) {
	if (!node) return false;
	if (node._attrs && node._attrs.id === 'fwlive-consent') return true;
	const kids = node.childNodes || [];
	for (let i = 0; i < kids.length; i++) if (hasConsent(kids[i])) return true;
	return false;
}

async function testSavedOffAfterFailedEnable() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.enable_wan_logging': async () => ({ ok: false, error: 'firewall_reload_failed' }),
			'fwlive.logging_status': async () => ({ ...WAN_STATUS })
		}
	});
	h.document.querySelector = () => null;
	h.view.updateBackendUi = function () {};
	const empty = h.document.getElementById('fwlive-empty');
	empty.style = { display: 'block' };
	const bar = h.document.getElementById('fwlive-logging-bar');
	bar.style = {};
	await h.view.handleEnableLogging();
	assert.match(collectText(bar), /saved and live logging may differ/);
	// A later read clears the transient error but cannot establish live state.
	await h.view.loadLoggingStatus();
	assert.match(collectText(empty), /WAN logging is set to off/);
	assert.match(collectText(empty), /may still be logging/);
	assert.doesNotMatch(collectText(empty), /Logging is off on this router/);
}

async function testInitialLoggingStatusRejectIsUnknown() {
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.logging_status': async function () {
				throw new Error('logging status unavailable');
			}
		}
	});
	h.document.querySelector = function () {
		return null;
	};
	h.view.updateBackendUi = function () {};
	const empty = h.document.getElementById('fwlive-empty');
	empty.style = { display: 'block' };
	const bar = h.document.getElementById('fwlive-logging-bar');
	if (bar && !bar.style) bar.style = { display: '' };

	await h.view.loadLoggingStatus();
	const state = h.view.loggingState();
	assert.equal(state.loggingStatus, null, 'initial reject must leave status unknown');
	assert.equal(state.showConsent, false, 'unknown status must not open the consent path');
	assert.match(String(state.loggingNotice), /Could not load logging status/);
	assert.doesNotMatch(String(state.loggingNotice), /last known state/);

	const emptyText = collectText(empty);
	assert.match(emptyText, /Could not load logging status/);
	assert.doesNotMatch(emptyText, /WAN logging is set to off/);
	assert.deepEqual(findButtons(empty), [], 'unknown status must not offer Enable');
	assert.equal(hasConsent(empty), false, 'unknown status must not render the consent panel');

	assert.notEqual(
		bar.style.display,
		'none',
		'failed first fetch must keep the toolbar visible for the notice'
	);
	assert.equal(bar.style.display, 'contents');
	assert.match(collectText(bar), /Could not load logging status/);
	assert.deepEqual(findButtons(bar), [], 'unknown status must not offer Enable on the toolbar');
	assert.equal(findLoggingAction(bar, 'enable'), null);
	assert.equal(findLoggingAction(bar, 'disable'), null);
	const live = findRoleStatus(bar);
	assert.ok(live, 'toolbar must expose the status notice');
	assert.match(collectText(live), /Could not load logging status/);
	assert.deepEqual(live._innerHTMLWrites || [], [], 'toolbar notice must stay on a text node');

	empty.style.display = 'none';
	assert.match(
		collectText(bar),
		/Could not load logging status/,
		'toolbar notice remains when empty-state copy is hidden'
	);
	console.log('fwlive-view logging: initial status reject stays unknown OK');
}

async function testBusyReentry() {
	let rpcCalled = false;
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.enable_wan_logging': async function () {
				rpcCalled = true;
				return { ok: true, changed: true };
			}
		}
	});
	let emptyUpdates = 0;
	let toolbarUpdates = 0;
	h.view.updateEmptyStateUi = function () {
		emptyUpdates++;
	};
	h.view.updateLoggingToolbarUi = function () {
		toolbarUpdates++;
	};
	h.view.loggingBusy = true;
	await h.view.handleEnableLogging();
	assert.equal(rpcCalled, false, 'busy re-entry must not call RPC');
	assert.equal(emptyUpdates, 0);
	assert.equal(toolbarUpdates, 0);
	assert.equal(h.view.loggingBusy, true, 'busy re-entry must leave owner busy state alone');
	console.log('fwlive-view logging: busy re-entry OK');
}

async function testToolbarKeepsPreToggleBusyLabel() {
	let mockWanLog = false;
	let enableReturned = false;
	let releaseStatus;
	const statusGate = new Promise(function (resolve) {
		releaseStatus = resolve;
	});
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.enable_wan_logging': async function () {
				mockWanLog = true;
				enableReturned = true;
				return { ok: true, changed: true };
			},
			'fwlive.logging_status': async function () {
				if (enableReturned) await statusGate;
				return Object.assign({}, WAN_STATUS, {
					wan_log: mockWanLog,
					ready: true
				});
			}
		}
	});
	h.view.loggingStatus = Object.assign({}, WAN_STATUS, {
		wan_log: false,
		ready: true
	});
	h.view.updateLoggingToolbarUi();
	const bar = h.document.getElementById('fwlive-logging-bar');
	assert.match(collectText(bar), /Enable logging/);

	const done = h.view.handleEnableLogging();
	await waitFor(function () {
		return enableReturned && h.view.loggingBusy;
	});
	const busyText = collectText(bar);
	assert.match(busyText, /Enabling/);
	assert.doesNotMatch(busyText, /Disabling/);
	releaseStatus();
	await done;
	assert.match(collectText(bar), /WAN logging on/);
	console.log('fwlive-view logging: toolbar keeps pre-toggle busy label OK');
}

async function testLoggingToggleRestoresFocusAndLiveStatus() {
	let mockWanLog = false;
	const h = loadFwliveView({
		rpcMocks: {
			'fwlive.enable_wan_logging': async function () {
				mockWanLog = true;
				return { ok: true, changed: true };
			},
			'fwlive.logging_status': async function () {
				return Object.assign({}, WAN_STATUS, {
					wan_log: mockWanLog,
					ready: true
				});
			}
		}
	});
	h.view.loggingStatus = Object.assign({}, WAN_STATUS, {
		wan_log: false,
		ready: true
	});
	h.view.updateLoggingToolbarUi();
	const bar = h.document.getElementById('fwlive-logging-bar');
	const live = findRoleStatus(bar);
	assert.ok(live, 'logging bar must expose a persistent status region');
	assert.equal(live.getAttribute('role'), 'status');
	assert.deepEqual(live._innerHTMLWrites || [], [], 'status region must not use an HTML sink');

	const enableBtn = findFirstButton(bar);
	assert.ok(enableBtn, 'off toolbar must render Enable');
	h.document.activeElement = enableBtn;
	enableBtn.focus();
	assert.equal(h.document.activeElement, enableBtn);

	await h.view.handleEnableLogging();
	assert.equal(findRoleStatus(bar), live, 'status region must survive toolbar rebuilds');
	assert.match(collectText(live), /WAN drop\/reject logging is on/);
	assert.deepEqual(live._innerHTMLWrites || [], [], 'status text must stay on a text node');

	const focused = h.document.activeElement;
	assert.ok(focused && focused.parentNode, 'focus must land on a connected replacement');
	assert.equal(focused.getAttribute('data-fwlive-logging-action'), 'disable');
	console.log('fwlive-view logging: focus restore and persistent status OK');
}

async function testConsentEnableMovesFocusToToolbar() {
	let mockWanLog = false;
	const h = loadFwliveView({
		storage: {},
		rpcMocks: {
			'fwlive.enable_wan_logging': async function () {
				mockWanLog = true;
				return { ok: true, changed: true };
			},
			'fwlive.logging_status': async function () {
				return Object.assign({}, WAN_STATUS, {
					wan_log: mockWanLog,
					ready: true
				});
			}
		}
	});
	h.view.loggingStatus = Object.assign({}, WAN_STATUS, {
		wan_log: false,
		ready: true
	});
	h.view.updateLoggingToolbarUi();
	h.view.updateEmptyStateUi();
	const empty = h.document.getElementById('fwlive-empty');
	const bar = h.document.getElementById('fwlive-logging-bar');
	const consentEnable = findLoggingAction(empty, 'enable');
	assert.ok(consentEnable, 'consent panel must render Enable');
	h.document.activeElement = consentEnable;
	consentEnable.focus();

	await h.view.handleEnableLogging();

	const focused = h.document.activeElement;
	assert.ok(focused && focused.parentNode, 'focus must land on a connected replacement');
	assert.equal(focused.getAttribute('data-fwlive-logging-action'), 'disable');
	assert.equal(nodeInside(focused, bar), true, 'replacement Disable lives in the logging bar');
	console.log('fwlive-view logging: consent Enable moves focus to toolbar Disable OK');
}

(async function main() {
	try {
		await testEnableVariants();
		await testRawFalsyReply();
		await testDisableVariants();
		await testDisableNoChangeClearsLastKnownNotice();
		await testToggleSuccessNoticeSurvivesRefresh();
		await testUnavailableToggleStatus();
		await testRecoveryNoticePriority();
		await testStatusReadOrder(true);
		await testStatusReadOrder(false);
		await testSavedOffAfterFailedEnable();
		await testInitialLoggingStatusRejectIsUnknown();
		await testLoggingStatusDefaultReply();
		testMktempFailedBackendLabel();
		testBackendDisplayLabels();
		testLegacyIptablesWarning();
		await testBusyReentry();
		await testToolbarKeepsPreToggleBusyLabel();
		await testLoggingToggleRestoresFocusAndLiveStatus();
		await testConsentEnableMovesFocusToToolbar();
		console.log('fwlive-view logging-toggle tests passed');
	} catch (e) {
		console.error(e && e.stack ? e.stack : String(e));
		process.exit(1);
	}
})();
