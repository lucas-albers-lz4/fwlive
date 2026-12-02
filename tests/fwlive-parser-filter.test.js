#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const core = require('../core/fwlive-log.js');

function run() {
	const sample = {
		time: '2026-03-20T02:00:00.000Z',
		msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=10.0.0.2 DST=1.1.1.1 PROTO=TCP SPT=49999 DPT=443'
	};
	const row = core.normalizeEntry(sample);
	assert.equal(row.timestamp, Math.floor(new Date(sample.time).getTime() / 1000));
	assert.equal(row.timestamp_display, '2026-03-20T02:00:00.000Z');

	const spaceTime = {
		time: '2026-03-20 02:00:00',
		msg: sample.msg
	};
	const spaceRow = core.normalizeEntry(spaceTime);
	assert.equal(spaceRow.timestamp, Math.floor(new Date('2026-03-20T02:00:00').getTime() / 1000));

	const malformedTimestamp = {
		time: -1e16,
		msg: 'fw4: ACCEPT IN=wan SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP'
	};
	assert.equal(core.timestampUnix(malformedTimestamp), null);
	assert.doesNotThrow(() => core.normalizeEntry(malformedTimestamp));
	assert.equal(core.normalizeEntry(malformedTimestamp).timestamp_display, '');

	const negativeMillisTimestamp = {
		time: -1700000000000,
		msg: sample.msg
	};
	assert.equal(core.timestampUnix(negativeMillisTimestamp), -1700000000);
	assert.equal(
		core.filterLogEntries([sample, malformedTimestamp]).length,
		2,
		'one malformed timestamp must not abort the batch'
	);
	assert.equal(row.action, 'drop');
	assert.equal(row.action_raw, 'DROP');
	assert.equal(row.proto, 'TCP');
	assert.equal(row.src, '10.0.0.2');
	assert.equal(row.dst, '1.1.1.1');
	assert.equal(row.sport, '49999');
	assert.equal(row.dport, '443');
	assert.equal(row.interface_in, 'br-lan');
	assert.equal(row.interface_out, 'eth0');
	assert.equal(row.direction, 'forward');

	assert.equal(core.isFirewallEvent(sample), true);
	assert.equal(core.isFirewallEvent({ msg: 'dnsmasq[1]: started' }), false);
	assert.equal(core.isFirewallEvent({ msg: 'fw4: ACCEPT without key values' }), true);

	const weak = core.normalizeEntry({ msg: 'fw4: ACCEPT without key values' });
	assert.equal(weak.action, 'pass');
	assert.equal(weak.action_raw, 'ACCEPT');

	// Real nft log prefix glued to IN= (QEMU / kernel nf_log).
	const nftPing = {
		time: 1780797240,
		msg: '[  239.247521] fwlive-pingIN=lo OUT= MAC=00:00:00:00:00:00:00:00:00:00:00:00:08:00 SRC=127.0.0.1 DST=127.0.0.1 LEN=84 TOS=0x00 PREC=0x00 TTL=64 ID=6376 DF PROTO=ICMP TYPE=8 CODE=0 ID=3139 SEQ=2'
	};
	assert.equal(core.isFirewallEvent(nftPing), true);
	const pingRow = core.normalizeEntry(nftPing);
	assert.equal(pingRow.interface_in, 'lo');
	assert.equal(pingRow.interface_out, '');
	assert.equal(pingRow.direction, 'in');
	assert.equal(pingRow.proto, 'ICMP');
	assert.equal(pingRow.src, '127.0.0.1');
	assert.equal(pingRow.dst, '127.0.0.1');
	assert.equal(pingRow.length, 84);
	assert.equal(pingRow.action, 'unknown');
	assert.equal(pingRow.action_raw, 'UNKNOWN');
	assert.equal(pingRow.rule_hint, 'fwlive-ping');
	assert.equal(pingRow.rule_label, 'fwlive ping');

	const multiwordNftPrefix = {
		time: 1780797240000,
		msg: '[   14.808451] My Prefix IN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 LEN=84 PROTO=ICMP TYPE=8 CODE=0'
	};
	assert.equal(core.isFirewallEvent(multiwordNftPrefix), true,
		'multiword rule-label extraction must keep the existing packet classifier result');
	const multiwordRow = core.normalizeEntry(multiwordNftPrefix);
	assert.equal(multiwordRow.rule_hint, 'My Prefix');
	assert.equal(multiwordRow.rule_label, 'My Prefix');
	assert.equal(core.normalizeEntry({
		msg: '[   14.808451] My PrefixIN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 LEN=84 PROTO=ICMP'
	}).rule_hint, 'My Prefix',
	'multiword prefix still parses when the packet key is glued to its final word');
	assert.equal(core.parseRuleHint('My Prefix IN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 PROTO=ICMP'), '',
		'multiword prefix extraction is limited to native timestamped packet records');

	const outOnly = core.normalizeEntry({
		time: sample.time,
		msg: 'fw4: ACCEPT IN= OUT=wan SRC=192.168.1.10 DST=203.0.113.8 PROTO=UDP SPT=12345 DPT=53'
	});
	assert.equal(outOnly.direction, 'out');
	assert.equal(outOnly.interface_in, '');
	assert.equal(outOnly.interface_out, 'wan');
	assert.equal(outOnly.proto, 'UDP');
	assert.equal(outOnly.sport, '12345');
	assert.equal(outOnly.dport, '53');

	const fw4Drop = core.normalizeEntry({
		time: 1717675742,
		msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=192.168.1.150 DST=8.8.8.8 PROTO=TCP'
	});
	assert.equal(fw4Drop.rule_hint, 'fw4');

	const fwliveTest = core.normalizeEntry({
		time: 1717675740,
		msg: 'fwlive-test: ACCEPT IN=br-lan SRC=192.168.1.10 DST=192.168.1.1 PROTO=UDP'
	});
	assert.equal(fwliveTest.rule_hint, 'fwlive-test');

	// Ambiguous kernel line without explicit verdict stays unknown.
	const kernelOnly = {
		time: 1717675740,
		msg: 'kernel: IN=eth0 OUT= MAC=aa SRC=10.0.0.2 DST=1.1.1.1 LEN=60 PROTO=TCP'
	};
	const kernelRow = core.normalizeEntry(kernelOnly);
	assert.equal(kernelRow.action, 'unknown');

	const optRow = core.normalizeEntry({
		time: 1717675747,
		msg: 'kernel: IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0 OPT (020405B40103030801010402)'
	});
	assert.equal(optRow.flags, 'SYN');
	const brAck = core.normalizeEntry({
		time: 1717675747,
		msg: 'kernel: IN=br-ACK OUT=wan SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=UDP SPT=12345 DPT=53 LEN=40'
	});
	assert.equal(brAck.proto, 'UDP');
	assert.equal(brAck.flags, '');
	const brDrop = core.normalizeEntry({
		time: 1717675747,
		msg: 'kernel: IN=br-drop OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0'
	});
	assert.equal(brDrop.action, 'unknown');
	assert.equal(brDrop.action_raw, 'UNKNOWN');
	const brAccept = core.normalizeEntry({
		time: 1717675747,
		msg: 'kernel: IN=br-accept OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0'
	});
	assert.equal(brAccept.action, 'unknown');
	assert.equal(brAccept.action_raw, 'UNKNOWN');
	const midTokenKey = core.normalizeEntry({
		time: 1717675747,
		msg: 'kernel: tagX=DROP IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP'
	});
	assert.equal(midTokenKey.action, 'drop');
	assert.equal(midTokenKey.action_raw, 'DROP');

	assert.equal(core.parseFlags('SRC=1.2.3.4 ECE', {}), 'ECE');
	assert.equal(core.parseFlags('SRC=1.2.3.4 CWR', {}), 'CWR');
	assert.equal(core.parseFlags('SRC=1.2.3.4 ECE CWR', {}), 'ECE,CWR');
	assert.equal(core.parseFlags('SRC=1.2.3.4 SYN ACK URGP=0', {}), 'SYN,ACK');
	assert.equal(core.parseFlags('SRC=1.2.3.4 SYN ACK ECE CWR URGP=0', {}), 'SYN,ACK,ECE,CWR');

	// iptables LOG samples (issue #7).
	const iptFixture = path.join(__dirname, 'fixtures', 'logread-iptables.json');
	const iptPayload = JSON.parse(fs.readFileSync(iptFixture, 'utf8'));
	for (const entry of iptPayload.log) {
		const js = core.isFirewallEvent(entry);
		const expected = !(entry.msg || '').includes('dnsmasq');
		assert.equal(js, expected, `iptables fixture: ${entry.msg}`);
	}
	const iptPing = core.normalizeEntry(iptPayload.log[0]);
	assert.equal(iptPing.rule_hint, 'fwlive-ping');
	assert.equal(iptPing.action, 'unknown');
	assert.equal(iptPing.interface_in, 'br-lan');
	const iptDrop = core.normalizeEntry(iptPayload.log[1]);
	assert.equal(iptDrop.action, 'drop');
	assert.equal(iptDrop.rule_hint, '');
	const iptChain = core.normalizeEntry(iptPayload.log[2]);
	assert.equal(iptChain.rule_hint, 'custom-chain');
	assert.equal(iptChain.action, 'pass');
	const iptGlued = core.normalizeEntry(iptPayload.log[3]);
	assert.equal(iptGlued.rule_hint, 'fwlive-test');
	const ipt2102 = core.normalizeEntry(iptPayload.log[5]);
	assert.equal(ipt2102.rule_hint, 'fwlive-custom');
	assert.equal(ipt2102.action, 'unknown');
	assert.equal(ipt2102.interface_in, 'lo');

	const validFirewall = {
		time: 1717675740,
		msg: 'fw4: DROP IN=br-lan OUT=eth0 SRC=10.0.0.2 DST=1.1.1.1 PROTO=TCP SPT=49999 DPT=443'
	};
	const nonStringMsgs = [42, { nested: true }, ['arr'], true];
	const mixed = [];
	for (let i = 0; i < nonStringMsgs.length; i++) {
		const bad = nonStringMsgs[i];
		assert.doesNotThrow(() => core.normalizeNetfilterMessage(bad));
		assert.equal(core.normalizeNetfilterMessage(bad), '');
		assert.doesNotThrow(() => core.isFirewallEvent({ msg: bad }));
		assert.equal(core.isFirewallEvent({ msg: bad }), false);
		assert.doesNotThrow(() => core.normalizeEntry({ msg: bad }));
		mixed.push({ id: 'bad-' + i, msg: bad });
		mixed.push({
			id: 'good-' + i,
			time: validFirewall.time,
			msg: validFirewall.msg
		});
	}
	const mixedRows = core.filterLogEntries(mixed);
	assert.equal(mixedRows.length, nonStringMsgs.length,
		'one valid firewall row after each non-string msg must survive');
	for (let i = 0; i < mixedRows.length; i++) {
		assert.equal(mixedRows[i].id, 'log:good-' + i);
		assert.equal(mixedRows[i].action, 'drop');
		assert.equal(mixedRows[i].src, '10.0.0.2');
	}

	console.log('fwlive parser/filter tests passed');
}

run();
