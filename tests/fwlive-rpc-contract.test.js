'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { execFileSync } = require('./lib/child-process-timeout');

const packageRoot = path.join(__dirname, '../openwrt-feed/luci-app-fwlive/root');
const argv = process.argv.slice(2);
const rulesWorker = argv[0] === '--rules-worker';
if (rulesWorker) {
	argv.shift();
	if (!argv.length)
		throw new Error('--rules-worker requires a command');
}
const [command, ...args] = argv.length
	? argv
	: ['/bin/sh', path.join(packageRoot, 'usr/libexec/rpcd/fwlive')];
const aclPath = path.join(packageRoot, 'usr/share/rpcd/acl.d/luci-app-fwlive.json');

function invoke(env, ...action) {
	const stdout = execFileSync(command, rulesWorker ? args : [...args, ...action], {
		encoding: 'utf8',
		env,
		input: '{}\n'
	});
	return { body: JSON.parse(stdout), bytes: Buffer.byteLength(stdout) };
}

function rules(t, { uci = '', uciStatus = 0, nft = '', nftStatus = 0 } = {}) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-rpc-contract-'));
	t.after(() => fs.rmSync(work, { recursive: true, force: true }));
	const uciFile = path.join(work, 'firewall.show');
	const nftFile = path.join(work, 'ruleset.nft');
	fs.writeFileSync(uciFile, uci);
	fs.writeFileSync(nftFile, nft);
	fs.writeFileSync(path.join(work, 'uci'), `#!/bin/sh
[ "$#" -eq 3 ] && [ "$1" = -q ] && [ "$2" = show ] && [ "$3" = firewall ] || exit 1
cat "$FWLIVE_RPC_TEST_UCI_SHOW"
exit "$FWLIVE_RPC_TEST_UCI_STATUS"
`, { mode: 0o755 });
	fs.writeFileSync(path.join(work, 'nft'), `#!/bin/sh
[ "$#" -eq 2 ] && [ "$1" = list ] && [ "$2" = ruleset ] || exit 1
cat "$FWLIVE_RPC_TEST_NFT_RULESET"
exit "$FWLIVE_RPC_TEST_NFT_STATUS"
`, { mode: 0o755 });

	return invoke({
		...process.env,
		LC_ALL: 'C',
		PATH: `${work}${path.delimiter}${process.env.PATH}`,
		FWLIVE_RPC_TEST_UCI_SHOW: uciFile,
		FWLIVE_RPC_TEST_UCI_STATUS: String(uciStatus),
		FWLIVE_RPC_TEST_NFT_RULESET: nftFile,
		FWLIVE_RPC_TEST_NFT_STATUS: String(nftStatus)
	}, 'call', 'rules');
}

function nftTable(...entries) {
	return ['table inet fw4 {', 'chain input {', ...entries, '}', '}', ''].join('\n');
}

function expectedRules(labels = {}, targets = {}, targetFolds = {}, extra = {}) {
	return { backend: 'nft', rules: labels, targets, target_folds: targetFolds, truncated: false, ...extra };
}

test('fwlive method signatures and package grants', { skip: rulesWorker }, () => {
	assert.deepEqual(invoke(process.env, 'list').body, {
		rules: {},
		poll: { addresses: [] },
		resolve: { addresses: [] },
		logging_status: {},
		enable_wan_logging: {},
		disable_wan_logging: {}
	});

	const { 'luci-app-fwlive': acl } = JSON.parse(fs.readFileSync(aclPath, 'utf8'));
	for (const [scope, methods] of [
		['read', ['rules', 'poll', 'resolve', 'logging_status']],
		['write', ['enable_wan_logging', 'disable_wan_logging']]
	]) {
		assert.deepEqual(Object.keys(acl[scope]), ['ubus']);
		assert.deepEqual(Object.keys(acl[scope].ubus), ['fwlive']);
		const actual = acl[scope].ubus.fwlive;
		assert.ok(Array.isArray(actual));
		assert.deepEqual([...actual].sort(), methods.sort());
	}
});

test('successful empty rules reply has three JSON objects', t => {
	assert.deepEqual(rules(t, { nft: nftTable() }).body, expectedRules());
});

test('UCI exact names and first eligible fw4 labels win, with explicit target folds', t => {
	const uci = `firewall.wan=zone
firewall.wan.name='wan'
firewall.ssh=rule
firewall.ssh.target='ACCEPT'
firewall.ssh.name='Allow_SSH'
firewall.@rule[0].name='Guest'
firewall.@rule[0].target='ACCEPT'
firewall.@rule[1].name='Guest'
firewall.@rule[1].target='DROP'
firewall.@rule[2].name='guest'
firewall.@rule[2].target='REJECT'
firewall.@rule[3].name='bad.name'
firewall.@rule[3].target='ACCEPT'
`;
	const nft = nftTable(
		'log prefix "Edge Drop: "',
		'log prefix "Edge Drop: " comment "!fw4: Drop_Edge"',
		'log prefix "Edge Drop: " comment "!fw4: Later"',
		'log prefix "allow-ssh" comment "!fw4: Other"',
		'log prefix "nft-only" comment "!fw4: invalid label"',
		'comment "!fw4: Label-Only"'
	);
	assert.deepEqual(rules(t, { uci, nft }).body, expectedRules({
		Allow_SSH: 'Allow_SSH',
		'allow-ssh': 'Allow_SSH',
		Guest: 'Guest',
		guest: 'guest',
		'Edge Drop': 'Drop_Edge',
		'edge-drop': 'Drop_Edge',
		'nft-only': 'nft only',
		'Label-Only': 'Label-Only',
		'label-only': 'Label-Only'
	}, {
		Allow_SSH: 'ACCEPT',
		'allow-ssh': 'ACCEPT',
		guest: 'REJECT'
	}, {
		'allow-ssh': true
	}));
});

test('failed nft dump keeps UCI and discards partial nft output', t => {
	const uci = "firewall.@rule[0].name='allow-ssh'\nfirewall.@rule[0].target='ACCEPT'\n";
	const nft = nftTable('log prefix "partial-dump"');
	assert.deepEqual(rules(t, { uci, nft, nftStatus: 1 }).body, expectedRules(
		{ 'allow-ssh': 'allow-ssh' },
		{ 'allow-ssh': 'ACCEPT' },
		{ 'allow-ssh': true },
		{ backend: 'unknown', error: 'no_backend' }
	));
});

test('rule keys stop at 512 even with fewer than 512 nft records', t => {
	const entries = Array.from({ length: 257 }, (_, i) =>
		`log prefix "Prefix_${i}" comment "!fw4: Rule-${i}"`);
	const labels = Object.fromEntries(Array.from({ length: 256 }, (_, i) => [
		[`Prefix_${i}`, `Rule-${i}`],
		[`prefix-${i}`, `Rule-${i}`]
	]).flat());
	assert.deepEqual(rules(t, { nft: nftTable(...entries) }).body, expectedRules(
		labels, {}, {}, { truncated: true }
	));
});

test('duplicate records alone trigger truncation after 512 nft records', t => {
	const duplicate = 'log prefix "same-prefix" comment "!fw4: First"';
	const entries = Array(512).fill(duplicate);
	const labels = { 'same-prefix': 'First' };
	assert.deepEqual(rules(t, { nft: nftTable(...entries) }).body, expectedRules(labels));
	assert.deepEqual(rules(t, { nft: nftTable(...entries, 'log prefix "too-late"') }).body,
		expectedRules(labels, {}, {}, { truncated: true }));
});

test('truncated UCI records suppress target evidence even on nft failure', t => {
	const uci = Array.from({ length: 513 }, (_, i) =>
		`firewall.@rule[${i}].name='allowed'\nfirewall.@rule[${i}].target='ACCEPT'\n`).join('');
	assert.deepEqual(rules(t, { uci, nftStatus: 1 }).body, expectedRules(
		{ allowed: 'allowed' }, {}, {}, { backend: 'unknown', truncated: true, error: 'no_backend' }
	));
});

test('rule byte cap counts the JSON reply in UTF-8 bytes', t => {
	const first = 'é'.repeat(16000);
	const second = 'ë'.repeat(16000);
	const { body, bytes } = rules(t, { nft: nftTable(`log prefix "${first}"`, `log prefix "${second}"`) });
	assert.ok(bytes <= 65536, `got ${bytes} bytes`);
	assert.deepEqual(body, expectedRules({ [first]: first }, {}, {}, { truncated: true }));
});

test('targets consume remaining bytes without setting label truncation', t => {
	const names = Array.from({ length: 25 }, (_, i) => 'a'.repeat(1100) + i);
	const uci = names.map((name, i) =>
		`firewall.@rule[${i}].name='${name}'\nfirewall.@rule[${i}].target='ACCEPT'\n`).join('');
	const { body, bytes } = rules(t, { uci, nft: nftTable('log prefix "nft-label"') });
	assert.ok(bytes <= 65536, `got ${bytes} bytes`);
	assert.equal(body.backend, 'nft');
	assert.equal(body.truncated, false);
	assert.equal(body.error, undefined);
	assert.deepEqual(body.rules, { ...Object.fromEntries(names.map(name => [name, name])), 'nft-label': 'nft label' });
	const retained = Object.keys(body.targets);
	assert.ok(retained.length > 0 && retained.length < names.length);
	assert.deepEqual(body.targets, Object.fromEntries(names.slice(0, retained.length).map(name => [name, 'ACCEPT'])));
	for (const [name, permitted] of Object.entries(body.target_folds)) {
		assert.equal(permitted, true);
		assert.equal(body.targets[name], 'ACCEPT');
	}
});

test('worker rejects an oversized nft line and keeps other sources', { skip: !rulesWorker }, t => {
	const uci = "firewall.@rule[0].name='allowed'\nfirewall.@rule[0].target='ACCEPT'\n";
	const nft = nftTable('log prefix "partial-dump"', 'a'.repeat(128 * 1024 + 1));
	assert.deepEqual(rules(t, { uci, nft }).body, expectedRules(
		{ allowed: 'allowed' }, { allowed: 'ACCEPT' }, { allowed: true },
		{ backend: 'unknown', error: 'ruleset_too_large' }
	));
});

test('worker discards UCI output from a failed command', { skip: !rulesWorker }, t => {
	const uci = "firewall.@rule[0].name='half-read'\nfirewall.@rule[0].target='DROP'\n";
	const nft = nftTable('log prefix "nft-only"');
	assert.deepEqual(rules(t, { uci, uciStatus: 1, nft }).body, expectedRules({ 'nft-only': 'nft only' }));
});

test('worker bounds total nft input as well as individual lines', { skip: !rulesWorker }, t => {
	const nft = nftTable('log prefix "partial-dump"', ('a'.repeat(1023) + '\n').repeat(4096));
	assert.deepEqual(rules(t, { nft }).body, expectedRules(
		{}, {}, {}, { backend: 'unknown', error: 'ruleset_too_large' }
	));
});
