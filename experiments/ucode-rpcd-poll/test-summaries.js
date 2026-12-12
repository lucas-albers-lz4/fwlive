// SPDX-License-Identifier: Apache-2.0
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { CLASSIFY_SPEC } = require('../../core/fwlive-log');
const { execFileSync } = require('../../tests/lib/child-process-timeout');

const [ucode = 'ucode', ...flags] = process.argv.slice(2);
const classifier = path.join(__dirname,
	'../../openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-is-firewall-event.awk');
const nativeDriver = path.join(__dirname, 'test-native.uc');
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-poll-summaries-'));
test.after(() => fs.rmSync(work, { recursive: true, force: true }));
const spec = path.join(work, 'spec.json');
fs.writeFileSync(spec, JSON.stringify(CLASSIFY_SPEC));

function packet(prefix, source = '203.0.113.1') {
	return `${prefix} IN=wan OUT= SRC=${source} DST=192.0.2.1 PROTO=TCP SPT=53201 DPT=22`;
}

function summaryCase(name, messages, checkBaseline) {
	test(name, () => {
		const log = messages.map((msg, id) => ({
			msg, id, priority: 4, source: 0, time: 1717675750123 + id
		}));
		const options = { encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' } };
		const baseline = JSON.parse(execFileSync('busybox',
			['awk', '-v', 'MODE=json_reply', '-v', 'SUMMARY=1', '-f', classifier], {
				...options, input: log.map(row => JSON.stringify(row) + '\n').join('')
			}));
		assert.equal(baseline.messages_received, log.length);
		checkBaseline(baseline);

		const native = JSON.parse(execFileSync(ucode, [...flags, '-S', '--', nativeDriver, spec, '--summary'], {
			...options, input: JSON.stringify({ log })
		}));
		assert.deepEqual(native, baseline);
	});
}

function counts(...entries) {
	return entries.map(([value, count]) => ({ value, count }));
}

summaryCase('omits summary for an empty logd sample', [], reply => {
	assert.deepEqual(reply, { log: [], messages_received: 0 });
});

summaryCase('omits summary when only unrelated logd rows arrived', [
	'dnsmasq[2230]: DHCPACK(br-lan) 192.0.2.21 02:00:00:00:00:21 laptop',
	'hostapd: wlan0: STA 02:00:00:00:00:21 associated'
], reply => {
	assert.deepEqual(reply, { log: [], messages_received: 2 });
});

summaryCase('counts repeat entries, sorts ties, and limits the leaders to three', [
	packet('fw4: DROP', '203.0.113.9'),
	packet('fw4: DENY', '203.0.113.2'),
	packet('fw4: BLOCK', '203.0.113.1'),
	packet('fw4: REJECT', '203.0.113.3'),
	packet('fw4: DROP', '203.0.113.9'),
	packet('fw4: ACCEPT', '203.0.113.2')
], ({ summary }) => {
	assert.deepEqual(summary.top_talkers, counts(['203.0.113.2', 2], ['203.0.113.9', 2], ['203.0.113.1', 1]));
	assert.deepEqual(summary.top_drops, counts(['drop', 2], ['block', 1], ['deny', 1]));
	assert.deepEqual(summary.top_rules, counts(['fw4', 6]));
});

summaryCase('counts explicit verdicts and ignores verdict words embedded in labels and fields', [
	packet('DROP:'),
	packet('fw4: Drop-Guest'),
	packet('Allow_Ping:') + ' TAG=REJECT',
	packet('fw4: ACCEPT REJECT'),
	packet('[841.570] Allow DROP'),
	'fw4: ReJeCt OUT=wan DST=198.51.100.20 PROTO=UDP DPT=53',
	'fw4: IN=wan OUT= SRC=203.0.113.1 SRC=203.0.113.88 DST=198.51.100.20 PROTO=TCP'
], ({ log, summary }) => {
	assert.equal(log.length, 7);
	assert.deepEqual(summary.top_drops, counts(['drop', 1], ['reject', 1]));
	assert.deepEqual(summary.top_talkers, counts(['203.0.113.1', 6], ['198.51.100.20', 1]));
});

summaryCase('distinguishes timestamped rule labels, policy phrases and untagged prose', [
	packet('[  841.570] guest web access:'),
	packet('[842.100] guest\tweb\taccess'),
	packet('[843.010] drop wan forward:'),
	packet('[843.020] reject guest in:'),
	packet('[844.000] drop wan invalid ct state:'),
	packet('guest web access'),
	packet('kernel: DROP'),
	packet('iptables: DROP')
], ({ log, summary }) => {
	assert.equal(log.length, 8);
	assert.deepEqual(summary.top_rules, counts(['guest\tweb\taccess', 1], ['guest web access', 1]));
	assert.deepEqual(summary.top_drops, counts(['drop', 4], ['reject', 1]));
});

const prefix = 'p'.repeat(30);
const suffix = 's'.repeat(31);
const middleKeys = ['A', 'B', 'C'].map(letter => prefix + letter.repeat(12) + suffix);
const alreadyShort = prefix + '...' + suffix;
const fallbackKeys = [
	prefix + 'A' + 'x'.repeat(100) + 'A' + suffix,
	prefix + 'B' + 'x'.repeat(100) + 'A' + suffix,
	prefix + 'A' + 'x'.repeat(100) + 'C' + suffix
];

function ruleMessages(keys) {
	return keys.flatMap((rule, rank) => Array.from({ length: 3 - rank }, () => packet(`[14.8] ${rule}:`)));
}

function uniqueLabels({ summary }) {
	assert.deepEqual(summary.top_rules.map(item => item.count), [3, 2, 1]);
	assert.equal(new Set(summary.top_rules.map(item => item.value)).size, 3);
	assert.ok(summary.top_rules.every(item => Buffer.byteLength(item.value) <= 64));
}

summaryCase('disambiguates labels sharing the same shortened prefix and suffix', ruleMessages(middleKeys), reply => {
	uniqueLabels(reply);
	assert.deepEqual(reply.summary.top_rules.map(item => item.value.match(/[ABC]+/)[0]),
		['A'.repeat(12), 'B'.repeat(12), 'C'.repeat(12)]);
});

summaryCase('disambiguates an existing short label from matching shortened labels',
	ruleMessages([alreadyShort, middleKeys[0], middleKeys[1]]), uniqueLabels);

summaryCase('adds ordinal suffixes when difference windows still collide', ruleMessages(fallbackKeys), reply => {
	uniqueLabels(reply);
	assert.deepEqual(reply.summary.top_rules.map(item => item.value.slice(-4)), [' [1]', ' [2]', ' [3]']);
});

const boundedTwo = 'A' + 'é'.repeat(31);
const boundedThree = 'B' + '界'.repeat(21);
const boundedFour = 'C' + '🔥'.repeat(15);
summaryCase('keeps complete UTF-8 code points when bounding the talker key', [
	packet('fw4: DROP', boundedTwo + '¢'),
	packet('fw4: DROP', boundedTwo + 'é'),
	packet('fw4: DROP', boundedThree + '界'),
	packet('fw4: DROP', boundedFour + '🔥')
], ({ summary }) => {
	assert.deepEqual(summary.top_talkers, counts([boundedTwo, 2], [boundedThree, 1], [boundedFour, 1]));
	assert.deepEqual(summary.top_talkers.map(item => Buffer.byteLength(item.value)), [63, 64, 61]);
	assert.ok(Buffer.byteLength(JSON.stringify(summary)) > 256);
});

summaryCase('orders tied multibyte talkers by C-locale bytes', [
	packet('fw4: DROP', '\uE000'),
	packet('fw4: DROP', '🔥'),
	packet('fw4: DROP', 'é')
], ({ summary }) => {
	assert.deepEqual(summary.top_talkers, counts(['é', 1], ['\uE000', 1], ['🔥', 1]));
});

summaryCase('uses the summary fallback when JSON-escaped talker bytes exceed the budget', [
	packet('fw4: DROP', '\u0001'.repeat(64)),
	packet('fw4: DROP', '\u0002'.repeat(64)),
	packet('fw4: DROP', '\u0003'.repeat(64))
], ({ log, summary }) => {
	assert.equal(log.length, 3);
	assert.deepEqual(summary, { scope: 'top of shown sample', truncated: true });
});

// Three 45-byte control strings expand to 810 bytes. The other fields and
// punctuation take 197 bytes in this fixed three-drop summary.
for (const extra of [17, 18]) {
	summaryCase(`applies the compact summary budget at ${1007 + extra} bytes`, [
		packet('fw4: DROP', '\u0001'.repeat(45) + 'x'.repeat(extra)),
		packet('fw4: DROP', '\u0002'.repeat(45)),
		packet('fw4: DROP', '\u0003'.repeat(45))
	], ({ summary }) => {
		if (extra === 17)
			assert.equal(Buffer.byteLength(JSON.stringify(summary)), 1024);
		else
			assert.deepEqual(summary, { scope: 'top of shown sample', truncated: true });
	});
}
