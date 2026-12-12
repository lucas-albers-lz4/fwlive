'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { execFileSync } = require('./lib/child-process-timeout');

const [ucode = 'ucode', ...flags] = process.argv.slice(2);
const driver = path.join(__dirname, 'fixtures/fwlive-ucode-resolve-driver.uc');
const libexec = path.join(__dirname, '../openwrt-feed/luci-app-fwlive/root/usr/libexec');
const jshnPrefix = process.env.FWLIVE_JSHN_PREFIX || path.join(os.homedir(), '.cache/fwlive-jshn');
const jshn = path.join(jshnPrefix, '25.12');

function runWorker(fixture) {
	return JSON.parse(execFileSync(ucode, [...flags, driver], {
		input: JSON.stringify(fixture),
		encoding: 'utf8',
		env: { ...process.env, LC_ALL: 'C' }
	}));
}

function runShell(t, fixture) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-resolve-contract-'));
	t.after(() => fs.rmSync(work, { recursive: true, force: true }));
	const copy = path.join(work, 'libexec');
	const queries = path.join(work, 'queries');
	const state = path.join(work, 'state.json');
	const answers = path.join(work, 'answers');
	fs.cpSync(libexec, copy, { recursive: true });
	fs.mkdirSync(answers);
	fs.writeFileSync(queries, '');
	if (fixture.hot)
		fs.writeFileSync(state, '{"bucket":"hot"}\n');

	for (const [ip, text] of Object.entries(fixture.lookups)) {
		assert.match(ip, /^[0-9a-fA-F:.]+$/);
		fs.writeFileSync(path.join(answers, ip), text);
	}

	fs.writeFileSync(path.join(work, 'nslookup'), `#!/bin/sh
printf '%s\n' "$1" >> "$FWLIVE_RESOLVE_TEST_QUERIES"
case "$1" in
	''|*[!0-9a-fA-F:.]*) exit 1 ;;
esac
[ -f "$FWLIVE_RESOLVE_TEST_ANSWERS/$1" ] || exit 1
exec cat "$FWLIVE_RESOLVE_TEST_ANSWERS/$1"
`, { mode: 0o755 });

	// A lookup advances the fixture clock by a fixed amount. Keep the resolver
	// and its budget checks unchanged in the copied package.
	fs.appendFileSync(path.join(copy, 'fwlive-adaptive-cap.sh'), `
fwlive_adaptive_clock_cs() {
	count=$(wc -l <"$FWLIVE_RESOLVE_TEST_QUERIES")
	printf '%s\n' "$((count * FWLIVE_RESOLVE_TEST_LOOKUP_CS))"
}
`);

	const output = execFileSync('busybox', [
		'sh', '-c', 'nslookup() { /usr/bin/env nslookup "$@"; }; . "$0"',
		path.join(copy, 'rpcd/fwlive'), 'call', 'resolve'
	], {
		input: JSON.stringify(fixture.request),
		encoding: 'utf8',
		env: {
			...process.env,
			LC_ALL: 'C',
			PATH: [work, path.join(jshn, 'bin'), process.env.PATH].join(path.delimiter),
			FWLIVE_JSHN_SH: path.join(jshn, 'share/jshn.sh'),
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: state,
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'off'),
			FWLIVE_RESOLVE_TEST_QUERIES: queries,
			FWLIVE_RESOLVE_TEST_ANSWERS: answers,
			FWLIVE_RESOLVE_TEST_LOOKUP_CS: String(fixture.lookup_cs)
		}
	});
	const log = fs.readFileSync(queries, 'utf8').trimEnd();
	return { reply: JSON.parse(output), queries: log ? log.split('\n') : [] };
}

function fixture(request, overrides = {}) {
	return { request, resolver_available: true, hot: false, lookup_cs: 0, lookups: {}, ...overrides };
}

function parity(t, input, reply, queries = []) {
	const expected = { reply, queries };
	assert.deepEqual(runShell(t, input), expected, 'shipped shell');
	assert.deepEqual(runWorker(input), expected, 'ucode worker');
}

test('numeric IP validation and first-seen deduplication retain exact request tokens', t => {
	const longDecimal = `192.${'0'.repeat(100)}2.0.1`;
	const addresses = [
		'192.000.002.1', 7, null, 'dead.beef.cafe.baad', '::ffff:192.0.2.20',
		'192.0.2.1\nhostname', true, '2001:DB8::1', '2001:db8::1', '192.000.002.1',
		'2001::db8::1', '2001:db8:::1', '-192.0.2.1', '192.0.2.256',
		`192.${'9'.repeat(100)}.2.0`, '::ffff:192.0.2.256', 'fe80::1%eth0',
		'1:2:3:4:5:6::192.0.2.1', '1:2:3:4:5:6:192.0.2.1', '::', longDecimal, '192.0.2.2'
	];
	const queries = [
		'192.000.002.1', '::ffff:192.0.2.20', '2001:DB8::1', '2001:db8::1',
		'1:2:3:4:5:6:192.0.2.1', '::', longDecimal, '192.0.2.2'
	];
	const input = fixture({ addresses }, {
		lookups: {
			'192.000.002.1': '1.2.0.192.in-addr.arpa name = Host.Example.\n',
			'::ffff:192.0.2.20': 'Server: stub\nAddress 1: 192.0.2.53 resolver.example.\n\nAddress 1: 192.0.2.20 mapped.example.\n',
			'2001:DB8::1': 'Server: stub\nAddress 1: 192.0.2.53 resolver.example.\n'
		}
	});
	parity(t, input, {
		names: Object.fromEntries(queries.map((ip, i) => [ip, ['Host.Example', 'mapped.example'][i] ?? '']))
	}, queries);
});

test('worker rejects control bytes before lookup', () => {
	const addresses = ['192.0.2.2\0trailer', '192.0.2.2\t', '::1\r'];
	assert.deepEqual(runWorker(fixture({ addresses })), { reply: { names: {} }, queries: [] });
});

test('name parsing excludes resolver metadata and enforces the native byte limit', t => {
	const addresses = ['192.0.2.1', '192.0.2.2', '192.0.2.3', '192.0.2.4'];
	const longest = 'é'.repeat(126) + 'a';
	const input = fixture({ addresses }, {
		lookups: {
			'192.0.2.1': 'record domain name = ignored.\nrecord canonical name = ignored.\nname = actual.example. extra\n',
			'192.0.2.2': `name = ${longest}.\n`,
			'192.0.2.3': `name = ${longest}b.\n`,
			'192.0.2.4': 'Server: resolver\nAddress 1: 192.0.2.53 resolver.example.\n'
		}
	});
	parity(t, input, {
		names: { '192.0.2.1': 'actual.example', '192.0.2.2': longest, '192.0.2.3': '', '192.0.2.4': '' }
	}, addresses);
});

test('only additional eligible tokens after 32 unique lookups cause truncation', t => {
	const queries = Array.from({ length: 32 }, (_, i) => `192.0.2.${i + 1}`);
	const names = Object.fromEntries(queries.map(ip => [ip, '']));
	const addresses = [...queries, queries[0], 'bad'];
	parity(t, fixture({ addresses }), { names }, queries);
	parity(t, fixture({ addresses: [...addresses, '192.0.2.33'] }), { names, truncated: true }, queries);
});

test('five-second admission limit lets the in-flight lookup finish', t => {
	const addresses = ['192.0.2.1', '192.0.2.2', '192.0.2.3'];
	const lookups = { '192.0.2.1': 'name = first.\n', '192.0.2.2': 'name = second.\n' };
	const names = { '192.0.2.1': 'first', '192.0.2.2': 'second' };
	parity(t, fixture({ addresses }, { lookups, lookup_cs: 250 }), { names, truncated: true }, addresses.slice(0, 2));
	parity(t, fixture({ addresses: addresses.slice(0, 2) }, { lookups, lookup_cs: 251 }), { names }, addresses.slice(0, 2));
});

test('worker drops replies with oversized or binary resolver output', () => {
	const addresses = ['192.0.2.1', '192.0.2.2'];
	const lookups = {
		'192.0.2.1': 'name = early.example.\n' + 'x'.repeat(65536),
		'192.0.2.2': 'name = invalid.example.\0trailer\n'
	};
	assert.deepEqual(runWorker(fixture({ addresses }, { lookups })), {
		reply: { names: { '192.0.2.1': '', '192.0.2.2': '' } }, queries: addresses
	});
});

test('empty and invalid requests remain typed and hot state sheds before validation', t => {
	parity(t, fixture({}), { names: {} });
	parity(t, fixture(null), { names: {}, error: 'invalid_input' });
	parity(t, fixture(null, { hot: true }), { names: {}, disabled: 'load' });
	assert.deepEqual(runWorker(fixture(null, { hot: true, resolver_available: false })),
		{ reply: { names: {}, error: 'no_resolver' }, queries: [] });
});

test('token bounds apply to the whole request before deduplication or lookup', () => {
	const address = '0'.repeat(119) + '127.0.0.1';
	const addresses = Array(128).fill(address);
	assert.deepEqual(runWorker(fixture({ addresses })), {
		reply: { names: { [address]: '' } }, queries: [address]
	});
	for (const invalid of [[...addresses, address], ['::1', '0' + address]])
		assert.deepEqual(runWorker(fixture({ addresses: invalid })), {
			reply: { names: {}, error: 'invalid_input' }, queries: []
		});
});

test('lookup timeout shrinks to remaining budget', () => {
	const addresses = ['::1', '::2', '::3', '::4'];
	const result = runWorker(fixture({ addresses }, { lookup_cs: 245, deadlines: [1000, 1000, 100] }));
	assert.deepEqual(result.queries, addresses.slice(0, 3));
	assert.equal(result.reply.truncated, true);
});

test('reply budget accounts for escaped bytes and preserves a prefix of complete entries', () => {
	const addresses = Array.from({ length: 32 }, (_, i) => '192.0.2.' + (i + 1));
	const name = '"'.repeat(253);
	const lookups = Object.fromEntries(addresses.map(ip => [ip, 'name = ' + name]));
	const { reply, queries } = runWorker(fixture({ addresses }, { lookups }));
	assert.equal(reply.truncated, true);
	assert.equal(Object.keys(reply.names).length, 31);
	assert.deepEqual(Object.keys(reply.names), queries.slice(0, -1));
	assert.ok(Object.values(reply.names).every(value => value === name));
	assert.ok(Buffer.byteLength(JSON.stringify(reply)) < 16384);
});

test('bounded stdin accepts 16 KiB and rejects trailing excess or NUL before decoding', t => {
	const cli = path.join(__dirname, '../experiments/ucode-rpcd/resolve-stdin.uc');
	const invoke = input => JSON.parse(execFileSync(ucode, [...flags, cli], { input, encoding: 'utf8' }));
	const raw = '{}'.padEnd(16384);
	const result = invoke(raw);
	if (result.error === 'no_resolver')
		return t.skip('optional resolv module unavailable');
	assert.deepEqual(result, { names: {} });
	for (const bad of [raw + ' ', '{}\0', '{'])
		assert.deepEqual(invoke(bad), { names: {}, error: 'invalid_input' });
});
