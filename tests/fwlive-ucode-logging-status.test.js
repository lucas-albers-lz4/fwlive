'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { execFileSync } = require('./lib/child-process-timeout');
const { firewallBytes, deltaBytes } = require('./fixtures/fwlive-logging-status-large');

const [ucode = 'ucode', ...flags] = process.argv.slice(2);
const uci = process.env.FWLIVE_NATIVE_UCI;
assert.ok(path.isAbsolute(uci ?? ''), 'set FWLIVE_NATIVE_UCI to the absolute path of a native UCI CLI');
const driver = path.join(__dirname, 'fixtures/fwlive-ucode-logging-status-driver.uc');
const legacy = path.join(__dirname, '../openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh');

const procFixtures = {
	ipv4Log: ['FWLIVE_NF_LOG_IPV4_PATH', 'nf_log_ipv4\n'],
	ipv6Log: ['FWLIVE_NF_LOG_IPV6_PATH', 'nf_log_ipv6\n'],
	ipv6Addresses: ['FWLIVE_IPV6_AVAILABLE_PATH', '00000000000000000000000000000001 01 80 lo\n'],
	ipv4Tables: ['FWLIVE_IP_TABLES_NAMES_PATH', ''],
	ipv6Tables: ['FWLIVE_IP6_TABLES_NAMES_PATH', ''],
	meminfo: ['FWLIVE_MEMINFO_PATH', 'MemTotal:        262144 kB\nMemFree:      50000 kB\n'],
	cpuinfo: ['FWLIVE_CPUINFO_PATH', 'processor\t: 0\nprocessor\t: 1\n']
};

const base = {
	wan_zone: null,
	wan_zone_candidates: [],
	wan_log: false,
	wan_log_limit: null,
	nf_log_ipv4: true,
	nf_log_ipv6: true,
	ready: false,
	weak_device: false,
	blockers: [],
	warnings: []
};

function compare(t, fixture, partial, { compareShell = true } = {}) {
	// The libuci context can consult its default delta path even when given
	// an additional fixture savedir. Keep host firewall deltas out of the test.
	assert.throws(() => fs.lstatSync('/tmp/.uci/firewall'), { code: 'ENOENT' });
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-logging-status-'));
	t.after(() => fs.rmSync(work, { recursive: true, force: true }));
	const config = path.join(work, 'config');
	const savedir = path.join(work, 'savedir');
	const overrides = path.join(work, 'overrides');
	for (const directory of [config, savedir, overrides])
		fs.mkdirSync(directory);
	if (fixture.config != null)
		fs.writeFileSync(path.join(config, 'firewall'), fixture.config);
	if (fixture.override != null)
		fs.writeFileSync(path.join(overrides, 'firewall'), fixture.override);
	if (fixture.delta != null)
		fs.writeFileSync(path.join(savedir, 'firewall'), fixture.delta);

	const paths = {};
	const env = {
		...process.env,
		LC_ALL: 'C',
		FWLIVE_STATUS_TEST_UCI: uci,
		FWLIVE_STATUS_TEST_CONFIG: config,
		FWLIVE_STATUS_TEST_SAVEDIR: savedir,
		FWLIVE_STATUS_TEST_OVERRIDES: overrides
	};
	for (const [name, [variable, fallback]] of Object.entries(procFixtures)) {
		const file = path.join(work, name);
		const contents = Object.hasOwn(fixture.proc ?? {}, name) ? fixture.proc[name] : fallback;
		if (contents != null)
			fs.writeFileSync(file, contents);
		paths[name] = file;
		env[variable] = file;
	}

	const expected = { ...base, ...partial };
	if (compareShell) {
		const output = execFileSync('/bin/sh', ['-c', `
set -eu
uci() {
	"$FWLIVE_STATUS_TEST_UCI" -c "$FWLIVE_STATUS_TEST_CONFIG" -C "$FWLIVE_STATUS_TEST_OVERRIDES" \
		-t "$FWLIVE_STATUS_TEST_SAVEDIR" "$@"
}
. "$1"
. "$2"
build_logging_status_json
`, 'logging-status-shell', legacy, path.join(path.dirname(legacy), 'fwlive-logging-compat.sh')], { encoding: 'utf8', env });
		assert.deepEqual(JSON.parse(output), expected, 'feed shell');
	}
	const output = execFileSync(ucode, [...flags, driver], {
		encoding: 'utf8',
		env,
		input: JSON.stringify({ config, savedir, overrides, paths })
	});
	assert.deepEqual(JSON.parse(output), expected, 'native ucode status module');

	assert.deepEqual(fs.readdirSync(savedir), fixture.delta == null ? [] : ['firewall']);
	if (fixture.delta != null)
		assert.equal(fs.readFileSync(path.join(savedir, 'firewall'), 'utf8'), fixture.delta);
	if (fixture.config != null)
		assert.equal(fs.readFileSync(path.join(config, 'firewall'), 'utf8'), fixture.config);
	if (fixture.override != null)
		assert.equal(fs.readFileSync(path.join(overrides, 'firewall'), 'utf8'), fixture.override);
}

test('finds the first matching named or anonymous zone with the stock type index', t => {
	compare(t, { config: `
config defaults
	option input 'DROP'
config zone 'ordinary'
	option name 'lan'
	list network 'lan'
config zone
	option name 'internet'
	list network 'guest'
	list network 'wan6'
	option log '0003'
	option log_limit '10/second'
config zone 'another'
	option name 'wan'
	option log '0'
` }, {
		wan_zone: '@zone[1]',
		wan_zone_candidates: ['lan', 'internet'],
		wan_log: true,
		wan_log_limit: '10/second',
		ready: true
	});
});

test('unnamed and renamed zones use their effective names before testing network membership', t => {
	compare(t, { config: `
config zone
	option input 'REJECT'
config zone 'transit'
	option name "admin's edge"
	list network 'guest'
config zone 'wan'
	option log '2'
`, proc: { ipv6Addresses: null, ipv6Log: null, cpuinfo: 'processor : 0\n' } }, {
		wan_zone: 'wan',
		wan_zone_candidates: ['@zone[0]', "admin's edge", 'wan'],
		weak_device: true
	});
});

test('the fresh UCI cursor sees staged zone bindings and log bits with no writeback', t => {
	compare(t, {
		config: `
config zone 'uplink'
	option name 'transit'
	option network 'guest'
	option log '2'
`,
		delta: "firewall.uplink.network='wan'\nfirewall.uplink.log='3'\n"
	}, { wan_zone: 'uplink', wan_zone_candidates: ['transit'], wan_log: true, ready: true });
});

test('large real UCI package observes the saved delta', t => {
	compare(t, {
		config: firewallBytes(256 * 1024),
		delta: deltaBytes(16 * 1024)
	}, { wan_zone: 'uplink', wan_zone_candidates: ['lan', 'internet'], wan_log: true, ready: true });
});

function statusWorker(t, probes = {}) {
	assert.throws(() => fs.lstatSync('/var/run/uci/firewall'), { code: 'ENOENT' });
	assert.throws(() => fs.lstatSync('/tmp/.uci/firewall'), { code: 'ENOENT' });
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-status-worker-'));
	t.after(() => fs.rmSync(work, { recursive: true, force: true }));
	const config = path.join(work, 'config');
	const savedir = path.join(work, 'savedir');
	const overrides = path.join(work, 'overrides');
	for (const directory of [config, savedir, overrides])
		fs.mkdirSync(directory);
	const libexec = path.join(__dirname, '../openwrt-feed/luci-app-fwlive/root/usr/libexec');
	function substitute(source, original, replacement) {
		assert.equal(source.split(original).length, 2, `expected one occurrence of ${original}`);
		return source.replace(original, () => replacement);
	}
	let module = fs.readFileSync(path.join(libexec, 'fwlive-logging-status.uc'), 'utf8');
	for (const [original, replacement] of [
		['/etc/config/firewall', path.join(config, 'firewall')],
		['/var/run/uci/firewall', path.join(overrides, 'firewall')],
		['/tmp/.uci/firewall', path.join(savedir, 'firewall')]
	])
		module = substitute(module, `'${original}'`, JSON.stringify(replacement));
	// Keep readiness and warnings deterministic even on a host with no nf_log.
	for (const [name, [, fallback]] of Object.entries(procFixtures)) {
		const file = path.join(work, name);
		fs.writeFileSync(file, probes[name] ?? fallback);
		const field = module.match(new RegExp(name + ": '/proc/[^']+'"))[0];
		module = substitute(module, field, name + ': ' + JSON.stringify(file));
	}
	fs.writeFileSync(path.join(work, 'fwlive-logging-status.uc'), module);
	let worker = fs.readFileSync(path.join(libexec, 'fwlive-logging-status-worker.uc'), 'utf8');
	worker = substitute(worker, 'cursor()', `cursor(${[config, savedir, overrides].map(value => JSON.stringify(value)).join(', ')})`);
	const workerPath = path.join(work, 'fwlive-logging-status-worker.uc');
	fs.writeFileSync(workerPath, worker);
	function read() {
		const output = execFileSync(ucode, [...flags, workerPath], { encoding: 'utf8' });
		assert.ok(Buffer.byteLength(output) <= 65536);
		return JSON.parse(output);
	}
	function edit(...args) {
		return execFileSync(uci, ['-c', config, '-C', overrides, '-t', savedir, ...args], {
			encoding: 'utf8'
		});
	}
	return { read, edit, firewall: path.join(config, 'firewall'), delta: path.join(savedir, 'firewall') };
}

const unavailable = { ...base, blockers: ['wan_status_unavailable'] };

test('bounded status accepts 256 KiB with or without staged input and rejects one extra byte', t => {
	const worker = statusWorker(t);
	for (const delta of ['', deltaBytes(4096)]) {
		if (delta) fs.writeFileSync(worker.delta, delta);
		const firewall = firewallBytes(256 * 1024 - Buffer.byteLength(delta));
		fs.writeFileSync(worker.firewall, firewall);
		assert.deepEqual(worker.read(), {
			...base, wan_zone: 'uplink', wan_zone_candidates: ['lan', 'internet'],
			wan_log: !!delta, ready: !!delta
		});
		fs.appendFileSync(delta ? worker.delta : worker.firewall, '\n');
		assert.deepEqual(worker.read(), unavailable);
		assert.equal(fs.readFileSync(worker.firewall, 'utf8'), firewall + (delta ? '' : '\n'));
		if (delta) assert.equal(fs.readFileSync(worker.delta, 'utf8'), delta + '\n');
	}
});

test('unavailable input retains logger blockers, device diagnostics and legacy warnings', t => {
	const worker = statusWorker(t, {
		ipv4Log: 'NONE\n', ipv6Log: 'NONE\n', ipv4Tables: 'filter\n', cpuinfo: 'processor : 0\n'
	});
	fs.writeFileSync(worker.firewall, firewallBytes(256 * 1024 + 1));
	assert.deepEqual(worker.read(), {
		...base, nf_log_ipv4: false, nf_log_ipv6: false, weak_device: true,
		blockers: ['wan_status_unavailable', 'nf_log_ipv4_missing', 'nf_log_ipv6_missing'],
		warnings: ['legacy_iptables_detected']
	});
});

test('only a successful scan can diagnose a missing zone, including after recovery', t => {
	const worker = statusWorker(t);
	assert.deepEqual(worker.read(), unavailable);
	fs.writeFileSync(worker.firewall, "config zone 'bad\n");
	assert.deepEqual(worker.read(), unavailable);
	// Within the input cap, an oversized serialized reply also loses its zone evidence.
	fs.writeFileSync(worker.firewall, "config zone 'wan'\n option log_limit '" + 'x'.repeat(65536) + "'\n");
	assert.deepEqual(worker.read(), unavailable);
	fs.writeFileSync(worker.firewall, "config zone 'lan'\n");
	assert.deepEqual(worker.read(), { ...base, blockers: ['no_wan_zone'], wan_zone_candidates: ['lan'] });
});

test('UCI expansion after a commit cannot turn an enabled WAN into a missing zone', t => {
	const worker = statusWorker(t);
	const compact = "config zone 'wide'\n option name 'wan'\n option log '2'\n" +
		"config rule\noption src wan\noption target DROP\noption proto tcp\n".repeat(3800);
	const limit = 256 * 1024;
	fs.writeFileSync(worker.firewall, compact + '#' + 'x'.repeat(limit - compact.length - 2) + '\n');
	assert.equal(fs.statSync(worker.firewall).size, limit);
	assert.equal(worker.read().wan_zone, 'wide');
	worker.edit('set', 'firewall.wide.log=3');
	worker.edit('commit', 'firewall');
	const expanded = fs.readFileSync(worker.firewall);
	assert.ok(expanded.length > limit);
	assert.equal(worker.edit('get', 'firewall.wide.log').trim(), '3');
	assert.deepEqual(worker.read(), unavailable);
	assert.deepEqual(fs.readFileSync(worker.firewall), expanded);
});

test('native configuration overlay replaces the package before applying a delta', t => {
	compare(t, {
		config: "config zone 'base'\n\toption name 'wan'\n",
		override: firewallBytes(128 * 1024),
		delta: deltaBytes(4096)
	}, { wan_zone: 'uplink', wan_zone_candidates: ['lan', 'internet'], wan_log: true, ready: true });
});

test('both status readers preserve the eight-zone fallback for a multiline option', t => {
	const local = i => `config zone 'lan_${i}'\n\toption name 'lan_${i}'\n`;
	for (const count of [7, 8]) {
		const zones = Array.from({ length: count }, (_, i) => local(i)).join('');
		const config = zones + "config zone 'uplink'\n\toption name 'wan'\n\toption log '1'\n" +
			"config rule 'multiline'\n\toption name 'line one\nline two'\n";
		const expected = {
			wan_zone: 'uplink',
			wan_zone_candidates: [...Array.from({ length: count }, (_, i) => `lan_${i}`), 'wan'],
			wan_log: true,
			ready: true
		};
		compare(t, { config }, count === 7 ? expected : { blockers: ['wan_zone_limit_exceeded'] });
	}
});

test('a complete scan of nine local zones still reports a missing WAN', t => {
	const names = Array.from({ length: 9 }, (_, i) => `lan_${i}`);
	const config = names.map(name => `config zone '${name}'\n`).join('');
	compare(t, { config }, { blockers: ['no_wan_zone'], wan_zone_candidates: names });
});

test('only first-match CLI freshness triggers the eight-zone fallback for quoted network lists', t => {
	const otherZones = Array.from({ length: 7 }, (_, i) => `config zone 'lan_${i}'\n`).join('');
	const inventory = firstNetwork => "config zone 'edge'\n" + firstNetwork + otherZones +
		"config zone 'uplink'\n\toption name 'wan'\n\toption log '1'\n";
	for (const network of [
		"\tlist network 'a b'\n\tlist network 'wan'\n",
		"\tlist network 'wan guest'\n"
	]) {
		compare(t, { config: inventory(network) }, { blockers: ['wan_zone_limit_exceeded'] });
	}
	compare(t, { config: inventory("\tlist network 'a b'\n") }, {
		wan_zone: 'uplink',
		wan_zone_candidates: ['edge', ...Array.from({ length: 7 }, (_, i) => `lan_${i}`), 'wan'],
		wan_log: true,
		ready: true
	});
});

test('missing logger backends report independent ordered blockers and legacy-table warning', t => {
	compare(t, { config: null, proc: {
		ipv4Log: ' \t\fNoNe\v\r\n',
		ipv6Log: ' \n',
		ipv6Tables: 'filter\n',
		meminfo: 'MemTotal: 262143 kB\n'
	} }, {
		nf_log_ipv4: false,
		nf_log_ipv6: false,
		weak_device: true,
		blockers: ['no_wan_zone', 'nf_log_ipv4_missing', 'nf_log_ipv6_missing'],
		warnings: ['legacy_iptables_detected']
	});
});

test('invalid log masks are disabled without adding a blocker', t => {
	compare(t, { config: `
config zone
	option name 'wan'
	option log '40000000003'
	option log_limit ''
`, proc: { meminfo: 'MemTotal: unknown\n', ipv4Tables: 'filter\n' } }, {
		wan_zone: '@zone[0]',
		wan_zone_candidates: ['wan'],
		warnings: ['legacy_iptables_detected']
	});
});

test('oversized proc probes have bounded input and conservative readiness', t => {
	compare(t, { config: "config zone 'wan'\n\toption log '1'\n", proc: {
		ipv4Log: 'x'.repeat(257),
		ipv6Addresses: ' '.repeat(65537),
		ipv6Log: null,
		cpuinfo: 'processor : 0\n' + ' '.repeat(1024 * 1024)
	} }, {
		wan_zone: 'wan',
		wan_zone_candidates: ['wan'],
		wan_log: true,
		nf_log_ipv4: false,
		nf_log_ipv6: false,
		blockers: ['nf_log_ipv4_missing', 'nf_log_ipv6_missing']
	}, { compareShell: false });
});
