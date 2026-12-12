'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { execFileSync } = require('./lib/child-process-timeout');
const { CLASSIFY_SPEC, isFirewallEvent } = require('../core/fwlive-log');
const { emitAwkProgram } = require('../scripts/gen-shell-classifier');

const [ucode = 'ucode', ...flags] = process.argv.slice(2);
const busybox = process.env.FWLIVE_CLASSIFIER_BUSYBOX || 'busybox';
const fixtures = path.join(__dirname, 'fixtures');
const driver = path.join(fixtures, 'fwlive-ucode-classifier-driver.uc');
const env = { ...process.env, LC_ALL: 'C' };

function classify(messages, spec = CLASSIFY_SPEC) {
	return JSON.parse(execFileSync(ucode, [...flags, driver], {
		input: JSON.stringify({ spec, messages }),
		encoding: 'utf8',
		env
	}));
}

function awkClassify(messages) {
	const records = messages.map((msg, id) => JSON.stringify({ id, msg })).join('\n') + '\n';
	const fragment = execFileSync(busybox, ['awk', '-v', 'MODE=json', emitAwkProgram()], {
		input: records,
		encoding: 'utf8',
		env
	});
	const matches = new Set(JSON.parse('[' + fragment + ']').map(row => row.id));
	return messages.map((_, id) => matches.has(id));
}

function baselineParities(messages) {
	const awk = awkClassify(messages);
	const candidate = classify(messages);
	const js = messages.map(msg => isFirewallEvent({ msg }));
	assert.equal(candidate.length, messages.length);
	const baselineDifferences = [];
	for (const [i, msg] of messages.entries()) {
		assert.equal(candidate[i], awk[i], `decision ${i} ${JSON.stringify(msg)}`);
		if (js[i] !== awk[i])
			baselineDifferences.push({ msg, awk: awk[i], js: js[i] });
	}
	return baselineDifferences;
}

test('ucode, JavaScript and generated awk agree on the five logread corpora', () => {
	const names = ['2000', 'iptables', 'mixed', 'parser-kv', 'tcp-flags'];
	const messages = names.flatMap(name => {
		const data = JSON.parse(fs.readFileSync(path.join(fixtures, `logread-${name}.json`), 'utf8'));
		return data.log.map(row => row.msg);
	});
	assert.deepEqual(baselineParities(messages), []);
	console.log(`${messages.length} fixture messages`);
});

test('ucode follows the generated awk decision on mixed lexical edge cases', () => {
	const messages = [
		null, false, 42, {}, '', 'foo', 'DROP', 'nft: drop',
		'\u00a0dnsmasq: DROP IN=lo SRC=1 DST=2\u00a0',
		'\r\nFW4: DROP\r\n', 'nft X=some DROP\nnotice',
		'nft X=some\u00a0DROP', 'nft X=some\u2028DROP',
		'fooDROPIN=wan', 'wpad-dropIN=wan PROTO=TCP',
		'[  123.4] Edge Drop: SRC=1', '[  123.4] DROP Edge: SRC=1',
		'fw4: Allow-Ping: PROTO=TCP', 'ACCEPT PROTO=TCP',
		'log ntf tagX=DROP SRC=', 'x X=DROP SRC=', 'nft K=DROP',
		'prefix NOPROTO=TCP abcIN=eth0', 'prefix IN= SRC=',
		'log deny: PROTO=TCP', 'nft. firewall deny', 'ubusd-drop: SRC=x DST=y',
		'netifd: SRC=x DST=y', '(SRC=1)\tDST=2', 'kernel IN=é-REJECT'
	];
	assert.deepEqual(baselineParities(messages), [
		{ msg: 'nft X=some\u00a0DROP', awk: false, js: true },
		{ msg: 'nft X=some\u2028DROP', awk: false, js: true }
	]);
});

test('embedded NUL fails closed before the native regex boundary', () => {
	assert.deepEqual(classify(['nft DROP\0trailer', 'x\0SRC=1 DST=2']), [false, false]);
});

test('the classifier uses the supplied action vocabulary and decision tree', () => {
	const spec = { ...CLASSIFY_SPEC, actionWords: ['EXPERIMENT'], rules: [{ action: 'known' }] };
	assert.deepEqual(classify(['SRC=1 DST=2', 'EXPERIMENT', 'nft DROP', 'dnsmasq: EXPERIMENT'], spec),
		[false, true, false, false]);
});

test('prototype rule-hint lexer agrees with the generated shell lexer', () => {
	const source = fs.readFileSync(path.join(__dirname, '../experiments/ucode-rpcd/classifier.uc'), 'utf8');
	const token = source.match(/^const RULE_TOKEN = '([^']+)';$/m)?.[1];
	const keys = source.match(/^const RULE_KV = '([^']+)';$/m)?.[1];
	assert.ok(token && keys, 'prototype lexer atoms must be discoverable');
	assert.ok(emitAwkProgram().includes(`^${token}(:|[[:space:]]+)${keys}`),
		'lexer atoms drifted from the generator that reads core.parseRuleHint');
});
