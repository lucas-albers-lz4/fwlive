#!/usr/bin/env node
'use strict';

/**
 * Guard: Node parser (core/fwlive-log.js) and LuCI mirror (fwlive/log.js) stay aligned.
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('./lib/child-process-timeout');
const { loadFwliveModule } = require('./lib/load-fwlive-module');

const ROOT = path.join(__dirname, '..');
const CORE = path.join(ROOT, 'core/fwlive-log.js');
const LUCI = path.join(
	ROOT,
	'openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js'
);

const core = require(CORE);
const luci = loadFwliveModule('log');

const samples = [ 'pass', 'drop', 'reject', 'block', 'accept', '', null, 'PASS' ];
for (let i = 0; i < samples.length; i++) {
	const a = samples[i];
	assert.strictEqual(
		core.actionRowClass(a),
		luci.actionRowClass(a),
		'actionRowClass mismatch for ' + JSON.stringify(a)
	);
}

assert.strictEqual(core.actionRowClass('pass'), 'fwlive-action fwlive-pass');
assert.strictEqual(core.actionRowClass('drop'), 'fwlive-action fwlive-deny');

const spaceTs = { time: '2024-01-01 12:00:00' };
assert.strictEqual(core.timestampUnix(spaceTs), luci.timestampUnix(spaceTs));
assert.strictEqual(
	core.timestampUnix({ time: '2024-01-01T12:00:00Z' }),
	luci.timestampUnix({ time: '2024-01-01T12:00:00Z' })
);
const outOfRangeTs = { time: -1e16, msg: 'fw4: ACCEPT IN=wan SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP' };
assert.strictEqual(core.timestampUnix(outOfRangeTs), null);
assert.strictEqual(luci.timestampUnix(outOfRangeTs), null);
assert.deepStrictEqual(luci.normalizeEntry(outOfRangeTs), core.normalizeEntry(outOfRangeTs));

const negativeMillisTs = { time: -1700000000000, msg: outOfRangeTs.msg };
assert.strictEqual(core.timestampUnix(negativeMillisTs), -1700000000);
assert.strictEqual(luci.timestampUnix(negativeMillisTs), core.timestampUnix(negativeMillisTs));

const tcpTrailer = {
	time: 1717675747,
	msg: 'kernel: IN=eth0 OUT= MAC=... SRC=10.0.0.2 DST=1.1.1.1 LEN=60 PROTO=TCP SPT=49999 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0'
};
assert.strictEqual(core.normalizeEntry(tcpTrailer).flags, 'SYN');
assert.strictEqual(luci.normalizeEntry(tcpTrailer).flags, 'SYN');

const flagTails = [
	{ msg: 'SRC=1.2.3.4 ECE', flags: 'ECE' },
	{ msg: 'SRC=1.2.3.4 CWR', flags: 'CWR' },
	{ msg: 'SRC=1.2.3.4 ECE CWR', flags: 'ECE,CWR' },
	{ msg: 'SRC=1.2.3.4 SYN ACK URGP=0', flags: 'SYN,ACK' },
	{ msg: 'SRC=1.2.3.4 SYN ACK ECE CWR URGP=0', flags: 'SYN,ACK,ECE,CWR' }
];
for (let i = 0; i < flagTails.length; i++) {
	const sample = flagTails[i];
	const entry = {
		time: 1717675747,
		msg: 'kernel: IN=eth0 OUT= MAC=... SRC=10.0.0.2 DST=1.1.1.1 LEN=60 PROTO=TCP SPT=49999 DPT=443 ' +
			sample.msg.replace(/^SRC=\S+\s+/, '')
	};
	assert.strictEqual(core.parseFlags(sample.msg, {}), sample.flags);
	assert.strictEqual(luci.parseFlags(sample.msg, {}), sample.flags);
	assert.strictEqual(core.normalizeEntry(entry).flags, sample.flags);
	assert.strictEqual(luci.normalizeEntry(entry).flags, sample.flags);
}

const underscoreDeny = {
	time: 1717675807,
	msg: 'reject_from_wan IN=eth0 SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22'
};
assert.strictEqual(core.normalizeEntry(underscoreDeny).action, 'unknown');
assert.strictEqual(core.normalizeEntry(underscoreDeny).action_raw, 'UNKNOWN');
assert.strictEqual(luci.normalizeEntry(underscoreDeny).action, 'unknown');
assert.strictEqual(luci.normalizeEntry(underscoreDeny).action_raw, 'UNKNOWN');

const hyphenDeny = {
	time: 1717675808,
	msg: 'reject wan in: IN=eth0 SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22'
};
assert.strictEqual(core.normalizeEntry(hyphenDeny).action, 'reject');
assert.strictEqual(luci.normalizeEntry(hyphenDeny).action, 'reject');

const suffixDeny = {
	time: 1717675809,
	msg: 'wan_reject IN=eth0 SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22'
};
assert.strictEqual(core.normalizeEntry(suffixDeny).action, 'unknown');
assert.strictEqual(luci.normalizeEntry(suffixDeny).action, 'unknown');
const medialDeny = {
	time: 1717675810,
	msg: 'input_wan_drop IN=eth0 SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22'
};
assert.strictEqual(core.normalizeEntry(medialDeny).action, 'unknown');
assert.strictEqual(luci.normalizeEntry(medialDeny).action, 'unknown');

const optFlags = {
	time: 1717675747,
	msg: 'kernel: IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0 OPT (020405B40103030801010402)'
};
assert.strictEqual(core.normalizeEntry(optFlags).flags, 'SYN');
assert.strictEqual(luci.normalizeEntry(optFlags).flags, 'SYN');

const ifaceAckUdp = {
	time: 1717675747,
	msg: 'kernel: IN=br-ACK OUT=wan SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=UDP SPT=12345 DPT=53 LEN=40'
};
assert.strictEqual(core.normalizeEntry(ifaceAckUdp).proto, 'UDP');
assert.strictEqual(core.normalizeEntry(ifaceAckUdp).flags, '');
assert.strictEqual(luci.normalizeEntry(ifaceAckUdp).flags, '');

const ifaceDrop = {
	time: 1717675747,
	msg: 'kernel: IN=br-drop OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0'
};
assert.strictEqual(core.normalizeEntry(ifaceDrop).action, 'unknown');
assert.strictEqual(core.normalizeEntry(ifaceDrop).action_raw, 'UNKNOWN');
assert.strictEqual(luci.normalizeEntry(ifaceDrop).action, 'unknown');
assert.strictEqual(luci.normalizeEntry(ifaceDrop).action_raw, 'UNKNOWN');

const ifaceAccept = {
	time: 1717675747,
	msg: 'kernel: IN=br-accept OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0'
};
assert.strictEqual(core.normalizeEntry(ifaceAccept).action, 'unknown');
assert.strictEqual(core.normalizeEntry(ifaceAccept).action_raw, 'UNKNOWN');
assert.strictEqual(luci.normalizeEntry(ifaceAccept).action, 'unknown');

const uciRuleVerdictCases = [
	...['Guest Drop Quiet:', 'Guest Allow Quiet:', 'Guest-Drop Quiet:'].map(prefix => ({
		msg: `[14.8] ${prefix} IN=wan OUT= SRC=203.0.113.6 DST=192.168.1.1 PROTO=TCP`,
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: prefix.slice(0, -1)
	})),
	{
		msg: '[14.8] drop wan in: IN=wan OUT= SRC=203.0.113.6 DST=192.168.1.1 PROTO=TCP',
		action: 'drop', action_raw: 'DROP', rule_hint: ''
	},
	{
		msg: '[14.8] reject wan-backup out: OUT=wan SRC=192.168.1.1 DST=203.0.113.6 PROTO=TCP',
		action: 'reject', action_raw: 'REJECT', rule_hint: ''
	},
	{
		msg: '[14.8] reject WAN.2 forward: IN=lan OUT=wan SRC=192.168.1.1 DST=203.0.113.6 PROTO=TCP',
		action: 'reject', action_raw: 'REJECT', rule_hint: ''
	},
	{
		msg: '[14.8] drop wan invalid ct state: IN=wan OUT= SRC=203.0.113.6 DST=192.168.1.1 PROTO=TCP',
		action: 'drop', action_raw: 'DROP', rule_hint: ''
	},
	{
		msg: '[14.8] drop wan inbound: IN=wan OUT= SRC=203.0.113.6 DST=192.168.1.1 PROTO=TCP',
		action: 'drop', action_raw: 'DROP', rule_hint: 'drop wan inbound'
	},
	{
		msg: 'Allow-Ping: IN=br-lan OUT= SRC=192.168.1.10 DST=192.168.1.1 LEN=84 PROTO=ICMP',
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: 'Allow-Ping'
	},
	{
		msg: 'Allow-Ping: DROP IN=wan OUT= SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22',
		action: 'drop', action_raw: 'DROP', rule_hint: 'Allow-Ping'
	},
	{
		msg: 'Kids-Bedtime: IN=br-lan OUT=eth1 SRC=192.168.1.5 DST=1.1.1.1 LEN=60 PROTO=TCP',
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: 'Kids-Bedtime'
	},
	{
		msg: 'drop wan in: IN=wan OUT= SRC=203.0.113.6 DST=192.168.1.1 PROTO=TCP DPT=22',
		action: 'drop', action_raw: 'DROP', rule_hint: ''
	},
	{
		msg: 'Reject-LAN: IN=lan OUT= SRC=192.168.1.20 DST=8.8.8.8 PROTO=TCP SPT=50000 DPT=443',
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: 'Reject-LAN'
	},
	{
		msg: 'Drop-Guest: IN=guest OUT= SRC=192.168.1.30 DST=1.1.1.1 PROTO=UDP SPT=5353 DPT=5353',
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: 'Drop-Guest'
	},
	{
		msg: 'Allow-Ping IN=br-DROP OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP',
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: 'Allow-Ping'
	},
	{
		msg: 'Allow-Ping IN=br-ACCEPT OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP DROP',
		action: 'drop', action_raw: 'DROP', rule_hint: 'Allow-Ping'
	},
	{
		msg: 'Allow-PingIN=br-DROP OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP',
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: 'Allow-Ping'
	},
	{
		msg: 'DROP: IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP',
		action: 'drop', action_raw: 'DROP', rule_hint: 'DROP'
	},
	{
		msg: 'PASS: IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP',
		action: 'pass', action_raw: 'PASS', rule_hint: 'PASS'
	},
	{
		msg: 'DROP:IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP',
		action: 'drop', action_raw: 'DROP', rule_hint: 'DROP'
	},
	{
		msg: 'fw4: Drop-Guest IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP',
		action: 'unknown', action_raw: 'UNKNOWN', rule_hint: 'fw4'
	},
	{
		msg: 'fw4: DROP IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP',
		action: 'drop', action_raw: 'DROP', rule_hint: 'fw4'
	}
];
for (let i = 0; i < uciRuleVerdictCases.length; i++) {
	const sample = uciRuleVerdictCases[i];
	const entry = { time: 1717675908, msg: sample.msg };
	const coreRow = core.normalizeEntry(entry);
	const luciRow = luci.normalizeEntry(entry);
	assert.deepStrictEqual(luciRow, coreRow,
		'normalizeEntry parity for ' + JSON.stringify(sample.msg));
	assert.strictEqual(coreRow.action, sample.action, sample.msg);
	assert.strictEqual(coreRow.action_raw, sample.action_raw, sample.msg);
	assert.strictEqual(coreRow.rule_hint, sample.rule_hint, sample.msg);
}

const midTokenKey = {
	time: 1717675747,
	msg: 'kernel: tagX=DROP IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP'
};
assert.strictEqual(core.normalizeEntry(midTokenKey).action_raw, 'DROP');
assert.strictEqual(luci.normalizeEntry(midTokenKey).action_raw, 'DROP');

const kvPass = core.parseKeyValueLog('IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP MAC=aa:bb PASS=noise');
assert.strictEqual(
	core.inferActionRaw('IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP MAC=aa:bb PASS=noise', kvPass, 'UNKNOWN'),
	'UNKNOWN'
);
assert.strictEqual(
	luci.inferActionRaw('IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP MAC=aa:bb PASS=noise', kvPass, 'UNKNOWN'),
	'UNKNOWN'
);

const classifyMsgs = [
	'',
	'dnsmasq[123]: query',
	'Dnsmasq[1]: x',
	'x DST= DROP',
	'IN=wan OUT= SRC= DST=2001:db8::2 PROTO=TCP',
	'[  239.247521] fwlive-pingIN=lo OUT= SRC=127.0.0.1 DST=127.0.0.1 PROTO=ICMP',
	'not-a-firewall-line at all',
	/* #499 — leading whitespace before daemon prefix must trim like shell */
	'  dnsmasq[1]: IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP',
	' wpad[1]: IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP DROP',
	' IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP',
	/* #620 — NBSP + daemon + netfilter KVs */
	'\u00a0dnsmasq[1]: IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP DROP'
];
for (let i = 0; i < classifyMsgs.length; i++) {
	const msg = classifyMsgs[i];
	const entry = { msg: msg };
	assert.strictEqual(
		core.isFirewallEvent(entry),
		luci.isFirewallEvent(entry),
		'isFirewallEvent mismatch: ' + JSON.stringify(msg)
	);
}

const nonStringMsgs = [42, { nested: true }, ['arr'], true];
for (let i = 0; i < nonStringMsgs.length; i++) {
	const msg = nonStringMsgs[i];
	const entry = { msg: msg };
	assert.strictEqual(core.normalizeNetfilterMessage(msg), '');
	assert.strictEqual(luci.normalizeNetfilterMessage(msg), '');
	assert.strictEqual(core.isFirewallEvent(entry), false);
	assert.strictEqual(luci.isFirewallEvent(entry), core.isFirewallEvent(entry));
	assert.doesNotThrow(() => core.normalizeEntry(entry));
	assert.doesNotThrow(() => luci.normalizeEntry(entry));
	assert.deepStrictEqual(luci.normalizeEntry(entry), core.normalizeEntry(entry));
}

const daemonPrefixSamples = [
	{
		msg: 'wpad-drop IN=wlan0 SRC=203.0.113.5 DST=192.0.2.1 PROTO=TCP DROP',
		expect: true
	},
	{
		msg: 'hostapd-filter IN=wlan0 SRC=203.0.113.5 DST=192.0.2.1 PROTO=TCP DROP',
		expect: true
	},
	{
		msg: 'wpad[1]: filter IN=wlan0 SRC=203.0.113.5 DST=192.0.2.1 PROTO=TCP DROP',
		expect: false
	}
];
for (let i = 0; i < daemonPrefixSamples.length; i++) {
	const sample = daemonPrefixSamples[i];
	assert.strictEqual(core.isFirewallEvent(sample), sample.expect);
	assert.strictEqual(luci.isFirewallEvent(sample), sample.expect);
}

const coreSrc = fs.readFileSync(CORE, 'utf8');
const luciSrc = fs.readFileSync(LUCI, 'utf8');
assert.ok(coreSrc.indexOf('.includes(') < 0, 'core still uses String.includes');
assert.ok(luciSrc.indexOf('.includes(') < 0, 'LuCI still uses String.includes');
assert.ok(coreSrc.indexOf('Object.values') < 0, 'core still uses Object.values');
assert.ok(luciSrc.indexOf('Object.values') < 0, 'LuCI still uses Object.values');
assert.ok(luciSrc.indexOf('@fwlive-codegen:luci-preserve-begin') >= 0, 'missing luci-preserve region');

console.log('fwlive parser sync OK (classify + presentation)');

const SYNC_TS = '2026-03-20T02:00:00.000Z';
/* Representative normalizeEntry lines: OUT-only, forwarding, proto/ports,
 * rule_hint, flags, and length. CLASSIFY_SPEC freshness stays in
 * scripts/gen-luci-wrapper.js. */
const syncSamples = [
	{ time: SYNC_TS, msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=10.0.0.2 DST=1.1.1.1 PROTO=TCP SPT=49999 DPT=443' },
	{ time: SYNC_TS, msg: 'fw4: ACCEPT IN=lo OUT= SRC=127.0.0.1 DST=127.0.0.1 PROTO=ICMP' },
	{ time: SYNC_TS, msg: 'fw4: ACCEPT without key values' },
	{ time: SYNC_TS, msg: 'fw4: ACCEPT IN= OUT=wan SRC=192.168.1.10 DST=203.0.113.8 PROTO=UDP SPT=12345 DPT=53' },
	{ time: SYNC_TS, msg: 'fw4: ACCEPT OUT=eth1 SRC=10.0.0.8 DST=1.1.1.1 PROTO=TCP SPT=40000 DPT=443' },
	{ time: SYNC_TS, msg: 'fw4: REJECT IN=br-lan OUT=wan SRC=192.168.1.20 DST=8.8.8.8 PROTO=TCP SPT=50000 DPT=80' },
	{ time: SYNC_TS, msg: 'fwlive-test: ACCEPT IN=br-lan SRC=192.168.1.10 DST=192.168.1.1 PROTO=UDP SPT=5353 DPT=5353' },
	{ time: SYNC_TS, msg: '[  239.247521] fwlive-pingIN=lo OUT= SRC=127.0.0.1 DST=127.0.0.1 LEN=84 PROTO=ICMP' },
	{ time: SYNC_TS, msg: 'kernel: IN=eth0 OUT= MAC=... SRC=10.0.0.2 DST=1.1.1.1 LEN=60 PROTO=TCP SPT=49999 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0' },
	{ time: SYNC_TS, msg: 'kernel: IN=eth0 OUT= MAC=... SRC=10.0.0.2 DST=1.1.1.1 LEN=60 PROTO=TCP SPT=49999 DPT=443 ECE CWR' },
	{ time: SYNC_TS, msg: 'kernel: IN=eth0 OUT= SRC=10.0.0.2 DST=1.1.1.1 PROTO=TCP SPT=49999 DPT=443 TCPFLAGS=SYN,ACK' },
	{ time: SYNC_TS, msg: 'fw4: DROP IN=wan OUT= SRC=203.0.113.5 DST=192.168.1.1 PROTO=UDP LENGTH=128 SPT=9 DPT=9' },
	{ time: SYNC_TS, msg: 'fw4: DROP IN=wan OUT= SRC=2001:db8::1 DST=2001:db8::2 PROTO=TCP SPT=1234 DPT=443' },
	{ time: SYNC_TS, msg: 'nft: drop IN=wan OUT= SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22' },
	{ time: SYNC_TS, msg: 'kernel: IN=eth0 OUT= MAC=aa SRC=10.0.0.2 DST=1.1.1.1 LEN=60 PROTO=TCP' },
	{ time: SYNC_TS, msg: 'reject wan in: IN=eth0 SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22' },
	{ time: SYNC_TS, msg: 'reject_from_wan IN=eth0 SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22' },
	{ time: SYNC_TS, msg: 'fw4: BLOCK IN=wan OUT= SRC=203.0.113.1 DST=192.168.1.1 PROTO=TCP SPT=1 DPT=22' },
	{ time: SYNC_TS, msg: 'fw4: ACCEPT SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP SPT=1 DPT=2' },
	{ time: SYNC_TS, msg: 'kernel: IN=eth0 OUT= SRC=10.0.0.2 DST=1.1.1.1 PROTO=TCP SPT=49999 DPT=443 FLAGS=PSH' }
];
assert.equal(core.normalizeEntry(syncSamples[7]).rule_hint, 'fwlive-ping',
	'legacy one-token glued nft prefix remains supported');
const multiwordPrefixEntry = { time: SYNC_TS, msg: '[   14.808451] My Prefix IN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 LEN=84 PROTO=ICMP TYPE=8 CODE=0' };
assert.deepStrictEqual(luci.normalizeEntry(multiwordPrefixEntry), core.normalizeEntry(multiwordPrefixEntry),
	'core and LuCI agree on native timestamped multiword nft prefixes');
assert.equal(core.normalizeEntry(multiwordPrefixEntry).rule_hint, 'My Prefix',
	'native timestamped multiword nft prefix is extracted in full');
const syncFilters = [
	{},
	{ q: '10.0.0.2' },
	{ q: '!10.0.0.2' },
	{ action: 'drop' },
	{ action: '!drop' },
	{ interface: 'br-lan' },
	{ interface: 'eth0' },
	{ proto: 'TCP' },
	{ src: '10.0.0.2', dst: '!1.1.1.1' }
];
// Expected outcomes: [sample][filterIndex] — correctness, not just parity.
const syncExpected = [
	[true, true, false, true, false, true, true, true, false],
	[true, false, true, false, true, false, false, false, false],
	[true, false, true, false, true, false, false, false, false],
	[true, false, true, false, true, false, false, false, false],
	[true, false, true, false, true, false, false, true, false],
	[true, false, true, false, true, true, false, true, false],
	[true, false, true, false, true, true, false, false, false],
	[true, false, true, false, true, false, false, false, false],
	[true, true, false, false, true, false, true, true, false],
	[true, true, false, false, true, false, true, true, false],
	[true, true, false, false, true, false, true, true, false],
	[true, false, true, true, false, false, false, false, false],
	[true, false, true, true, false, false, false, true, false],
	[true, false, true, true, false, false, false, true, false],
	[true, true, false, false, true, false, true, true, false],
	[true, false, true, false, true, false, true, true, false],
	[true, false, true, false, true, false, true, true, false],
	[true, false, true, false, true, false, false, true, false],
	[true, false, true, false, true, false, false, true, false],
	[true, true, false, false, true, false, true, true, false]
];
assert.strictEqual(syncSamples.length, 20);
assert.strictEqual(syncExpected.length, syncSamples.length);
for (let i = 0; i < syncSamples.length; i++) {
	const coreRow = core.normalizeEntry(syncSamples[i]);
	const luciRow = luci.normalizeEntry(syncSamples[i]);
	assert.deepStrictEqual(luciRow, coreRow,
		'normalizeEntry mismatch for ' + JSON.stringify(syncSamples[i].msg));
	for (let j = 0; j < syncFilters.length; j++) {
		assert.strictEqual(
			core.matchesFilter(coreRow, syncFilters[j]),
			syncExpected[i][j],
			'unexpected filter result for sample ' + i + ' filter ' + JSON.stringify(syncFilters[j])
		);
		assert.strictEqual(
			luci.matchesFilter(luciRow, syncFilters[j]),
			core.matchesFilter(coreRow, syncFilters[j]),
			'matchesFilter mismatch for filter ' + JSON.stringify(syncFilters[j])
		);
	}
}

const forwardingRow = core.normalizeEntry(syncSamples[0]);
assert.strictEqual(forwardingRow.direction, 'forward');
assert.ok(forwardingRow.interface_in && forwardingRow.interface_out);
assert.strictEqual(luci.normalizeEntry(syncSamples[0]).direction, 'forward');

const outOnlyRow = core.normalizeEntry(syncSamples[3]);
assert.strictEqual(outOnlyRow.direction, 'out');
assert.strictEqual(outOnlyRow.interface_in, '');
assert.strictEqual(outOnlyRow.interface_out, 'wan');
assert.strictEqual(outOnlyRow.proto, 'UDP');
assert.strictEqual(outOnlyRow.sport, '12345');
assert.strictEqual(outOnlyRow.dport, '53');
assert.strictEqual(luci.normalizeEntry(syncSamples[3]).direction, 'out');

const outOnlyNoInKey = core.normalizeEntry(syncSamples[4]);
assert.strictEqual(outOnlyNoInKey.direction, 'out');
assert.strictEqual(outOnlyNoInKey.interface_out, 'eth1');
assert.strictEqual(luci.normalizeEntry(syncSamples[4]).direction, 'out');

const originalCoreRules = core.CLASSIFY_SPEC.rules;
const originalLuciRules = luci.CLASSIFY_SPEC.rules;
try {
	const sparseValues = [];
	sparseValues.length = 1;
	const malformedSpecs = [
		[],
		[{ and: [{ kv: [] }] }],
		[{ or: [] }],
		[{ and: [{ kv: 'SRC' }] }],
		[{ and: [{ kv: [1] }] }],
		[{ and: [{ kv: sparseValues }] }],
		[{ and: [{ kvAny: [] }] }],
		[{ and: [{ kvAny: 'SRC' }] }],
		[{ and: [{ action: 'knownx' }] }],
		[{ and: [{ hint: 0 }] }],
		[null],
		[{ kv: ['a"b'] }],
		[{ kvAny: ['a\\b'] }],
		[{ and: [{ kv: ['SRC'], hint: true }] }],
		[{ or: [{ kv: ['SRC'] }, { kv: [] }] }]
	];
	for (let i = 0; i < malformedSpecs.length; i++) {
		core.CLASSIFY_SPEC.rules = malformedSpecs[i];
		luci.CLASSIFY_SPEC.rules = malformedSpecs[i];
		let coreError;
		let luciError;
		try {
			core.validateClassifySpec(core.CLASSIFY_SPEC);
		} catch (error) {
			coreError = error;
		}
		try {
			luci.validateClassifySpec(luci.CLASSIFY_SPEC);
		} catch (error) {
			luciError = error;
		}
		assert.ok(coreError instanceof Error, 'core validator accepted ' + JSON.stringify(malformedSpecs[i]));
		assert.ok(luciError instanceof Error, 'LuCI validator accepted ' + JSON.stringify(malformedSpecs[i]));
		assert.equal(luciError.message, coreError.message,
			'validator error text mismatch for ' + JSON.stringify(malformedSpecs[i]));
	}
	const validOrRule = [{ or: [{ kv: ['SRC'] }] }];
	core.CLASSIFY_SPEC.rules = validOrRule;
	luci.CLASSIFY_SPEC.rules = validOrRule;
	assert.equal(core.evaluateClassifySpec('SRC=192.0.2.1'), true);
	assert.equal(luci.evaluateClassifySpec('SRC=192.0.2.1'), true);
} finally {
	core.CLASSIFY_SPEC.rules = originalCoreRules;
	luci.CLASSIFY_SPEC.rules = originalLuciRules;
}

// A later unneeded predicate must not be evaluated or revalidated per line.
for (const parser of [core, luci]) {
	const original = parser.CLASSIFY_SPEC.rules;
	const unreachable = { get hint() { throw new Error('unreachable predicate was read'); } };
	try {
		parser.CLASSIFY_SPEC.rules = [{ or: [{ kv: ['SRC'] }, unreachable] }];
		assert.equal(parser.evaluateClassifySpec('SRC=192.0.2.1'), true,
			'OR must stop after its first true branch without per-line validation');
		parser.CLASSIFY_SPEC.rules = [{ and: [{ kv: ['SRC'] }, unreachable] }];
		assert.equal(parser.evaluateClassifySpec('DST=192.0.2.1'), false,
			'AND must stop after its first false branch without per-line validation');
	} finally {
		parser.CLASSIFY_SPEC.rules = original;
	}
}

// Malformed trusted source fails at module initialization, before any log is read.
for (const sourcePath of [CORE, LUCI]) {
	const original = fs.readFileSync(sourcePath, 'utf8');
	const broken = original.replace('rules: [', 'rules: [{ invalidPredicate: true },');
	assert.notEqual(broken, original, 'module fault must modify the static spec');
	const load = new Function('module', 'require', 'baseclass', broken);
	assert.throws(() => load({ exports: {} }, require, { extend: (desc) => desc }),
		/unrecognised CLASSIFY_SPEC predicate node/,
		'malformed spec must fail at load time in both runtimes');
}

console.log('fwlive parser sync OK (normalize + filter)');

// Independent IPv6 substring expectations for both source and destination.
for (const implementation of [core, luci]) {
	for (const field of ['src', 'dst']) {
		const row = { src: '2001:db8:ABCD::1', dst: '2001:db8:ABCD::2' };
		assert.strictEqual(implementation.matchesFilter(row, { [field]: 'DB8:abcd' }), true);
		assert.strictEqual(implementation.matchesFilter(row, { [field]: '!DB8:abcd' }), false);
		assert.strictEqual(implementation.matchesFilter(row, { [field]: '!DB8:ffff' }), true);
		assert.strictEqual(implementation.matchesFilter(row, { [field]: 'DB8:ffff' }), false);
		assert.strictEqual(implementation.matchesFilter(row, { [field]: '' }), true);
	}
}

const IS_FW = path.join(ROOT,
	'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-is-firewall-event.sh');

function shellIsFirewallMany(msgs) {
	const flags = [];
	for (let i = 0; i < msgs.length; i++) {
		const r = spawnSync('sh', ['-c',
			'. "$IS_FW" && is_firewall_event_msg "$FW_MSG" && echo yes || echo no'], {
			encoding: 'utf8',
			env: {
				...process.env,
				FILTER_DIR: path.dirname(IS_FW),
				IS_FW: IS_FW,
				FW_MSG: msgs[i]
			}
		});
		assert.equal(r.status, 0, r.stderr || 'shell classify failed for ' + JSON.stringify(msgs[i]));
		flags.push(r.stdout.trim() === 'yes');
	}
	return flags;
}

function seededRng(seed) {
	let s = seed >>> 0;
	return function() {
		s = (Math.imul(s, 1664525) + 1013904223) >>> 0;
		return s / 4294967296;
	};
}

function generatedParserCorpus(n) {
	const rng = seededRng(1246);
	const pick = function(arr) {
		return arr[Math.floor(rng() * arr.length)];
	};
	const prefixes = [
		'', 'fw4: DROP ', 'fw4: ', 'kernel: ', 'Kids-Bedtime: ',
		'WAN', 'fwlive-ping', 'dnsmasq[1]: ', 'Allow-Ping: '
	];
	const ifaces = ['wan', 'br-lan', 'eth0', 'lo'];
	const protos = ['TCP', 'UDP', 'ICMP'];
	const extras = [
		'',
		' PHYSIN=lan1 PHYSOUT=lan2',
		' HTYPE=1 MACSRC=aa:bb:cc:dd:ee:ff',
		' LEN=68 PROTO=UDP SPT=1 DPT=53 LEN=48'
	];
	const ws = ['', ' ', '\t', '\u00a0'];
	const out = [];
	for (let i = 0; i < n; i++) {
		const pfx = pick(prefixes);
		const glued = rng() < 0.3 && pfx !== '' && pfx.indexOf(':') < 0 && !/ $/.test(pfx);
		const inPart = (glued ? '' : ' ') + 'IN=' + pick(ifaces);
		out.push({
			time: 1717676000 + i,
			msg: pick(ws) + pfx + inPart + ' OUT= SRC=192.0.2.' + (i % 250) +
				' DST=198.51.100.' + (i % 250) + ' PROTO=' + pick(protos) + pick(extras)
		});
	}
	return out;
}

const fixtureFiles = [
	'logread-mixed.json',
	'logread-iptables.json',
	'logread-tcp-flags.json',
	'logread-parser-kv.json'
];
const diffEntries = [];
for (let i = 0; i < fixtureFiles.length; i++) {
	const payload = JSON.parse(fs.readFileSync(
		path.join(__dirname, 'fixtures', fixtureFiles[i]), 'utf8'));
	const log = payload.log || [];
	for (let j = 0; j < log.length; j++)
		diffEntries.push(log[j]);
}
for (let i = 0; i < classifyMsgs.length; i++)
	diffEntries.push({ msg: classifyMsgs[i] });
const generated = generatedParserCorpus(48);
for (let i = 0; i < generated.length; i++)
	diffEntries.push(generated[i]);

const shellFlags = shellIsFirewallMany(diffEntries.map((e) => e.msg || ''));
for (let i = 0; i < diffEntries.length; i++) {
	const entry = diffEntries[i];
	const coreFw = core.isFirewallEvent(entry);
	const luciFw = luci.isFirewallEvent(entry);
	assert.strictEqual(luciFw, coreFw,
		'isFirewallEvent luci mismatch: ' + JSON.stringify(entry.msg));
	assert.strictEqual(shellFlags[i], coreFw,
		'isFirewallEvent shell mismatch: ' + JSON.stringify(entry.msg));
	const coreRow = core.normalizeEntry(entry);
	const luciRow = luci.normalizeEntry(entry);
	assert.deepStrictEqual(luciRow, coreRow,
		'normalizeEntry mismatch: ' + JSON.stringify(entry.msg));
	for (let j = 0; j < syncFilters.length; j++) {
		assert.strictEqual(
			luci.matchesFilter(luciRow, syncFilters[j]),
			core.matchesFilter(coreRow, syncFilters[j]),
			'matchesFilter mismatch for ' + JSON.stringify(entry.msg) +
				' filter ' + JSON.stringify(syncFilters[j])
		);
	}
}

console.log('fwlive parser sync OK (differential core/LuCI/shell)');
