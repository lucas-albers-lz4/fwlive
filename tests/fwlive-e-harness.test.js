#!/usr/bin/env node
'use strict';

/**
 * LuCI-accurate E() harness (#149) + the discriminating renderer test.
 *
 * The module-loader stub `fakeE` returns { tag, attrs, children } object
 * literals and never renders, so DOM-injection regressions (a value reaching
 * an innerHTML sink instead of a text node) are structurally invisible to CI.
 *
 * This test renders through the real LuCI dom.append/dom.create semantics
 * (tests/lib/luci-e-harness.js) and discriminates:
 *   - array child     → document.createTextNode() → appendChild, NO innerHTML write
 *   - bare string     → node.innerHTML = value    (the HTML sink — writes are recorded)
 *
 * Red/green: every assertion here fails against a fakeE-like stub (object
 * literals have no innerHTML setter, no _innerHTMLWrites, no childNodes).
 */

const assert = require('node:assert/strict');
const { loadFwliveModule, fakeE, luciE } = require('./lib/load-fwlive-module');

const { E, Element, TextNode, document, collectSubtreeInnerHTMLWrites } = luciE;

/* --- discrimination: array child renders a text node, no innerHTML write --- */
function testArrayChildCreatesTextNode() {
	const el = E('div', {}, ['alpha', 'beta']);
	assert.ok(Array.isArray(el._innerHTMLWrites), 'real harness must record innerHTML writes');
	assert.strictEqual(el._innerHTMLWrites.length, 0, 'array children must NOT touch innerHTML');
	assert.strictEqual(el.childNodes.length, 2);
	assert.strictEqual(el.childNodes[0].nodeType, 3, 'non-node array item must become a text node');
	assert.ok(el.childNodes[0] instanceof TextNode);
	assert.strictEqual(el.childNodes[0].textContent, 'alpha');
	assert.strictEqual(el.childNodes[1].textContent, 'beta');
}

/* --- discrimination: bare string child is the innerHTML sink --- */
function testBareStringChildWritesInnerHTML() {
	const el = E('div', {}, 'plain text');
	assert.strictEqual(el._innerHTMLWrites.length, 1, 'bare string child must write innerHTML');
	assert.strictEqual(el._innerHTML, 'plain text');
}

/* --- vulnerability shape: same value, array child is inert / bare string hits the sink --- */
function testHtmlShapedValueDiscrimination() {
	const value = '<b>x</b>';

	const sink = E('div', {}, value);
	assert.strictEqual(sink._innerHTMLWrites.length, 1, 'bare string <b>x</b> must reach the sink');
	assert.strictEqual(sink._innerHTML, value);

	const safe = E('div', {}, [value]);
	assert.strictEqual(safe._innerHTMLWrites.length, 0, 'array <b>x</b> must NOT reach the sink');
	assert.strictEqual(safe.childNodes.length, 1);
	assert.strictEqual(safe.childNodes[0].nodeType, 3, 'array <b>x</b> must become a text node');
	assert.strictEqual(safe.childNodes[0].textContent, value);
}

/* --- fidelity: attrs (string + event) and node children --- */
function testAttrsAndNodeChildren() {
	const clicked = [];
	const el = E(
		'a',
		{
			'class': 'fwlive-filter-link',
			'href': '#',
			'click': function () {
				clicked.push(1);
			}
		},
		[E('span', {}, 'label'), E('b', {}, 'x')]
	);
	assert.strictEqual(el.tagName, 'a');
	assert.strictEqual(el._attrs['class'], 'fwlive-filter-link');
	assert.strictEqual(el._attrs['href'], '#');
	assert.ok(Array.isArray(el._listeners.click) && el._listeners.click.length === 1);
	el._listeners.click[0]();
	assert.deepStrictEqual(clicked, [1]);
	assert.strictEqual(
		el._innerHTMLWrites.length,
		0,
		'node children must appendChild, not innerHTML'
	);
	assert.strictEqual(el.childNodes.length, 2);
	assert.strictEqual(el.childNodes[0].tagName, 'span');
	assert.strictEqual(el.childNodes[1].tagName, 'b');
}

/* --- nested array children render real elements --- */
function testNestedArrayChildren() {
	const ul = E('ul', {}, [E('li', {}, 'one'), E('li', {}, ['two', ' ', E('em', {}, 'em')])]);
	assert.strictEqual(ul._innerHTMLWrites.length, 0);
	assert.strictEqual(ul.childNodes.length, 2);
	assert.strictEqual(ul.childNodes[0].tagName, 'li');
	const li2 = ul.childNodes[1];
	assert.strictEqual(li2.childNodes.length, 3);
	assert.strictEqual(li2.childNodes[2].tagName, 'em');
}

/* --- red/green: harness must NOT degenerate to fakeE-like object returns --- */
function testHarnessIsNotFakeE() {
	const el = E('div', {}, ['x']);
	assert.ok(el instanceof Element, 'E() must return a rendered Node');
	assert.strictEqual(typeof el.innerHTML, 'string');
	assert.ok(Array.isArray(el._innerHTMLWrites));
	assert.ok(Array.isArray(el.childNodes));

	const fake = fakeE('div', {}, ['x']);
	assert.strictEqual(typeof fake.innerHTML, 'undefined', 'fakeE marker: no innerHTML getter');
	assert.strictEqual(fake._innerHTMLWrites, undefined, 'fakeE marker: no write log');
	assert.strictEqual(fake.childNodes, undefined, 'fakeE marker: no childNodes');

	assert.throws(
		function () {
			assert.strictEqual(fake._innerHTMLWrites.length, 0);
		},
		/undefined/,
		'fakeE-like stub must fail the discriminating assertion'
	);
}

/* --- integration: a real fwlive renderer under the real E() --- */
function testRealRendererIntegration() {
	const log = loadFwliveModule('log');
	const links = loadFwliveModule('links', { log: log, E: luciE.E });
	const logging = loadFwliveModule('logging', {
		links: links,
		E: luciE.E,
		document: luciE.document
	});

	const nodes = logging.buildEmptyStateNodes(
		{ loggingStatus: { wan_log: false, blockers: [] }, loggingBusy: false, showConsent: true },
		{ onEnable: function () {}, onDismissConsent: function () {} }
	);
	assert.ok(Array.isArray(nodes));
	const panel = nodes
		.filter(function (n) {
			return n instanceof Element;
		})
		.find(function (n) {
			return n.tagName === 'div' && n._attrs['class'] === 'fwlive-consent';
		});
	assert.ok(panel, 'consent panel must render under the real E()');
	assert.strictEqual(panel.tagName, 'div');
	assert.strictEqual(
		panel._innerHTMLWrites.length,
		0,
		'array-rooted panel must not write innerHTML'
	);
	// Luna fold (2026-08-10): recursively collect innerHTML writes across
	// the ENTIRE subtree, not just the root node — a bare-string regression
	// in a nested child would otherwise go unnoticed (root writes stay 0).
	const panelWrites = collectSubtreeInnerHTMLWrites(panel);
	// End state (#148): every string child is routed through a text node
	// (array form), so the consent subtree must have ZERO innerHTML writes.
	assert.strictEqual(
		panelWrites.length,
		0,
		'consent panel must be zero-sink after the text-node sweep'
	);
	assert.ok(panel.childNodes.length >= 4, 'panel children must be appended, not stringified');

	const host = new Element('div');
	logging.renderEmptyState(
		host,
		{
			loggingStatus: { wan_log: false, blockers: [] },
			loggingBusy: false,
			loggingNotice: '',
			showConsent: false
		},
		{ onEnable: function () {} }
	);
	const hostWrites = collectSubtreeInnerHTMLWrites(host);
	// End state (#148): the only innerHTML write in the whole subtree is
	// the renderer clearing the host (''); every string child is a text node.
	assert.strictEqual(
		hostWrites.length,
		1,
		'host subtree must have exactly one innerHTML write (the root clear)'
	);
	assert.strictEqual(hostWrites[0].html, '', 'the only write is the renderer clearing the host');
	assert.ok(host.childNodes.length >= 1);
	// End state (#148): every host child is an element node — the bare-string
	// children that used to synthesize text nodes are now text nodes inside
	// the elements, so no top-level child is a text node.
	for (let i = 0; i < host.childNodes.length; i++)
		assert.strictEqual(
			host.childNodes[i].nodeType,
			1,
			'host children must all be element nodes after the text-node sweep'
		);

	const hostileCandidate = '<img src=x onerror=alert(1)>';
	const noZoneNodes = logging.buildEmptyStateNodes(
		{
			loggingStatus: {
				wan_log: false,
				blockers: ['no_wan_zone'],
				wan_zone_candidates: [hostileCandidate, 'internet']
			},
			loggingBusy: false,
			showConsent: false
		},
		{ onEnable: function () {} }
	);
	const noZoneTitle = noZoneNodes.find(function (node) {
		return node._attrs && node._attrs['class'] === 'fwlive-empty-title';
	});
	assert.ok(noZoneTitle, 'no-zone empty state must render a title');
	const candidateCode = noZoneTitle.childNodes.find(function (node) {
		return node.tagName === 'code';
	});
	assert.ok(candidateCode, 'no-zone empty state must render candidate names');
	assert.strictEqual(candidateCode.childNodes[0].textContent, `${hostileCandidate}, internet`);
	assert.strictEqual(
		collectSubtreeInnerHTMLWrites(noZoneTitle).length,
		0,
		'WAN-zone candidates must render as text nodes, never an HTML sink'
	);

	function collectText(node) {
		if (!node) return '';
		if (node.nodeType === 3) return String(node.textContent || '');
		const kids = node.childNodes || node.children || [];
		let out = '';
		for (let i = 0; i < kids.length; i++) out += collectText(kids[i]);
		return out;
	}
	const nfLogNodes = logging.buildEmptyStateNodes(
		{
			loggingStatus: { wan_log: false, blockers: ['nf_log_ipv4_missing'] },
			loggingBusy: false,
			showConsent: false
		},
		{ onEnable: function () {} }
	);
	const nfLogText = nfLogNodes.map(collectText).join('\n');
	assert.ok(
		nfLogText.includes('opkg update && opkg install kmod-nf-log kmod-nf-log6'),
		'nf_log_missing empty state must name published kmods, got: ' + nfLogText
	);
	assert.ok(
		nfLogText.includes('apk -U add kmod-nf-log kmod-nf-log6'),
		'nf_log_missing empty state must include the OpenWrt 25.12 apk command, got: ' + nfLogText
	);
	assert.ok(
		!nfLogText.includes('kmod-nf-log-ipv4'),
		'empty state must not name unpublished kmod-nf-log-ipv4'
	);
	assert.ok(
		!nfLogText.includes('kmod-nf-log-ipv6'),
		'empty state must not name unpublished kmod-nf-log-ipv6'
	);

	const toolbarHost = new Element('span');
	toolbarHost.style = {};
	logging.renderToolbar(
		toolbarHost,
		{
			loggingStatus: {
				wan_log: false,
				blockers: ['no_wan_zone'],
				wan_zone_candidates: [hostileCandidate, 'internet']
			},
			loggingBusy: false,
			loggingNotice: ''
		},
		{ onEnable: function () {}, onDisable: function () {} }
	);
	const toolbarStatus = Array.prototype.find.call(toolbarHost.childNodes, function (node) {
		return node._attrs && node._attrs['class'] === 'fwlive-logging-status';
	});
	assert.ok(toolbarStatus, 'no-zone toolbar must render a status span');
	const toolbarCode = Array.prototype.find.call(toolbarStatus.childNodes, function (node) {
		return node.tagName === 'code';
	});
	assert.ok(toolbarCode, 'no-zone toolbar must render candidate names');
	assert.strictEqual(toolbarCode.childNodes[0].textContent, `${hostileCandidate}, internet`);
	assert.strictEqual(
		collectSubtreeInnerHTMLWrites(toolbarStatus).length,
		0,
		'toolbar WAN-zone candidates must render as text nodes, never an HTML sink'
	);

	const limited = {
		loggingStatus: {
			wan_log: false,
			blockers: ['wan_zone_limit_exceeded', 'nf_log_ipv4_missing']
		}
	};
	const limitedToolbar = new Element('span');
	limitedToolbar.style = {};
	logging.renderToolbar(limitedToolbar, limited, {});
	const limitedEmpty = logging.buildEmptyStateNodes(limited, {});
	for (const nodes of [limitedToolbar.childNodes, limitedEmpty]) {
		const message = Array.from(nodes, collectText).join(' ');
		assert.match(message, /fallback scan can check up to eight firewall zones/);
		assert.doesNotMatch(message, /no WAN zone|kernel log modules/i);
		assert.ok(!Array.from(nodes).some((node) => node.tagName === 'button'));
	}

	// A stale enabled flag must not expose Disable when status is unavailable.
	for (const wanLog of [false, true]) {
		const unavailable = {
			loggingStatus: {
				wan_log: wanLog,
				blockers: ['nf_log_ipv4_missing', 'wan_status_unavailable'],
				wan_zone_candidates: [hostileCandidate]
			},
			showConsent: true
		};
		const unavailableToolbar = new Element('span');
		unavailableToolbar.style = {};
		logging.renderToolbar(unavailableToolbar, unavailable, {});
		const unavailableEmpty = logging.buildEmptyStateNodes(unavailable, {});
		for (const children of [unavailableToolbar.childNodes, unavailableEmpty]) {
			const text = Array.from(children, collectText).join(' ');
			assert.match(text, /WAN logging status unavailable. Check the WAN zone settings/);
			assert.doesNotMatch(text, /no WAN zone|kernel log modules|logging is off|<img/i);
			assert.equal(findButton({ childNodes: children }), null);
			const elements = Array.from(children).flatMap((node) => [node, ...node.childNodes]);
			const link = elements.find((node) => node.tagName === 'a');
			assert.equal(link.getAttribute('href'), '/cgi-bin/luci/admin/network/firewall/zones');
			assert.equal(collectText(link), 'Network → Firewall');
			for (const node of children)
				assert.equal(collectSubtreeInnerHTMLWrites(node).length, 0);
		}
	}

	const okNoticeNodes = logging.buildEmptyStateNodes(
		{
			loggingStatus: { wan_log: true, blockers: [] },
			loggingBusy: false,
			loggingNotice: 'WAN drop/reject logging is on.',
			loggingNoticeFail: false,
			showConsent: false
		},
		{ onEnable: function () {} }
	);
	const okNotice = okNoticeNodes.find(function (node) {
		return node._attrs && String(node._attrs['class']).indexOf('fwlive-logging-notice') >= 0;
	});
	assert.ok(okNotice, 'success notice must render');
	assert.strictEqual(okNotice._attrs['class'], 'fwlive-logging-notice');

	const failNoticeNodes = logging.buildEmptyStateNodes(
		{
			loggingStatus: { wan_log: false, blockers: [] },
			loggingBusy: false,
			loggingNotice: 'Could not enable logging.',
			loggingNoticeFail: true,
			showConsent: false
		},
		{ onEnable: function () {} }
	);
	const failNotice = failNoticeNodes.find(function (node) {
		return node._attrs && String(node._attrs['class']).indexOf('fwlive-logging-notice') >= 0;
	});
	assert.ok(failNotice, 'failure notice must render');
	assert.ok(
		String(failNotice._attrs['class']).indexOf('fwlive-logging-notice-fail') >= 0,
		'failure notice must use the fail class, got: ' + failNotice._attrs['class']
	);
}

function findButton(node) {
	if (!node) return null;
	if (node.tagName === 'button') return node;
	const children = node.childNodes || [];
	for (let i = 0; i < children.length; i++) {
		const button = findButton(children[i]);
		if (button) return button;
	}
	return null;
}

/* Consent is only persistent after the view's enable RPC succeeds. */
function testEnableButtonDoesNotPersistEarly() {
	const storage = {};
	const localStorage = {
		getItem: function (key) {
			return Object.prototype.hasOwnProperty.call(storage, key) ? storage[key] : null;
		},
		setItem: function (key, value) {
			storage[key] = String(value);
		}
	};
	const log = loadFwliveModule('log');
	const links = loadFwliveModule('links', { log: log });
	const logging = loadFwliveModule('logging', {
		links: links,
		E: luciE.E,
		document: luciE.document,
		localStorage: localStorage
	});
	let enableCalls = 0;

	[true, false].forEach(function (showConsent) {
		const nodes = logging.buildEmptyStateNodes(
			{
				loggingStatus: { wan_log: false, blockers: [] },
				loggingBusy: false,
				showConsent: showConsent
			},
			{
				onEnable: function () {
					enableCalls++;
				},
				onDismissConsent: function () {}
			}
		);
		const button = findButton({ childNodes: nodes });
		assert.ok(button, 'enable button must render for both empty-state variants');
		assert.ok(button._listeners.click && button._listeners.click.length === 1);
		button._listeners.click[0]();
		assert.equal(
			localStorage.getItem('fwlive-logging-consent-v1'),
			null,
			'enable click must not persist consent before RPC success'
		);
	});

	assert.equal(enableCalls, 2, 'both empty-state enable buttons must invoke the callback');
}

function collectText(node) {
	if (!node) return '';
	if (node.nodeType === 3) return String(node.textContent || '');
	const kids = node.childNodes || [];
	let out = '';
	for (let i = 0; i < kids.length; i++) out += collectText(kids[i]);
	return out;
}

function testUnknownStatusEmptyStateSkipsOffCopy() {
	const log = loadFwliveModule('log');
	const links = loadFwliveModule('links', { log: log });
	const logging = loadFwliveModule('logging', {
		links: links,
		E: luciE.E,
		document: luciE.document
	});
	const notice = 'Could not load logging status.';
	const nodes = logging.buildEmptyStateNodes(
		{
			loggingStatus: null,
			loggingBusy: false,
			loggingNotice: notice,
			showConsent: false
		},
		{ onEnable: function () {}, onDismissConsent: function () {} }
	);
	const text = collectText({ childNodes: nodes });
	assert.match(text, /Could not load logging status/);
	assert.doesNotMatch(text, /Logging is off on this router/);
	assert.equal(findButton({ childNodes: nodes }), null, 'unknown status must not render Enable');
	assert.equal(
		nodes.some(function (node) {
			return node._attrs && node._attrs.id === 'fwlive-consent';
		}),
		false,
		'unknown status must not render the consent panel'
	);
	assert.deepEqual(
		nodes[0]._innerHTMLWrites || [],
		[],
		'unknown-status notice must stay on text nodes'
	);
}

/* --- document shim fidelity for E('a', ..., [...]) --- */
function testDocumentShim() {
	assert.ok(document.createElement('div') instanceof Element);
	const t = document.createTextNode('<b>x</b>');
	assert.ok(t instanceof TextNode);
	assert.strictEqual(t.textContent, '<b>x</b>');
	assert.ok(document.createDocumentFragment().nodeType === 11);
}

testArrayChildCreatesTextNode();
testBareStringChildWritesInnerHTML();
testHtmlShapedValueDiscrimination();
testAttrsAndNodeChildren();
testNestedArrayChildren();
testHarnessIsNotFakeE();
testRealRendererIntegration();
testEnableButtonDoesNotPersistEarly();
testUnknownStatusEmptyStateSkipsOffCopy();
testDocumentShim();

console.log('fwlive E() harness tests passed');
