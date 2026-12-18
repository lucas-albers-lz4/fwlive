#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const child = require('./lib/child-process-timeout');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const ROOT = path.join(__dirname, '..');
const RPCD = path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive');
const LOGGING_SH = path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh');
const ACL = path.join(
	ROOT,
	'openwrt-feed/luci-app-fwlive/root/usr/share/rpcd/acl.d/luci-app-fwlive.json'
);
const LOGGING_TEST = path.join(ROOT, 'tests/fwlive-logging.test.sh');

// These host cases exercise the poll pipeline after authorization. The
// installed session smoke separately exercises the real authorization code.
const pollFixture = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-poll-auth-'));
process.on('exit', () => fs.rmSync(pollFixture, { recursive: true, force: true }));
fs.writeFileSync(path.join(pollFixture, 'ucode'), '#!/bin/sh\nexec /bin/cat\n', { mode: 0o755 });

function withAuthorizedPoll(subprocess, file, args, options = {}) {
	const method = args.indexOf('call') + 1;
	if (method === 0 || args[method] !== 'poll')
		return subprocess(file, args, options);
	const env = options.env || process.env;
	return subprocess(file, args.slice(0, method + 1), {
		...options,
		input: options.input ?? args[method + 1],
		env: { ...env, PATH: pollFixture + path.delimiter + (env.PATH || '') }
	});
}

const execFileSync = withAuthorizedPoll.bind(null, child.execFileSync);
const spawnSync = withAuthorizedPoll.bind(null, child.spawnSync);

function testPollAuthorizationFailure() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-poll-denied-'));
	try {
		const marker = path.join(work, 'log-read');
		fs.writeFileSync(path.join(work, 'ubus'),
			'#!/bin/sh\ntouch "$POLL_TEST_MARKER"\nexit 1\n', { mode: 0o755 });
		for (const [status, error] of [[2, 'poll_access_denied'], [1, 'poll_auth_unavailable'], [127, 'poll_auth_unavailable']]) {
			fs.writeFileSync(path.join(work, 'ucode'),
				'#!/bin/sh\ncase "$*" in *0123456789abcdef0123456789abcdef*) exit 90;; esac\nexit ' + status + '\n',
				{ mode: 0o755 });
			const rc = child.spawnSync('/bin/dash', [RPCD, 'call', 'poll'], {
				encoding: 'utf8',
				input: '{"ubus_rpc_session":"0123456789abcdef0123456789abcdef"}',
				env: { ...process.env, PATH: work + ':/usr/bin:/bin', POLL_TEST_MARKER: marker }
			});
			assert.ifError(rc.error);
			assert.equal(rc.status, 0, rc.stderr);
			assert.deepEqual(JSON.parse(rc.stdout), { log: [], error });
			assert.equal(fs.existsSync(marker), false, 'authorization failures must not read the log');
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testFilterErrorWhitelistMatchesFilter() {
	const filter = fs.readFileSync(path.join(ROOT,
		'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-log-filter.sh'), 'utf8');
	const rpcd = fs.readFileSync(RPCD, 'utf8');
	const bodies = [...filter.matchAll(/\{"log":\[\],"error":"[a-z_]+"\}/g)]
		.map((match) => match[0]);
	assert.ok(bodies.length > 0, 'filter error bodies must be discoverable');
	assertFilterErrorWhitelist(rpcd, new Set(bodies));

	const filterFailed = '{"log":[],"error":"filter_failed"}';
	const filterFailedArm = "\t\t\t'" + filterFailed + "'|\\\n";
	const omitted = rpcd.replace(filterFailedArm, '');
	assert.notEqual(omitted, rpcd, 'negative fixture must remove filter_failed from the whitelist arm');
	assert.throws(
		() => assertFilterErrorWhitelist(omitted, [filterFailed]),
		/filter_failed/,
		'gate must reject a missing whitelist arm even while the fallback still names filter_failed'
	);

	const staleBody = '{"log":[],"error":"stale_filter_error"}';
	const expanded = rpcd.replace(filterFailedArm,
		"\t\t\t'" + staleBody + "'|\\\n" + filterFailedArm);
	assert.notEqual(expanded, rpcd, 'negative fixture must find the first rpcd whitelist arm');
	assert.throws(
		() => assertFilterErrorWhitelist(expanded, new Set(bodies)),
		/stale_filter_error/,
		'gate must reject an rpcd whitelist body not produced by the shipped filter'
	);

	const wildcard = rpcd.replace(filterFailedArm, '\t\t\t*|\\\n' + filterFailedArm);
	assert.notEqual(wildcard, rpcd, 'negative fixture must find the first rpcd whitelist arm');
	assert.throws(
		() => assertFilterErrorWhitelist(wildcard, new Set(bodies)),
		/unsupported case pattern/,
		'gate must reject an unparsed wildcard that accepts extra filter output'
	);
}

function assertFilterErrorWhitelist(source, bodies) {
	const match = source.match(
		/if ! out=\$\(printf '%s' "\$raw" \| "\$FILTER_SH" \/tmp\); then[\s\S]*?case "\$out" in([\s\S]*?)\n[ \t]*\*\)/
	);
	assert.ok(match, 'rpcd poll filter-error whitelist arm must be discoverable');
	const filterBodies = new Set(bodies);
	const armLines = match[1].trim().split('\n').map((line) => line.trim());
	assert.equal(armLines.at(-1), ';;', 'rpcd whitelist arm must end after its patterns');
	const patternLines = armLines.slice(0, -1);
	const whitelistBodies = new Set();
	for (const [index, line] of patternLines.entries()) {
		const finalPattern = index === patternLines.length - 1;
		const parsed = line.match(finalPattern
			? /^'(\{"log":\[\],"error":"[a-z_]+"\})'\)$/
			: /^'(\{"log":\[\],"error":"[a-z_]+"\})'\|\\$/);
		assert.ok(parsed, 'rpcd whitelist contains an unsupported case pattern: ' + line);
		whitelistBodies.add(parsed[1]);
	}
	for (const body of bodies)
		assert.ok(whitelistBodies.has(body), 'rpcd filter whitelist must preserve ' + body);
	for (const body of whitelistBodies)
		assert.ok(filterBodies.has(body), 'rpcd whitelist must not accept an unproduced filter body: ' + body);
}

const acl = JSON.parse(fs.readFileSync(ACL, 'utf8'));
const readUbus = acl['luci-app-fwlive']?.read?.ubus || {};
if (Object.prototype.hasOwnProperty.call(readUbus, 'log')) {
	console.error('ACL must not grant ubus log.* (poll uses root log.read inside rpcd)');
	process.exit(1);
}
if (!Array.isArray(readUbus.fwlive) || !readUbus.fwlive.includes('poll')) {
	console.error('ACL must grant fwlive.poll for Luci sessions');
	process.exit(1);
}

function shellQuote(value) {
	return "'" + value.replaceAll("'", "'\"'\"'") + "'";
}

function assertSelftestResult(result) {
	assert.ifError(result.error);
	assert.equal(result.status, 0, `rpcd selftest failed: ${result.stderr || result.stdout}`);
	const output = `${result.stdout || ''}\n${result.stderr || ''}`;
	assert.doesNotMatch(output, /skip:/, 'rpcd selftest must execute with matched jshn');
	return output;
}

function resolveMatchedJshnPair(prefix, release) {
	prefix = prefix || process.env.FWLIVE_JSHN_PREFIX || path.join(os.homedir(), '.cache/fwlive-jshn');
	release = release || process.env.FWLIVE_JSHN_RELEASE || '24.10';
	assert.match(release, /^(23\.05|24\.10|25\.12)$/, 'unsupported FWLIVE_JSHN_RELEASE');

	const pair = path.join(prefix, release);
	const jshn = path.join(pair, 'bin', 'jshn');
	const jshnSh = path.join(pair, 'share', 'jshn.sh');
	const jshnStat = fs.existsSync(jshn) && fs.statSync(jshn);
	assert.ok(jshnStat && jshnStat.isFile(), `matched jshn binary missing: ${jshn}`);
	assert.ok((jshnStat.mode & 0o111) !== 0, `matched jshn binary is not executable: ${jshn}`);
	const jshnShStat = fs.existsSync(jshnSh) && fs.statSync(jshnSh);
	assert.ok(jshnShStat && jshnShStat.isFile(), `matched jshn shell library missing: ${jshnSh}`);
	return { prefix, release, pair, jshn, jshnSh };
}

function runMatchedRpcdSelftest(prefix, release = process.env.FWLIVE_JSHN_RELEASE || '24.10') {
	const busybox = 'busybox';
	const { jshn, jshnSh } = resolveMatchedJshnPair(prefix, release);

	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-rpcd-selftest-'));
	try {
		const libexec = path.join(work, 'libexec');
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const plugin = path.join(libexec, 'rpcd', 'fwlive');
		fs.chmodSync(plugin, 0o755);
		const env = {
			...process.env,
			PATH: `${path.dirname(jshn)}:${process.env.PATH || ''}`,
			FWLIVE_JSHN_SH: jshnSh,
			// The privileged CLI selftest must use checked /tmp rather than a
			// caller-selected path. A nonexistent TMPDIR makes reliance fail.
			TMPDIR: path.join(work, 'must-not-be-created'),
		};
		const resolved = execFileSync(busybox, ['sh', '-c', 'command -v jshn'], {
			encoding: 'utf8',
			env,
		}).trim();
		assert.equal(fs.realpathSync(resolved), fs.realpathSync(jshn), 'selected jshn must win PATH resolution');
		return assertSelftestResult(
			spawnSync(busybox, ['sh', plugin, '__selftest'], { encoding: 'utf8', env })
		);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testSelftestHarnessBoundaries() {
	assert.throws(
		() => resolveMatchedJshnPair('/nonexistent-dir', '24.10'),
		/matched jshn binary missing/,
		'missing prefix must diagnose, not leak cpSync ENOENT'
	);
	assert.throws(
		() => resolveMatchedJshnPair(undefined, '99.99'),
		/unsupported FWLIVE_JSHN_RELEASE/,
		'unsupported release must diagnose before copy'
	);

	const { release, pair: sourcePair } = resolveMatchedJshnPair();
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-rpcd-harness-'));
	try {
		const spacedPrefix = path.join(work, "prefix with spaces $& $$ 'quote'");
		fs.mkdirSync(spacedPrefix, { recursive: true });
		fs.cpSync(sourcePair, path.join(spacedPrefix, release), { recursive: true });
		assert.doesNotThrow(
			() => runMatchedRpcdSelftest(spacedPrefix, release),
			'jshn prefixes containing spaces must be supported'
		);

		const skip = path.join(work, 'skip-selftest');
		fs.writeFileSync(skip, '#!/bin/sh\nprintf "skip: fake\\n" >&2\nexit 0\n', { mode: 0o755 });
		fs.chmodSync(skip, 0o755);
		assert.throws(
			() => assertSelftestResult(spawnSync(skip, [], { encoding: 'utf8' })),
			/must execute/,
			'stderr-only skip must fail the harness'
		);

		const badPrefix = path.join(work, 'bad-prefix');
		const badPair = path.join(badPrefix, release);
		fs.mkdirSync(path.join(badPair, 'bin'), { recursive: true });
		fs.mkdirSync(path.join(badPair, 'share'), { recursive: true });
		fs.copyFileSync(path.join(sourcePair, 'share', 'jshn.sh'), path.join(badPair, 'share', 'jshn.sh'));
		const badJshn = path.join(badPair, 'bin', 'jshn');
		fs.writeFileSync(badJshn, '#!/bin/sh\nexit 0\n', { mode: 0o644 });
		const fallbackBin = path.join(work, 'fallback-bin');
		fs.mkdirSync(fallbackBin);
		fs.writeFileSync(path.join(fallbackBin, 'jshn'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
		const oldPath = process.env.PATH;
		process.env.PATH = `${fallbackBin}:${oldPath || ''}`;
		try {
			assert.throws(
				() => runMatchedRpcdSelftest(badPrefix, release),
				/not executable/,
				'non-executable selected jshn must fail even with another jshn on PATH'
			);
		} finally {
			process.env.PATH = oldPath;
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

testSelftestHarnessBoundaries();
const out = runMatchedRpcdSelftest();
console.log('fwlive rpcd security: ' + out.trim());

if (process.env.FWLIVE_LOGGING_VIA_RUNNER !== '1') {
	// This runs the entire logging suite, which can exceed the child helper's
	// 30-second cap for individual commands even on a passing run.
	require('node:child_process').execFileSync('bash', [LOGGING_TEST], {
		stdio: 'inherit',
		shell: false,
		timeout: 120_000,
		killSignal: 'SIGKILL'
	});
}

// --- #303 fail-closed structured error contract (host) ---
//
// Every rpcd method's fail-closed path must emit a non-empty `error` field,
// never a silent empty success shape. These tests drive the production rpcd
// script with stubbed PATH entries to force each failure, then assert the
// reply carries `error`. Logging_status is the intentional exception: it
// signals state via blockers/warnings + ready (pinned as full-shape below).

function makeStub(dir, name, content) {
	const p = path.join(dir, name);
	fs.writeFileSync(p, content, { mode: 0o755 });
}

function makePassthrough(dir, name, real) {
	makeStub(dir, name, `#!/bin/sh\nexec ${real} "$@"\n`);
}

// Host BusyBox standalone applets can bypass PATH. Override only when a
// test supplies an nslookup fixture; production invokes nslookup directly.
function busyboxRpcdArgs(rpcdPath, args, opts) {
	const firstPath = (opts?.env?.PATH || '').split(path.delimiter)[0];
	if (firstPath && fs.existsSync(path.join(firstPath, 'nslookup'))) {
		return ['sh', '-eu', '-c', 'nslookup() { /usr/bin/env nslookup "$@"; }; . "$0"', rpcdPath, ...args];
	}
	return ['sh', '-eu', rpcdPath, ...args];
}

function runCall(args, opts) {
	for (const p of ['/bin/dash', '/usr/bin/dash', 'dash']) {
		try {
			return execFileSync(p, [RPCD, ...args], opts);
		} catch (e) {
			if (e.code !== 'ENOENT') throw e;
		}
	}
	throw new Error('dash not found for runCall');
}

function shellFunctionBody(src, name) {
	const marker = new RegExp('^' + name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\(\\) \\{', 'm');
	const start = src.search(marker);
	assert.ok(start >= 0, name + '() must be defined');
	const lines = src.slice(start).split('\n');
	const body = [];
	for (const line of lines) {
		body.push(line);
		if (line === '}')
			break;
	}
	assert.equal(body[body.length - 1], '}', name + '() must close at column 0');
	return body.join('\n');
}

function assertStructuredError(res, method) {
	assert.equal(
		typeof res.error,
		'string',
		`[${method}] reply must carry an error field, got: ${JSON.stringify(res)}`
	);
	assert.ok(res.error.length > 0, `[${method}] error must be non-empty`);
}

function testAclMethodParity() {
	const listed = JSON.parse(execFileSync('sh', [RPCD, 'list'], { encoding: 'utf8' }));
	const methods = Object.keys(listed).sort();
	const read = [...(readUbus.fwlive || [])].sort();
	const write = [...(acl['luci-app-fwlive']?.write?.ubus?.fwlive || [])].sort();
	const granted = read.concat(write).sort();

	assert.equal(new Set(read).size, read.length, 'read ACL must not duplicate methods');
	assert.equal(new Set(write).size, write.length, 'write ACL must not duplicate methods');
	assert.deepEqual(
		read.filter(function (method) {
			return write.includes(method);
		}),
		[],
		'read and write ACL scopes must remain separate'
	);
	assert.deepEqual(
		read,
		['logging_status', 'poll', 'resolve', 'rules'],
		'read ACL must own exactly the read methods'
	);
	assert.deepEqual(
		write,
		['disable_wan_logging', 'enable_wan_logging'],
		'write ACL must own exactly the write methods'
	);
	assert.deepEqual(granted, methods, 'ACL methods must match the rpcd method list');
}

function testUnknownMethod() {
	let failed = false;
	let raw = '';
	try {
		execFileSync('sh', [RPCD, 'call', 'no_such_method_303'], {
			encoding: 'utf8',
			stdio: ['ignore', 'pipe', 'pipe']
		});
	} catch (e) {
		failed = e.status !== 0;
		raw = String(e.stdout || '');
	}
	assert.equal(failed, true, 'unknown method must exit non-zero');
	assertStructuredError(JSON.parse(raw), 'unknown-method');
}

function testRulesNoBackend() {
	// nft fails, so detection yields unknown. There is no iptables-save
	// fallback (#378 Phase 2). Keep host timeout/mktemp on PATH so the
	// single dump runs (nft stub exit 1), not a mktemp skip.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-nobe-'));
	try {
		makePassthrough(stubDir, 'dirname', '/usr/bin/dirname');
		makePassthrough(stubDir, 'sed', '/usr/bin/sed');
		makeStub(stubDir, 'nft', '#!/bin/sh\nexit 1\n');
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:/usr/bin:/bin` };
		const raw = runCall(['call', 'rules'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(res.backend, 'unknown');
		assertStructuredError(res, 'rules/no_backend');
		assert.equal(res.error, 'no_backend');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testRulesNftAbsent() {
	// command -v nft fails when the binary is missing, not only when it
	// exits non-zero. Same unknown/no_backend contract as a failed nft.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-nonft-'));
	try {
		makePassthrough(stubDir, 'dirname', '/usr/bin/dirname');
		makePassthrough(stubDir, 'sed', '/usr/bin/sed');
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: stubDir };
		const raw = runCall(['call', 'rules'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(res.backend, 'unknown');
		assertStructuredError(res, 'rules/nft_absent');
		assert.equal(res.error, 'no_backend');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testRemovedRulesmapIptablesCli() {
	let failed = false;
	let raw = '';
	try {
		execFileSync('sh', [RPCD, '__rulesmap_iptables'], {
			encoding: 'utf8',
			stdio: ['ignore', 'pipe', 'pipe']
		});
	} catch (e) {
		failed = e.status !== 0;
		raw = String(e.stdout || '');
	}
	assert.equal(failed, true, 'removed __rulesmap_iptables must exit non-zero');
	assert.equal(raw.trim(), '', 'removed CLI hook must not emit a rules map');
}

function testRulesNftDumpFailure() {
	// Single dump: nft list ruleset fails. Must surface an error, not a
	// silent empty map. Failed dump is not nft (unknown/no_backend).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-nftf-'));
	try {
		makeStub(
			stubDir,
			'nft',
			`#!/bin/sh
printf '%s\\n' "nft $*" >> "${stubDir}/nft.log"
exit 1
`
		);
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:/usr/bin:/bin` };
		const raw = runCall(['call', 'rules'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(res.backend, 'unknown');
		assertStructuredError(res, 'rules/no_backend');
		assert.equal(res.error, 'no_backend');
		assert.deepEqual(
			fs.readFileSync(path.join(stubDir, 'nft.log'), 'utf8').trim().split('\n'),
			['nft list ruleset'],
			'failed rules dump must invoke nft list ruleset once'
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testRulesNftListRulesetOnce() {
	// #492: detect used to dump to /dev/null, then enrich dumped again.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-492-nft-once-'));
	try {
		makeStub(
			stubDir,
			'nft',
			`#!/bin/sh
printf '%s\\n' "nft $*" >> "${stubDir}/nft.log"
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
	cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "once-prefix" comment "!fw4: Once-Rule"
	}
}
EOF
	exit 0
fi
exit 1
`
		);
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:/usr/bin:/bin` };
		const raw = runCall(['call', 'rules'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(res.backend, 'nft');
		assert.equal(res.rules['once-prefix'], 'Once-Rule');
		assert.equal(res.error, undefined);
		assert.deepEqual(
			fs.readFileSync(path.join(stubDir, 'nft.log'), 'utf8').trim().split('\n'),
			['nft list ruleset'],
			'one rules call must invoke nft list ruleset once, not twice'
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testRulesNftParseNoPerLineSed() {
	// #504: map_from_nft_stream must not fork echo|sed per dump line.
	const src = fs.readFileSync(RPCD, 'utf8');
	const body = shellFunctionBody(src, 'map_from_nft_stream');
	assert.doesNotMatch(
		body,
		/echo\s+"\$line"\s+\|\s+sed/,
		'map_from_nft_stream must not fork echo|sed per line'
	);
	/* The one awk pass must live in nft_dump_fields. */
	shellFunctionBody(src, 'nft_dump_fields');
}

function testNftDumpFieldsTsvEscapeNoGsub() {
	const body = shellFunctionBody(fs.readFileSync(RPCD, 'utf8'), 'nft_dump_fields');
	assert.match(body, /function tsv_escape\(/, 'TSV encode must walk bytes');
	assert.doesNotMatch(body, /gsub\(/, 'BusyBox awk ≥1.37 gsub cannot encode TSV backslash or tab');
}

function testRulesOverflowStopsWithoutSecondDumpPass() {
	// #504: overflow sets truncated=true from one dump; sed must not scale
	// with dump lines (old path: 2 seds x lines x 2 passes).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-504-overflow-'));
	const dumpLines = 600;
	const rules = [];
	for (let i = 0; i < dumpLines; i++)
		rules.push(`\t\tlog prefix "pfx-${i}"`);
	try {
		makeStub(
			stubDir,
			'nft',
			`#!/bin/sh
printf '%s\\n' "nft $*" >> "${stubDir}/nft.log"
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
${rules.join('\n')}
	}
}
EOF
	exit 0
fi
exit 1
`
		);
		makeStub(
			stubDir,
			'sed',
			`#!/bin/sh
echo sed >> "${stubDir}/sed.log"
exec /usr/bin/sed "$@"
`
		);
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:/usr/bin:/bin` };
		const raw = runCall(['call', 'rules'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(res.backend, 'nft');
		assert.equal(res.truncated, true);
		assert.equal(res.error, undefined);
		const keys = Object.keys(res.rules || {});
		assert.ok(keys.length <= 512, `keys ${keys.length} must be <= 512`);
		assert.deepEqual(
			fs.readFileSync(path.join(stubDir, 'nft.log'), 'utf8').trim().split('\n'),
			['nft list ruleset'],
			'overflow must not dump nft ruleset a second time'
		);
		const sedLog = fs.existsSync(path.join(stubDir, 'sed.log'))
			? fs.readFileSync(path.join(stubDir, 'sed.log'), 'utf8')
			: '';
		const sedCalls = sedLog.split('\n').filter(Boolean).length;
		assert.ok(
			sedCalls < dumpLines,
			`one rules call must not invoke sed per dump line (got ${sedCalls} for ${dumpLines} lines)`
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testRulesNoIptablesFallback() {
	// nft fails; iptables-save / ip6tables-save on PATH must not become the
	// rules backend or be invoked (#378 Phase 2).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-nobe-ipt-'));
	try {
		makeStub(stubDir, 'nft', '#!/bin/sh\nexit 1\n');
		makeStub(
			stubDir,
			'iptables-save',
			`#!/bin/sh
echo called >> "${stubDir}/ipt-called"
exit 1
`
		);
		makeStub(
			stubDir,
			'ip6tables-save',
			`#!/bin/sh
echo called >> "${stubDir}/ip6-called"
exit 1
`
		);
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:/usr/bin:/bin` };
		const raw = runCall(['call', 'rules'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(res.backend, 'unknown');
		assertStructuredError(res, 'rules/no_backend');
		assert.equal(res.error, 'no_backend');
		assert.equal(
			fs.existsSync(path.join(stubDir, 'ipt-called')),
			false,
			'iptables-save must not run'
		);
		assert.equal(
			fs.existsSync(path.join(stubDir, 'ip6-called')),
			false,
			'ip6tables-save must not run'
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testPollUbusFailure() {
	// Dead logd must surface log_read_failed, not an empty table that looks
	// like "no firewall events". The ubus invocation timeout is passed as argv;
	// this stub checks plumbing, not the native ubus timeout mechanism. The
	// reply bypasses the filter, so this is deterministic with or without
	// jsonfilter on PATH.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-poll-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-adapt-'));
	const argsFile = path.join(stubDir, 'ubus-args');
	try {
		makeStub(stubDir, 'ubus', `#!/bin/sh
printf '%s\\n' "$@" > ${shellQuote(argsFile)}
exit "\${FWLIVE_TEST_UBUS_RC:-1}"
`);
		const env = {
			...process.env,
			PATH: `${stubDir}:/usr/bin:/bin`,
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'state.json'),
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
		};
		const raw = runCall(['call', 'poll', '{"addresses":["50"]}'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.ok(Array.isArray(res.log), 'poll failure must keep the log shape');
		assertStructuredError(res, 'poll/log_read_failed');
		assert.equal(res.error, 'log_read_failed');
		const logdStatus3 = JSON.parse(runCall(['call', 'poll', '{"addresses":["50"]}'], {
			encoding: 'utf8',
			env: { ...env, FWLIVE_TEST_UBUS_RC: '3' }
		}));
		assert.deepEqual(logdStatus3, res, 'direct logd status 3 is a read error');
		assert.equal(res.adaptive, 1, 'Layer 1 adaptive reply field');
		assert.equal(
			res.messages_received,
			0,
			'failed log.read must keep the messages_received fallback at 0'
		);
		assert.deepEqual(fs.readFileSync(argsFile, 'utf8').trim().split('\n'), [
			'-t', '5', 'call', 'log', 'read', '{"lines":50,"stream":false}'
		], 'poll must pass the native invocation timeout before the ubus command');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testLegacyFileByteLimitStatus() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-file-limit-rpcd-'));
	const libexec = path.join(work, 'libexec');
	try {
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const plugin = path.join(libexec, 'rpcd', 'fwlive');
		const source = fs.readFileSync(plugin, 'utf8');
		assert.match(source, /^LEGACY_POLL_SERIES=$/m);
		fs.writeFileSync(plugin, source.replace(/^LEGACY_POLL_SERIES=$/m, 'LEGACY_POLL_SERIES=24.10'));
		const fileSnapshot = { id: '8:1:9007199254740992', size: '9007199254740993' };
		const raw = '{"file_snapshot":' + JSON.stringify(fileSnapshot) +
			',\n"log":[{"msg":"file row"}]}';
		makeStub(work, 'ucode', [
			'#!/bin/sh',
			'cat >/dev/null',
			'if [ "$2" = -e ]; then',
			"	printf '%s' " + shellQuote('{"addresses":["50"]}'),
			'	exit 3',
			'fi',
			'printf "%s" "$FWLIVE_TEST_FILE_RAW"',
			'exit "$FWLIVE_TEST_FILE_RC"',
			''
		].join('\n'));
		makeStub(libexec, 'fwlive-log-filter.sh', [
			'#!/bin/sh',
			'[ "$(cat)" = "$FWLIVE_TEST_FILE_RAW" ] || exit 1',
			'printf "%s" "$FWLIVE_TEST_FILTERED_RAW"',
			''
		].join('\n'));
		const poll = (adaptive, status, fileRaw = raw, filtered = [{ msg: 'file row' }]) => JSON.parse(child.execFileSync(
			'/bin/dash', [plugin, 'call', 'poll'], {
				encoding: 'utf8',
				input: '{}',
				env: {
					...process.env,
					PATH: work + ':/usr/bin:/bin',
					FWLIVE_ADAPTIVE: adaptive,
					FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'state'),
					FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'off-marker'),
					FWLIVE_TEST_FILE_RC: status,
					FWLIVE_TEST_FILE_RAW: fileRaw,
					FWLIVE_TEST_FILTERED_RAW: filtered === null ? '' :
						JSON.stringify({ log: filtered, messages_received: 1 })
				}
			}
		));
		for (const adaptive of ['0', '1']) {
			const capped = poll(adaptive, '3');
			assert.equal(capped.messages_received, 1);
			assert.equal(capped.truncated, 1);
			assert.equal(capped.file_byte_limited, 1);
			assert.deepEqual(capped.file_snapshot, fileSnapshot);
			assert.equal(capped.error, undefined);
			const short = poll(adaptive, '0');
			assert.equal(short.file_byte_limited, undefined);
			assert.deepEqual(short.file_snapshot, fileSnapshot);
			assert.equal(short.truncated, adaptive === '1' ? 0 : undefined);
			const failed = poll(adaptive, '1');
			assert.equal(failed.error, 'log_read_failed');
			assert.equal(failed.file_byte_limited, undefined);
			assert.equal(failed.file_snapshot, undefined);
			assert.deepEqual(failed.log, []);
			const empty = poll(adaptive, '0', raw, []);
			assert.deepEqual(empty.log, []);
			assert.deepEqual(empty.file_snapshot, fileSnapshot);
			const malformed = poll(adaptive, '0', raw.replace(fileSnapshot.id, '8:1:2:3'));
			assert.equal(malformed.file_snapshot, undefined);
			assert.equal(malformed.error, undefined);
			const filterError = poll(adaptive, '0', raw, null);
			assert.equal(filterError.error, 'filter_empty');
			assert.equal(filterError.file_snapshot, undefined);
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testDirectHelpersIgnoreTimeoutProvider() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-direct-helpers-'));
	const marker = path.join(stubDir, 'timeout-called');
	const calls = path.join(stubDir, 'helpers-called');
	const libexec = path.join(stubDir, 'libexec');
	try {
		makeStub(stubDir, 'timeout', `#!/bin/sh
printf called > ${shellQuote(marker)}
exit 99
`);
		for (const name of ['ubus', 'nft', 'nslookup']) {
			makeStub(stubDir, name, `#!/bin/sh
printf '%s\\n' ${shellQuote(name)} >> ${shellQuote(calls)}
exit 1
`);
		}
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:/usr/bin:/bin` };
		const poll = JSON.parse(runCall(['call', 'poll', '{"addresses":["50"]}'], { encoding: 'utf8', env }));
		assert.equal(poll.error, 'log_read_failed');
		const rules = JSON.parse(runCall(['call', 'rules'], { encoding: 'utf8', env }));
		assert.equal(rules.error, 'no_backend');
		assert.throws(() => execFileSync('busybox', busyboxRpcdArgs(RPCD, ['__resolve_one', '192.0.2.1'], { env }), { encoding: 'utf8', env }), (error) => error.status === 1);
		assert.deepEqual(fs.readFileSync(calls, 'utf8').trim().split('\n'), ['ubus', 'nft', 'nslookup']);

		// Reach the actual filter/classifier after a successful log.read, rather
		// than proving provider absence only on the log_read_failed early return.
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const plugin = path.join(libexec, 'rpcd', 'fwlive');
		const firewallMessage = 'kernel: DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP DPT=443';
		const payload = JSON.stringify({ log: [
			{ msg: 'dnsmasq[1]: started, version 2.92' },
			{ msg: firewallMessage }
		] });
		makeStub(stubDir, 'ubus', `#!/bin/sh
printf '%s' ${shellQuote(payload)}
`);
		// Limited jsonfilter dependency fixture: extract the log array; the
		// firewall decision and reply formatting remain the shipped awk's work.
		makeStub(stubDir, 'jsonfilter', `#!/usr/bin/env node
const fs = require('node:fs');
const assert = require('node:assert/strict');
assert.deepEqual(process.argv.slice(2), ['-e', '@.log[*]']);
const log = JSON.parse(fs.readFileSync(0, 'utf8')).log;
for (const entry of log) process.stdout.write(JSON.stringify(entry) + '\\n');
`);
		const filterEnv = {
			...env,
			PATH: `${stubDir}:${process.env.PATH || '/usr/bin:/bin'}`,
			FWLIVE_ADAPTIVE: '0'
		};
		function assertFilterIgnoresTimeout(pluginPath) {
			const filtered = JSON.parse(execFileSync('/bin/dash',
				[pluginPath, 'call', 'poll', '{"addresses":["50"]}'],
				{ encoding: 'utf8', env: filterEnv }));
			assert.ok(!fs.existsSync(marker), 'an installed timeout must never be invoked on the filter path');
			assert.equal(filtered.error, undefined, 'the successful poll must reach the shipped filter');
			assert.equal(filtered.messages_received, 2, 'the classifier must enumerate both dependency-fixture entries');
			assert.deepEqual(filtered.log.map((entry) => entry.msg), [firewallMessage],
				'the shipped classifier must retain the firewall entry and reject daemon noise');
		}
		assertFilterIgnoresTimeout(plugin);

		// Non-vacuous control: a raw timeout wrapper must fail the same oracle,
		// even without any of the removed wrapper/provider identifier names.
		const original = fs.readFileSync(plugin, 'utf8');
		const mutated = original.replace('| "$FILTER_SH" /tmp', '| timeout 5 "$FILTER_SH" /tmp');
		assert.notEqual(mutated, original, 'fault fixture must wrap the actual poll filter invocation');
		fs.writeFileSync(plugin, mutated);
		assert.throws(() => assertFilterIgnoresTimeout(plugin),
			/installed timeout must never be invoked on the filter path/);
		fs.unlinkSync(marker);
		assert.doesNotMatch(fs.readFileSync(RPCD, 'utf8'), /run_with_timeout|FWLIVE_TIMEOUT|TIMEOUT_KILL_GRACE|__limits/);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testPollTruncatedFilterBodyIsFilterFailed() {
	// A killed classifier can leave a partial object that still ends in `}`.
	// Non-zero filter output is kept only when it is a complete shipped error body.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-768-trunc-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-768-trunc-work-'));
	const libexec = path.join(work, 'usr', 'libexec');
	const rpcdDir = path.join(libexec, 'rpcd');
	const fixtureRpcd = path.join(rpcdDir, 'fwlive');
	const fixtureFilter = path.join(libexec, 'fwlive-log-filter.sh');
	try {
		fs.mkdirSync(rpcdDir, { recursive: true });
		fs.copyFileSync(RPCD, fixtureRpcd);
		fs.copyFileSync(LOGGING_SH, path.join(libexec, 'fwlive-logging.sh'));
		fs.copyFileSync(
			path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh'),
			path.join(libexec, 'fwlive-adaptive-cap.sh')
		);
		fs.chmodSync(fixtureRpcd, 0o755);
		makeStub(stubDir, 'ubus', '#!/bin/sh\nprintf \'{"log":[]}\'\n');
		const cases = [
			{
				name: 'truncated inner object',
				body: '#!/bin/sh\nprintf \'{"log":[{"msg":"a"}\'\nexit 1\n'
			},
			{
				name: 'truncated array of objects',
				body: '#!/bin/sh\nprintf \'{"log":[{"msg":"a"},{"msg":"b"}\'\nexit 1\n'
			},
			{
				name: 'unclosed log array',
				body: '#!/bin/sh\nprintf \'{"log":[\'\nexit 1\n'
			}
		];
		for (const test of cases) {
			fs.writeFileSync(fixtureFilter, test.body, { mode: 0o755 });
			const env = {
				...process.env,
				PATH: `${stubDir}:/usr/bin:/bin`,
				FWLIVE_ADAPTIVE: '1',
				FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'state.json'),
				FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
			};
			const raw = execFileSync(
				'/bin/dash',
				[fixtureRpcd, 'call', 'poll', '{"addresses":["50"]}'],
				{ encoding: 'utf8', env }
			);
			const res = JSON.parse(raw);
			assert.ok(Array.isArray(res.log), `${test.name} must keep the poll log shape`);
			assert.equal(res.error, 'filter_failed', `${test.name} must emit filter_failed, got ${raw}`);
			assert.equal(res.log.length, 0, `${test.name} must not splice truncated rows`);
		}
		fs.writeFileSync(
			fixtureFilter,
			'#!/bin/sh\nprintf \'{"log":[],"error":"jsonfilter_missing"}\'\nexit 1\n',
			{ mode: 0o755 }
		);
		const keepRaw = execFileSync(
			'/bin/dash',
			[fixtureRpcd, 'call', 'poll', '{"addresses":["50"]}'],
			{
				encoding: 'utf8',
				env: {
					...process.env,
					PATH: `${stubDir}:/usr/bin:/bin`,
					FWLIVE_ADAPTIVE: '1',
					FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'state.json'),
					FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
				}
			}
		);
		const keep = JSON.parse(keepRaw);
		assert.equal(keep.error, 'jsonfilter_missing', `complete shipped error body must be kept: ${keepRaw}`);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testResolveBudgetIgnoresDateJump() {
	const budgetMatch = fs.readFileSync(RPCD, 'utf8').match(/^RESOLVE_BUDGET=(\d+)$/m);
	assert.ok(budgetMatch, 'rpcd RESOLVE_BUDGET not found');
	const budget = Number(budgetMatch[1]);
	const prefix = process.env.FWLIVE_JSHN_PREFIX || path.join(os.homedir(), '.cache/fwlive-jshn');
	const release = process.env.FWLIVE_JSHN_RELEASE || '24.10';
	const jshn = path.join(prefix, release, 'bin', 'jshn');
	const jshnSh = path.join(prefix, release, 'share', 'jshn.sh');
	assert.ok(fs.existsSync(jshn), `matched jshn binary missing: ${jshn}`);
	assert.ok(fs.existsSync(jshnSh), `matched jshn shell library missing: ${jshnSh}`);
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-827-date-jump-'));
	const callsFile = path.join(stubDir, 'nslookup-calls');
	const dateCount = path.join(stubDir, 'date-count');
	try {
		makeStub(stubDir, 'nslookup', `#!/bin/sh
printf '%s\\n' "$1" >> ${shellQuote(callsFile)}
/bin/sleep 1
`);
		makeStub(stubDir, 'date', `#!/bin/sh
n=0
if [ -f ${shellQuote(dateCount)} ]; then
	n=$(cat ${shellQuote(dateCount)})
fi
printf '%s\\n' "$((n + 1))" > ${shellQuote(dateCount)}
printf '%s\\n' "$((1000000 - n * 60))"
`);
		const addresses = Array.from({ length: 12 }, (_, i) => `192.0.2.${i + 1}`);
		const env = {
			...process.env,
			PATH: `${stubDir}:${path.dirname(jshn)}:/usr/bin:/bin`,
			FWLIVE_JSHN_SH: jshnSh
		};
		const started = Date.now();
		const raw = execFileSync('busybox', busyboxRpcdArgs(RPCD, ['call', 'resolve'], { env }), {
			encoding: 'utf8',
			env,
			input: JSON.stringify({ addresses }),
			timeout: (budget + 10) * 1000
		});
		const res = JSON.parse(raw);
		const elapsedMs = Date.now() - started;
		const calls = fs.existsSync(callsFile)
			? fs.readFileSync(callsFile, 'utf8').trim().split('\n').filter(Boolean)
			: [];
		assert.equal(res.truncated, true,
			`date jump must not disable the resolve budget; reply=${JSON.stringify(res)}, calls=${calls.length}`);
		assert.ok(calls.length > 0 && calls.length < addresses.length,
			`budgeted resolve should start some but not all lookups, started ${calls.length}`);
		assert.ok(
			elapsedMs < (budget + 4) * 1000,
			`finite one-second lookup fixture must stop starting work after the budget, took ${elapsedMs}ms`
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testPollMessagesReceived() {
	// The filter must count every logd entry enumerated by jsonfilter, not only
	// the firewall rows that survive classification.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-count-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-count-state-'));
	const fixture = path.join(ROOT, 'tests/fixtures/logread-mixed.json');
	try {
		makeStub(
			stubDir,
			'ubus',
			`#!/bin/sh
exec /bin/cat '${fixture}'
`
		);
		makeStub(
			stubDir,
			'jsonfilter',
			`#!/usr/bin/env node
'use strict';
const fs = require('node:fs');
const args = process.argv.slice(2);
const typeAt = args.indexOf('-t');
if (typeAt >= 0) {
	if (args[typeAt + 1] !== '@.log') process.exit(1);
	let typed;
	try { typed = JSON.parse(fs.readFileSync(0, 'utf8')); } catch (e) { process.exit(1); }
	if (typed && Array.isArray(typed.log)) {
		process.stdout.write('array\\n');
		process.exit(0);
	}
	process.exit(1);
}
const expr = args.indexOf('-e');
if (expr < 0 || args[expr + 1] !== '@.log[*]') process.exit(1);
let data;
try { data = JSON.parse(fs.readFileSync(0, 'utf8')); } catch (e) { process.exit(1); }
const log = (data && Array.isArray(data.log) ? data.log : []);
if (log.length === 0) process.exit(1);
for (const entry of log)
	process.stdout.write(JSON.stringify(entry) + '\\n');
`
		);
		const env = {
			...process.env,
			/* Keep the runner's Node location available to the jsonfilter stub;
			 * hosted runners may not install node in /usr/bin. */
			PATH: `${stubDir}:${process.env.PATH || '/usr/bin:/bin'}`,
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'state.json'),
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
		};
		const raw = runCall(['call', 'poll', '{"addresses":["50"]}'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(
			res.messages_received,
			8,
			'poll must report all eight logd entries, including non-firewall rows'
		);
		assert.equal(res.log.length, 5, 'fixture should classify five firewall rows');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testAdaptiveHotSurvivesFailedPoll() {
	// CodeRabbit CR2: hot state + failed ubus poll must keep shed; resolve
	// must return disabled:load (rpcd path, not helper-only).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-hot-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-state-'));
	const stateFile = path.join(work, 'state.json');
	try {
		fs.writeFileSync(
			stateFile,
			'{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1}\n'
		);
		makeStub(stubDir, 'ubus', '#!/bin/sh\nexit 1\n');
		makeStub(stubDir, 'nslookup', '#!/bin/sh\nexit 0\n');
		makePassthrough(stubDir, 'dirname', '/usr/bin/dirname');
		makePassthrough(stubDir, 'date', '/bin/date');
		makePassthrough(stubDir, 'cat', '/bin/cat');
		const env = {
			...process.env,
			PATH: `${stubDir}:/usr/bin:/bin`,
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: stateFile,
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
		};
		const pollRaw = runCall(['call', 'poll', '{"addresses":["50"]}'], {
			encoding: 'utf8',
			env
		});
		const poll = JSON.parse(pollRaw);
		assert.equal(poll.error, 'log_read_failed');
		const state = JSON.parse(fs.readFileSync(stateFile, 'utf8'));
		assert.equal(state.bucket, 'hot', 'failed poll must not clear hot bucket');
		assert.equal(state.shed, 1, 'failed poll must not clear shed');
		const resolveRaw = runCall(['call', 'resolve', '{"addresses":["192.0.2.1"]}'], {
			encoding: 'utf8',
			env
		});
		const resolve = JSON.parse(resolveRaw);
		assert.deepEqual(resolve.names, {});
		assert.equal(resolve.disabled, 'load', 'resolve must shed when prior poll was hot');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testAdaptiveHotSurvivesFilterFailures() {
	// A filter can fail after log.read succeeded, including a structured
	// classifier_missing body with exit status zero. None of those outcomes is
	// a healthy sample that may clear the adaptive controller's hot state.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-filter-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-filter-work-'));
	const libexec = path.join(work, 'usr', 'libexec');
	const rpcdDir = path.join(libexec, 'rpcd');
	const fixtureRpcd = path.join(rpcdDir, 'fwlive');
	const fixtureFilter = path.join(libexec, 'fwlive-log-filter.sh');
	const stateFile = path.join(work, 'state.json');
	try {
		fs.mkdirSync(rpcdDir, { recursive: true });
		fs.copyFileSync(RPCD, fixtureRpcd);
		fs.copyFileSync(
			path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh'),
			path.join(libexec, 'fwlive-logging.sh')
		);
		fs.copyFileSync(
			path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh'),
			path.join(libexec, 'fwlive-adaptive-cap.sh')
		);
		fs.chmodSync(fixtureRpcd, 0o755);
		makeStub(stubDir, 'ubus', '#!/bin/sh\nprintf \'{"log":[]}\'\n');

		const cases = [
			{
				name: 'nonzero with error body',
				body: '#!/bin/sh\nprintf \'{"log":[],"error":"filter_failed"}\'\nexit 1\n'
			},
			{
				name: 'temporary-file failure body',
				body: '#!/bin/sh\nprintf \'{"log":[],"error":"filter_tempfile_failed"}\'\nexit 1\n'
			},
			{
				name: 'jsonfilter missing body',
				body: '#!/bin/sh\nprintf \'{"log":[],"error":"jsonfilter_missing"}\'\nexit 1\n'
			},
			{
				name: 'nonzero without output',
				body: '#!/bin/sh\nexit 1\n'
			},
			{
				name: 'empty successful output',
				body: '#!/bin/sh\nexit 0\n'
			},
			{
				name: 'classifier error body with zero exit',
				body: '#!/bin/sh\nprintf \'{"log":[],"error":"classifier_missing"}\'\nexit 0\n'
			}
		];
		for (const test of cases) {
			fs.writeFileSync(
				stateFile,
				'{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1}\n'
			);
			fs.writeFileSync(fixtureFilter, test.body, { mode: 0o755 });
			const env = {
				...process.env,
				PATH: `${stubDir}:/usr/bin:/bin`,
				FWLIVE_ADAPTIVE: '1',
				FWLIVE_ADAPTIVE_STATE_FILE: stateFile,
				FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
			};
			const raw = execFileSync(
				'/bin/dash',
				[fixtureRpcd, 'call', 'poll', '{"addresses":["50"]}'],
				{ encoding: 'utf8', env }
			);
			const res = JSON.parse(raw);
			assert.ok(res.error, `${test.name} must preserve its error reply`);
			assert.equal(
				res.effective_limit,
				undefined,
				`${test.name} must omit effective_limit on errors`
			);
			const state = JSON.parse(fs.readFileSync(stateFile, 'utf8'));
			assert.equal(state.bucket, 'hot', `${test.name} must preserve hot bucket`);
			assert.equal(state.shed, 1, `${test.name} must preserve shed state`);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testAdaptiveHotSurvivesUnavailableClock() {
	// Copy shipped assets; override only the clock in the sourced fixture.
	// The poll, filter and classifier are production code, with a jsonfilter
	// dependency fixture that only enumerates input entries.
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-clock-'));
	const libexec = path.join(work, 'libexec');
	const stateFile = path.join(work, 'state.json');
	const clockCalls = path.join(work, 'clock-calls');
	const initial = '{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1000}\n';
	try {
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const adaptive = path.join(libexec, 'fwlive-adaptive-cap.sh');
		fs.appendFileSync(adaptive, `
fwlive_adaptive_clock_cs() {
	_n=0
	if [ -f "$TEST_CLOCK_CALLS" ]; then read -r _n <"$TEST_CLOCK_CALLS"; fi
	_n=$((_n + 1))
	printf '%s\\n' "$_n" >"$TEST_CLOCK_CALLS"
	case "$_n" in
		1) printf '%s\\n' "$TEST_CLOCK_START" ;;
		2) printf '%s\\n' "$TEST_CLOCK_END" ;;
		*) printf '%s\\n' 1001 ;;
	esac
}
`);
		makeStub(work, 'ubus', '#!/bin/sh\nprintf \'{"log":[{"msg":"fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP"}]}\'\n');
		makeStub(work, 'jsonfilter', `#!/usr/bin/env node
const assert = require('node:assert/strict');
const fs = require('node:fs');
assert.deepEqual(process.argv.slice(2), ['-e', '@.log[*]']);
for (const entry of JSON.parse(fs.readFileSync(0, 'utf8')).log)
	process.stdout.write(JSON.stringify(entry) + '\\n');
`);
		for (const [name, start, end, healthy] of [
			['both unavailable', 0, 0, false],
			['start unavailable', 0, 1001, false],
			['end unavailable', 1001, 0, false],
			['backward clock', 1002, 1001, false],
			['equal nonzero clocks', 1001, 1001, true],
			['valid positive duration', 1001, 1002, true]
		]) {
			for (const shell of ['/bin/dash', 'busybox']) {
				fs.writeFileSync(stateFile, initial);
				fs.rmSync(clockCalls, { force: true });
				const args = [path.join(libexec, 'rpcd', 'fwlive'), 'call', 'poll', '{"addresses":["50"]}'];
				if (shell === 'busybox') args.unshift('sh');
				const raw = execFileSync(shell, args, { encoding: 'utf8', env: {
					...process.env,
					PATH: `${work}:${process.env.PATH}`,
					FWLIVE_ADAPTIVE: '1',
					FWLIVE_ADAPTIVE_STATE_FILE: stateFile,
					FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'off-absent'),
					TEST_CLOCK_CALLS: clockCalls,
					TEST_CLOCK_START: String(start), TEST_CLOCK_END: String(end)
				} });
				const reply = JSON.parse(raw);
				assert.equal(reply.error, undefined, `${shell}: ${name} keeps a valid poll`);
				assert.equal(reply.messages_received, 1);
				assert.equal(reply.log.length, 1, 'the shipped classifier retains the input');
				const recorded = fs.readFileSync(stateFile, 'utf8');
				if (!healthy) assert.equal(recorded, initial, `${shell}: ${name} must preserve state byte-for-byte`);
				else {
					assert.equal(JSON.parse(recorded).bucket, 'cold', `${shell}: ${name} still records`);
					assert.equal(JSON.parse(recorded).duration_ms, (end - start) * 10);
				}
			}
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testAdaptiveSlowSuccessfulPollInduction() {
	// #1365: exercise the production poll, not only its helper. A successful
	// slow sample must persist hot state and constrain the next real ubus call;
	// healthy samples must recover through the expected sample sequence.
	const { jshn, jshnSh } = resolveMatchedJshnPair();
	const rpcSource = process.env.FWLIVE_RPCD_TEST_SOURCE || RPCD;
	const rpcSourceText = fs.readFileSync(rpcSource, 'utf8');
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-1365-poll-'));
	const libexec = path.join(work, 'libexec');
	const toolDir = path.join(work, 'bin');
	const logInput = path.join(work, 'log.json');
	const payload = JSON.stringify({ log: [{ msg:
		'kernel: DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP DPT=443' }] });
	const durations = [900, 900, 900, 900, 20, 20, 20, 20, 20];
	// The first fast poll clears the hot status. The last slow poll still
	// caps recovery until the next fast poll confirms the smaller workload.
	const expectedLimits = [2000, 250, 250, 250, 250, 250, 500, 1000, 2000];
	const expectedTruncated = [0, 1, 1, 1, 1, 1, 1, 1, 0];
	const expectedShed = [false, true, true, true, true, false, false, false, false];
	const expectedStateLimits = [250, 250, 250, 250, 250, 500, 1000, 2000, 2000];
	const expectedRecoveryLimits = [1111, 138, 138, 138, 2000, 2000, 2000, 2000, 2000];
	const expectedStateShed = [1, 1, 1, 1, 0, 0, 0, 0, 0];
	const expectedBuckets = ['hot', 'hot', 'hot', 'hot', 'cold', 'cold', 'cold', 'cold', 'cold'];
	try {
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const fixtureRpcd = path.join(libexec, 'rpcd', 'fwlive');
		fs.writeFileSync(fixtureRpcd, rpcSourceText, { mode: 0o755 });
		fs.chmodSync(fixtureRpcd, 0o755);
		const adaptiveFile = path.join(libexec, 'fwlive-adaptive-cap.sh');
		fs.writeFileSync(adaptiveFile, fs.readFileSync(adaptiveFile, 'utf8').replace(
			'fwlive_adaptive_record() {', 'fwlive_adaptive_record_original() {'));
		fs.appendFileSync(adaptiveFile, `
fwlive_adaptive_record() {
	printf '%s %s %s\\n' "$1" "$2" "$3" >>"$PROBE_RECORD_LOG"
	fwlive_adaptive_record_original "$@"
}
fwlive_adaptive_clock_cs() {
	_probe_calls=0
	if [ -f "$PROBE_CLOCK_CALLS" ]; then read -r _probe_calls <"$PROBE_CLOCK_CALLS"; fi
	_probe_calls=$((_probe_calls + 1))
	printf '%s\\n' "$_probe_calls" >"$PROBE_CLOCK_CALLS"
	case "$_probe_calls" in
		1) printf '%s\\n' "$PROBE_START" ;;
		2) printf '%s\\n' "$PROBE_END" ;;
		*) printf '%s\\n' "$PROBE_END" ;;
	esac
}
`);
		fs.mkdirSync(toolDir, { mode: 0o700 });
		fs.writeFileSync(logInput, payload);
		makeStub(toolDir, 'ubus', `#!/bin/sh
printf '%s\\n' "$*" >>"$PROBE_UBUS_LOG"
if [ "\${PROBE_UBUS_FAIL:-0}" = 1 ]; then exit 1; fi
cat "$PROBE_LOG_INPUT"
`);
		makeStub(toolDir, 'jsonfilter', `#!/usr/bin/env node
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
assert.deepEqual(process.argv.slice(2), ['-e', '@.log[*]']);
if (process.env.PROBE_FILTER_FAIL === '1') process.exit(1);
const data = JSON.parse(fs.readFileSync(0, 'utf8'));
if (!data || !Array.isArray(data.log)) process.exit(1);
for (const entry of data.log)
	process.stdout.write(JSON.stringify(entry) + '\\n');
`);

		const stateDir = path.join(work, 'poll-state');
		fs.mkdirSync(stateDir, { mode: 0o700 });
		assert.equal(fs.statSync(stateDir).mode & 0o077, 0,
			'poll state directory must remain private for the production writer');
		const stateFile = path.join(stateDir, 'state.json');
		const clockCalls = path.join(stateDir, 'clock-calls');
		const ubusLog = path.join(stateDir, 'ubus-calls');
		const recordLog = path.join(stateDir, 'record-calls');
		const env = {
			...process.env,
			PATH: `${toolDir}:${path.dirname(jshn)}:${process.env.PATH || '/usr/bin:/bin'}`,
			FWLIVE_JSHN_SH: jshnSh,
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: stateFile,
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(stateDir, 'adaptive-off-absent'),
			PROBE_CLOCK_CALLS: clockCalls,
			PROBE_UBUS_LOG: ubusLog,
			PROBE_RECORD_LOG: recordLog,
			PROBE_LOG_INPUT: logInput
		};
		let ubusCallCount = 0;
		let nextStartCs = 10000;
		const nextClock = (durationMs) => {
			const startCs = nextStartCs;
			const endCs = startCs + durationMs / 10;
			nextStartCs = endCs + 1;
			return {
				PROBE_START: String(startCs),
				PROBE_END: String(endCs)
			};
		};
		const assertLastUbusRequest = (expectedLimit, label) => {
			const calls = fs.readFileSync(ubusLog, 'utf8').trim().split('\n');
			assert.equal(calls.length, ubusCallCount, `${label}: each poll must issue one actual ubus request`);
			const prefix = '-t 5 call log read ';
			assert.ok(calls.at(-1).startsWith(prefix), `${label}: unexpected ubus request ${calls.at(-1)}`);
			const actualRequest = JSON.parse(calls.at(-1).slice(prefix.length));
			assert.deepEqual(actualRequest, { lines: expectedLimit, stream: false },
				`${label}: actual ubus request must use the expected cap`);
			return actualRequest;
		};
		const assertFailedSamplePreservesHot = (failureName, failureEnv, expectedError, expectedTruncated) => {
			const priorState = fs.readFileSync(stateFile, 'utf8');
			fs.rmSync(clockCalls, { force: true });
			const failedRaw = execFileSync('busybox',
				['sh', fixtureRpcd, 'call', 'poll', '{"addresses":["2000"]}'],
				{ encoding: 'utf8', env: {
					...env,
					...failureEnv,
					...nextClock(900)
				} });
			const failedReply = JSON.parse(failedRaw);
			assert.equal(failedReply.error, expectedError, `${failureName}: ${failedRaw}`);
			assert.equal(failedReply.messages_received, 0,
				`${failureName}: failed sample must not claim healthy logd entries`);
			assert.equal(failedReply.effective_limit, undefined,
				`${failureName}: failed sample must not claim a successful effective limit`);
			assert.equal(failedReply.truncated, expectedTruncated,
				`${failureName}: preserve the failed reply truncation shape`);
			assert.deepEqual(failedReply.shed, { level: 'hot', limit: 250 },
				`${failureName}: preserve the existing hot protection in the reply`);
			ubusCallCount++;
			assertLastUbusRequest(250, failureName);
			assert.equal(fs.readFileSync(stateFile, 'utf8'), priorState,
				`${failureName}: must preserve induced hot state byte-for-byte`);
		};
		for (const [index, durationMs] of durations.entries()) {
			fs.rmSync(clockCalls, { force: true });
			const callEnv = { ...env, ...nextClock(durationMs) };
			const raw = execFileSync('busybox',
				['sh', fixtureRpcd, 'call', 'poll', '{"addresses":["2000"]}'],
				{ encoding: 'utf8', env: callEnv });
			const reply = JSON.parse(raw);
			assert.equal(reply.error, undefined, `sample ${index}: ${raw}`);
			const records = fs.readFileSync(recordLog, 'utf8').trim().split('\n');
			const expectedPlanCap = index === 0 ? 2000 : expectedStateLimits[index - 1];
			assert.equal(records.at(-1), `${durationMs} ${expectedLimits[index]} ${expectedPlanCap}`,
				`sample ${index} must record the cap observed when planning`);
			assert.equal(reply.adaptive, 1);
			assert.equal(reply.effective_limit, expectedLimits[index],
				`sample ${index} must expose the expected cap`);
			assert.equal(reply.messages_received, 1,
				`sample ${index} must retain the logd entry count`);
			assert.equal(reply.log.length, 1,
				`sample ${index} must retain the classified entry`);
			assert.equal(reply.truncated, expectedTruncated[index],
				`sample ${index} truncation must match the actual cap`);
			if (expectedShed[index]) {
				assert.deepEqual(reply.shed, { level: 'hot', limit: expectedLimits[index] },
					`sample ${index} must report hot shedding`);
			} else {
				assert.equal(reply.shed, undefined,
					`sample ${index} must not report shedding`);
			}

			ubusCallCount++;
			const actualRequest = assertLastUbusRequest(expectedLimits[index],
				`sample ${index}`);
			assert.equal(actualRequest.lines, reply.effective_limit,
				'actual ubus request and reply effective_limit must agree');

			assert.ok(fs.existsSync(stateFile),
				`sample ${index} must persist adaptive state after a successful poll`);
			const state = JSON.parse(fs.readFileSync(stateFile, 'utf8'));
			assert.equal(state.duration_ms, durationMs,
				`sample ${index} must record processing duration`);
			assert.equal(state.limit, expectedStateLimits[index],
				`sample ${index} must persist the expected next cap`);
			assert.equal(state.recovery_limit, expectedRecoveryLimits[index],
				`sample ${index} must persist the observed recovery estimate`);
			assert.equal(state.bucket, expectedBuckets[index],
				`sample ${index} must persist the expected state bucket`);
			assert.equal(state.shed, expectedStateShed[index],
				`sample ${index} must persist the expected shed state`);
			assert.equal(state.warm_halved, 0);
			assert.equal(state.completed_cs, 1);
			if (index === 0) {
				assertFailedSamplePreservesHot('log.read failure', { PROBE_UBUS_FAIL: '1' },
					'log_read_failed', 0);
				assertFailedSamplePreservesHot('filter failure', { PROBE_FILTER_FAIL: '1' },
					'filter_failed', 1);
			}
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testAdaptiveMissingMessagesReceivedIsUnhealthy() {
	// A zero-exit {"log":[]} body without messages_received must not be
	// recorded as a healthy sample (clears hot/shed). A valid empty ring
	// includes the count and may record.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-665-count-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-665-count-work-'));
	const libexec = path.join(work, 'usr', 'libexec');
	const rpcdDir = path.join(libexec, 'rpcd');
	const fixtureRpcd = path.join(rpcdDir, 'fwlive');
	const fixtureFilter = path.join(libexec, 'fwlive-log-filter.sh');
	const stateFile = path.join(work, 'state.json');
	try {
		fs.mkdirSync(rpcdDir, { recursive: true });
		fs.copyFileSync(RPCD, fixtureRpcd);
		fs.copyFileSync(
			path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh'),
			path.join(libexec, 'fwlive-logging.sh')
		);
		fs.copyFileSync(
			path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh'),
			path.join(libexec, 'fwlive-adaptive-cap.sh')
		);
		fs.chmodSync(fixtureRpcd, 0o755);
		makeStub(stubDir, 'ubus', '#!/bin/sh\nprintf \'{"log":[]}\'\n');
		const env = {
			...process.env,
			PATH: `${stubDir}:/usr/bin:/bin`,
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: stateFile,
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
		};

		fs.writeFileSync(
			stateFile,
			'{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1}\n'
		);
		fs.writeFileSync(fixtureFilter, '#!/bin/sh\nprintf \'{"log":[]}\'\nexit 0\n', { mode: 0o755 });
		const missingRaw = execFileSync(
			'/bin/dash',
			[fixtureRpcd, 'call', 'poll', '{"addresses":["50"]}'],
			{ encoding: 'utf8', env }
		);
		const missing = JSON.parse(missingRaw);
		assert.equal(
			missing.effective_limit,
			undefined,
			'missing messages_received must omit effective_limit'
		);
		let state = JSON.parse(fs.readFileSync(stateFile, 'utf8'));
		assert.equal(state.bucket, 'hot', 'missing messages_received must preserve hot bucket');
		assert.equal(state.shed, 1, 'missing messages_received must preserve shed');

		fs.writeFileSync(
			stateFile,
			'{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1}\n'
		);
		fs.writeFileSync(
			fixtureFilter,
			'#!/bin/sh\nprintf \'{"log":[],"messages_received":0}\'\nexit 0\n',
			{ mode: 0o755 }
		);
		const emptyRaw = execFileSync(
			'/bin/dash',
			[fixtureRpcd, 'call', 'poll', '{"addresses":["50"]}'],
			{ encoding: 'utf8', env }
		);
		const empty = JSON.parse(emptyRaw);
		assert.equal(empty.messages_received, 0, 'valid empty ring keeps messages_received 0');
		assert.notEqual(
			empty.effective_limit,
			undefined,
			'valid empty ring is a healthy sample and reports effective_limit'
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testSummaryErrorValueDoesNotFailHealthGate() {
	// The summary is data: a talker/rule value may literally be "error".
	// The rpcd health gate must match the structured error key, not that value.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-summary-error-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-306-summary-error-work-'));
	const libexec = path.join(work, 'usr', 'libexec');
	const rpcdDir = path.join(libexec, 'rpcd');
	const fixtureRpcd = path.join(rpcdDir, 'fwlive');
	const fixtureFilter = path.join(libexec, 'fwlive-log-filter.sh');
	const stateFile = path.join(work, 'state.json');
	try {
		fs.mkdirSync(rpcdDir, { recursive: true });
		fs.copyFileSync(RPCD, fixtureRpcd);
		fs.copyFileSync(
			path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh'),
			path.join(libexec, 'fwlive-logging.sh')
		);
		fs.copyFileSync(
			path.join(ROOT, 'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh'),
			path.join(libexec, 'fwlive-adaptive-cap.sh')
		);
		fs.chmodSync(fixtureRpcd, 0o755);
		makeStub(stubDir, 'ubus', '#!/bin/sh\nprintf \'{"log":[{"msg":"fw4: DROP IN=wan OUT= SRC=error DST=192.0.2.1 PROTO=TCP"}]}\'\n');
		fs.writeFileSync(fixtureFilter, [
			'#!/bin/sh',
			'printf \'{"log":[{"msg":"fw4: DROP IN=wan OUT= SRC=error DST=192.0.2.1 PROTO=TCP"}],"messages_received":1,"summary":{"scope":"top of shown sample","top_talkers":[{"value":"error","count":1}],"top_drops":[],"top_rules":[]}}\'',
			''
		].join('\n'), { mode: 0o755 });
		fs.writeFileSync(
			stateFile,
			'{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1}\n'
		);
		const env = {
			...process.env,
			PATH: `${stubDir}:/usr/bin:/bin`,
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: stateFile,
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
		};
		const raw = execFileSync(
			'/bin/dash',
			[fixtureRpcd, 'call', 'poll', '{"addresses":["50"]}'],
			{ encoding: 'utf8', env }
		);
		const res = JSON.parse(raw);
		assert.equal(res.error, undefined, 'summary value "error" must not create a filter error');
		const state = JSON.parse(fs.readFileSync(stateFile, 'utf8'));
		assert.notEqual(state.bucket, 'hot', 'healthy summary value must record adaptive state');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testResolveJshnMissing() {
	// Isolated PATH: nslookup present (stub) so the resolver check passes,
	// jshn absent so the JSON-dependency failure must carry an error.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-nojshn-'));
	try {
		makePassthrough(stubDir, 'dirname', '/usr/bin/dirname');
		makePassthrough(stubDir, 'date', '/bin/date');
		makePassthrough(stubDir, 'cat', '/bin/cat');
		makePassthrough(stubDir, 'timeout', '/usr/bin/timeout');
		makePassthrough(stubDir, 'sed', '/usr/bin/sed');
		makeStub(stubDir, 'nslookup', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: stubDir };
		const raw = runCall(['call', 'resolve', '{"addresses":["192.0.2.1"]}'], {
			encoding: 'utf8',
			env
		});
		const res = JSON.parse(raw);
		assert.deepEqual(res.names, {});
		assertStructuredError(res, 'resolve/jshn_missing');
		assert.equal(res.error, 'jshn_missing');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testPollLinesJshnCauses() {
	// #441: poll cap stays a clamped integer; named jshn failures go to logger,
	// never poll JSON "error". Library path is FWLIVE_JSHN_SH, not a source rewrite.
	const prefix = process.env.FWLIVE_JSHN_PREFIX || path.join(os.homedir(), '.cache/fwlive-jshn');
	const release = process.env.FWLIVE_JSHN_RELEASE || '24.10';
	const pair = path.join(prefix, release);
	const jshn = path.join(pair, 'bin', 'jshn');
	const jshnSh = path.join(pair, 'share', 'jshn.sh');
	assert.ok(fs.existsSync(jshn), `matched jshn binary missing: ${jshn}`);
	assert.ok(fs.existsSync(jshnSh), `matched jshn shell library missing: ${jshnSh}`);

	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-441-poll-lines-'));
	try {
		const libexec = path.join(work, 'libexec');
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const plugin = path.join(libexec, 'rpcd', 'fwlive');
		const loggerLog = path.join(work, 'logger.log');
		const source =
			`logger() { printf '%s\\n' "$*" >> ${shellQuote(loggerLog)}; }\n` +
			fs.readFileSync(RPCD, 'utf8');
		fs.writeFileSync(plugin, source, { mode: 0o755 });
		fs.chmodSync(plugin, 0o755);
		const stubDir = path.join(work, 'stubs');
		fs.mkdirSync(stubDir);

		function pollLines(input, extraEnv) {
			fs.writeFileSync(loggerLog, '');
			const env = {
				...process.env,
				PATH: `${stubDir}:${path.dirname(jshn)}:/usr/bin:/bin`,
				FWLIVE_JSHN_SH: jshnSh,
				...extraEnv
			};
			const stdout = execFileSync('busybox', ['sh', '-eu', plugin, '__poll_lines', input], {
				encoding: 'utf8',
				env
			}).trim();
			const log = fs.existsSync(loggerLog) ? fs.readFileSync(loggerLog, 'utf8') : '';
			return { stdout, log };
		}

		let got = pollLines('{"addresses":["500"]}');
		assert.equal(got.stdout, '500', 'hostname/library override must parse without rewriting source');
		assert.doesNotMatch(got.log, /jshn_missing|jshn_lib_missing|invalid_input/);

		got = pollLines('{}');
		assert.equal(got.stdout, '50');
		assert.doesNotMatch(got.log, /jshn_missing|jshn_lib_missing|invalid_input/);

		got = pollLines('not-json{{{');
		assert.equal(got.stdout, '50');
		assert.match(got.log, /invalid_input/, 'parse failure must be observable, not a silent 50');

		got = pollLines('{"addresses":["500"]}', { FWLIVE_JSHN_SH: '/no/such/fwlive-jshn.sh' });
		assert.equal(got.stdout, '50');
		assert.match(got.log, /jshn_lib_missing/);

		got = pollLines('{"addresses":["500"]}', { PATH: `${stubDir}:/usr/bin:/bin` });
		assert.equal(got.stdout, '50');
		assert.match(got.log, /jshn_missing/);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testResolveSkipsNonStringAddresses() {
	// Mixed JSON types must not stop address enumeration: a number/null/bool
	// in the middle is skipped, later valid IPs still resolve, and skipped
	// types do not set truncated (#501). Matched jshn via FWLIVE_JSHN_SH
	// Uses BusyBox ash as in the compat harness.
	const prefix = process.env.FWLIVE_JSHN_PREFIX || path.join(os.homedir(), '.cache/fwlive-jshn');
	const release = process.env.FWLIVE_JSHN_RELEASE || '24.10';
	const pair = path.join(prefix, release);
	const jshn = path.join(pair, 'bin', 'jshn');
	const jshnSh = path.join(pair, 'share', 'jshn.sh');
	assert.ok(fs.existsSync(jshn), `matched jshn binary missing: ${jshn}`);
	assert.ok(fs.existsSync(jshnSh), `matched jshn shell library missing: ${jshnSh}`);

	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-501-resolve-'));
	try {
		const libexec = path.join(work, 'libexec');
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const plugin = path.join(libexec, 'rpcd', 'fwlive');
		const source = fs.readFileSync(RPCD, 'utf8');
		fs.writeFileSync(plugin, source, { mode: 0o755 });
		fs.chmodSync(plugin, 0o755);

		const stubDir = path.join(work, 'stubs');
		fs.mkdirSync(stubDir);
		const lookupLog = path.join(work, 'lookups');
		makeStub(
			stubDir,
			'nslookup',
			`#!/bin/sh
printf '%s\\n' "$*" >> ${shellQuote(lookupLog)}
printf "1.2.0.192.in-addr.arpa name = host.example.\\nAddress: 192.0.2.1\\n"
`
		);
		const env = {
			...process.env,
			PATH: `${stubDir}:${path.dirname(jshn)}:/usr/bin:/bin`,
			FWLIVE_JSHN_SH: jshnSh,
			FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'adaptive-state-absent'),
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
		};
		const payload = JSON.stringify({
			addresses: ['192.0.2.1', 5, null, true, '198.51.100.2']
		});
		const raw = execFileSync('busybox', busyboxRpcdArgs(plugin, ['call', 'resolve'], { env }), {
			encoding: 'utf8',
			env,
			input: payload
		});
		const res = JSON.parse(raw);
		assert.equal(res.names['192.0.2.1'], 'host.example', 'first string must resolve');
		assert.equal(
			res.names['198.51.100.2'],
			'host.example',
			'later string after non-strings must still resolve'
		);
		assert.equal(Object.keys(res.names).length, 2);
		assert.equal(res.truncated, undefined, 'skipped types must not set truncated');
		assert.equal(res.error, undefined);
		const lookedUp = fs.readFileSync(lookupLog, 'utf8');
		assert.match(lookedUp, /192\.0\.2\.1/);
		assert.match(lookedUp, /198\.51\.100\.2/);
		assert.doesNotMatch(lookedUp, /(^|\n)5(\n|$)/);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function resolveCallEnv(stubDir, work, extra) {
	const { jshn, jshnSh } = resolveMatchedJshnPair();
	return {
		...process.env,
		PATH: `${stubDir}:${path.dirname(jshn)}:/usr/bin:/bin`,
		FWLIVE_JSHN_SH: jshnSh,
		FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'adaptive-state-absent'),
		FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent'),
		...extra
	};
}

function callResolve(env, payload) {
	const raw = execFileSync('busybox', busyboxRpcdArgs(RPCD, ['call', 'resolve'], { env }), {
		encoding: 'utf8',
		env,
		input: typeof payload === 'string' ? payload : JSON.stringify(payload)
	});
	return { raw, res: JSON.parse(raw) };
}

function testResolveJshnLibraryMissing() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-1045-jshn-lib-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-1045-jshn-lib-work-'));
	try {
		makeStub(stubDir, 'nslookup', '#!/bin/sh\nexit 1\n');
		const missing = callResolve(resolveCallEnv(stubDir, work, {
			FWLIVE_JSHN_SH: '/no/such/fwlive-jshn.sh'
		}), { addresses: ['192.0.2.1'] });
		assert.deepEqual(missing.res.names, {});
		assert.equal(missing.res.error, 'jshn_lib_missing');

		const bad = callResolve(resolveCallEnv(stubDir, work), 'not-json{{{');
		assert.deepEqual(bad.res.names, {});
		assert.equal(bad.res.error, 'invalid_input');
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testResolveNxdomainEmptyName() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-1045-nxdomain-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-1045-nxdomain-work-'));
	try {
		makeStub(stubDir, 'nslookup', `#!/bin/sh
if [ "$1" = 192.0.2.1 ]; then
	printf '%s\\n' 'name = ptr.example'
	exit 0
fi
exit 1
`);
		const got = callResolve(resolveCallEnv(stubDir, work), {
			addresses: ['192.0.2.1', '192.0.2.2']
		});
		assert.equal(
			got.raw.trim(),
			'{"names":{"192.0.2.1":"ptr.example","192.0.2.2":""}}'
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testResolveBoundsNameLength() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-1045-resolve-cap-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-1045-resolve-cap-work-'));
	const longest = 'a'.repeat(253);
	try {
		for (const [name, want] of [
			[longest, longest],
			[longest + 'a', ''],
			['a'.repeat(70000), '']
		]) {
			makeStub(stubDir, 'nslookup', '#!/bin/sh\nprintf \'%s\\n\' ' + shellQuote('name = ' + name) + '\n');
			const got = callResolve(resolveCallEnv(stubDir, work), { addresses: ['192.0.2.1'] });
			assert.equal(got.res.error, undefined);
			assert.equal(got.res.truncated, undefined);
			assert.equal(got.res.names['192.0.2.1'], want, `PTR of ${name.length} chars`);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

// Malformed JSON is mandatory in fwlive-jshn-compat.test.py for every real
// release pair under ash; do not add a host-dependent skip here.

function testLoggingStatusNeverSilent() {
	// logging_status has no error field by design: failures travel as
	// blockers/warnings with ready=false. Pin the full shape so a regression
	// can never degrade into a silent empty object.
	const raw = runCall(['call', 'logging_status'], { encoding: 'utf8' });
	const res = JSON.parse(raw);
	for (const k of [
		'wan_zone',
		'wan_zone_candidates',
		'wan_log',
		'wan_log_limit',
		'nf_log_ipv4',
		'nf_log_ipv6',
		'ready',
		'weak_device',
		'blockers',
		'warnings'
	]) {
		assert.ok(
			Object.prototype.hasOwnProperty.call(res, k),
			`logging_status must always carry ${k}, got: ${raw}`
		);
	}
	assert.equal(typeof res.ready, 'boolean');
	assert.equal(typeof res.weak_device, 'boolean');
	assert.ok(Array.isArray(res.blockers));
	assert.ok(Array.isArray(res.warnings));
	assert.ok(Array.isArray(res.wan_zone_candidates));
	assert.ok(
		!Object.prototype.hasOwnProperty.call(res, 'error'),
		'logging_status must not carry an error field (intentional exception)'
	);
}

function makeNfLogFixtures(workDir) {
	const nfLog4 = path.join(workDir, 'nf-log-4');
	const nfLog6 = path.join(workDir, 'nf-log-6');
	const inet6 = path.join(workDir, 'if-inet6');
	fs.writeFileSync(nfLog4, 'nf_log_ipv4\n');
	fs.writeFileSync(nfLog6, 'nf_log_ipv6\n');
	fs.writeFileSync(inet6, '00000000000000000000000000000001 01 80 lo\n');
	return { nfLog4, nfLog6, inet6 };
}

function makeWanUciStub(stubDir, mutationMarker, logValue) {
	const log = logValue === undefined ? '' : String(logValue);
	makeStub(
		stubDir,
		'uci',
		`#!/bin/sh
marker="${mutationMarker}"
log_value="${log}"
case "$*" in
	'-q show firewall'|'-q show firewall.@zone[0]'|'-q -X show firewall.@zone[0]'|'-q show firewall.cfg01ab'|'-q -X show firewall.cfg01ab')
		# Disable captures the section identity before attempting the lock.
		section=cfg01ab
		[ "$*" != '-q show firewall' ] || section='@zone[0]'
		printf "firewall.%s=zone\\nfirewall.%s.name='wan'\\nfirewall.%s.network='wan'\\n" "$section" "$section" "$section"
		if [ -n "$log_value" ]; then
			printf "firewall.%s.log='%s'\\n" "$section" "$log_value"
		fi
		;;
	'-q get firewall.@zone[0]')
		printf 'zone\\n'
		;;
	'-q get firewall.@zone[0].name')
		printf 'wan\\n'
		;;
	'-q get firewall.@zone[0].network')
		printf 'wan\\n'
		;;
	'-q get firewall.@zone[0].log')
		printf '%s' "$log_value"
		;;
	'-q changes firewall')
		return 1
		;;
	'set firewall.'*|'delete firewall.'*|'commit firewall')
		printf '%s\\n' "$*" >>"$marker"
		return 0
		;;
	*)
		return 1
		;;
esac
`
	);
}

function testToggleLockFailed() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-391-lock-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-391-lock-work-'));
	const lockDir = path.join(work, 'lock');
	const lockFile = path.join(lockDir, 'logging.lock');
	const mutationMarker = path.join(work, 'uci-mutations');
	const nf = makeNfLogFixtures(work);
	fs.mkdirSync(lockDir, { recursive: true });
	fs.symlinkSync('/dev/null', lockFile);
	makeWanUciStub(stubDir, mutationMarker, '2');
	try {
		const env = {
			...process.env,
			PATH: `${stubDir}:/usr/bin:/bin`,
			FWLIVE_WAN_LOG_LOCK_FILE: lockFile,
			FWLIVE_NF_LOG_IPV4_PATH: nf.nfLog4,
			FWLIVE_NF_LOG_IPV6_PATH: nf.nfLog6,
			FWLIVE_IPV6_AVAILABLE_PATH: nf.inet6
		};
		for (const method of ['enable_wan_logging', 'disable_wan_logging']) {
			const raw = runCall(['call', method], { encoding: 'utf8', env });
			const res = JSON.parse(raw);
			assert.equal(res.ok, false, `[${method}] lock failure must not report success`);
			assertStructuredError(res, `${method}/lock_failed`);
			assert.equal(res.error, 'lock_failed');
			assert.equal(
				fs.existsSync(mutationMarker) ? fs.readFileSync(mutationMarker, 'utf8').trim() : '',
				'',
				`${method} must not stage or commit UCI on lock failure`
			);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testToggleBaselineSnapshotFailed() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-391-base-'));
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-391-base-work-'));
	const lockDir = path.join(work, 'lock');
	const lockFile = path.join(lockDir, 'logging.lock');
	const baselineDir = path.join(work, 'baseline');
	const baselineFile = path.join(baselineDir, 'wan-log-baseline');
	const mutationMarker = path.join(work, 'uci-mutations');
	const nf = makeNfLogFixtures(work);
	fs.mkdirSync(lockDir, { recursive: true });
	// A regular file at the directory path makes mkdir -p fail for every uid,
	// including root; DAC-based chmod failures do not reproduce under root.
	fs.writeFileSync(baselineDir, 'not a directory\n');
	makeWanUciStub(stubDir, mutationMarker, '');
	try {
		const env = {
			...process.env,
			PATH: `${stubDir}:/usr/bin:/bin`,
			FWLIVE_WAN_LOG_LOCK_FILE: lockFile,
			FWLIVE_WAN_LOG_BASELINE_FILE: baselineFile,
			FWLIVE_NF_LOG_IPV4_PATH: nf.nfLog4,
			FWLIVE_NF_LOG_IPV6_PATH: nf.nfLog6,
			FWLIVE_IPV6_AVAILABLE_PATH: nf.inet6
		};
		const raw = runCall(['call', 'enable_wan_logging'], { encoding: 'utf8', env });
		const res = JSON.parse(raw);
		assert.equal(res.ok, false, 'baseline snapshot failure must not report success');
		assertStructuredError(res, 'enable_wan_logging/baseline_snapshot_failed');
		assert.equal(res.error, 'baseline_snapshot_failed');
		assert.equal(
			fs.existsSync(mutationMarker) ? fs.readFileSync(mutationMarker, 'utf8').trim() : '',
			'',
			'enable must not stage or commit UCI when baseline snapshot fails'
		);
		assert.ok(
			!fs.existsSync(baselineFile),
			'baseline snapshot failure must not leave a partial baseline file'
		);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testToggleNoWanZone() {
	// uci returns no zones: both write-ACL methods must fail closed with
	// no_wan_zone before touching the lock. Pin the lock file path so the
	// pre-lock short-circuit is observable (any lock acquisition would
	// create the file).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-nowan-'));
	const lockDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-303-nowan-lock-'));
	const lockFile = path.join(lockDir, 'logging.lock');
	try {
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = {
			...process.env,
			PATH: `${stubDir}:/usr/bin:/bin`,
			FWLIVE_WAN_LOG_LOCK_FILE: lockFile
		};
		for (const method of ['enable_wan_logging', 'disable_wan_logging']) {
			const raw = runCall(['call', method], { encoding: 'utf8', env });
			const res = JSON.parse(raw);
			assert.equal(res.ok, false);
			assertStructuredError(res, `${method}/no_wan_zone`);
			assert.equal(res.error, 'no_wan_zone');
			assert.ok(
				!fs.existsSync(lockFile),
				`${method} must not touch the lock before finding a WAN zone`
			);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(lockDir, { recursive: true, force: true });
	}
}

if (process.argv[2] === '--logd-cut') {
	testPollAuthorizationFailure();
	testPollMessagesReceived();
	testPollUbusFailure();
	return;
}

testUnknownMethod();
testFilterErrorWhitelistMatchesFilter();
testAclMethodParity();
testRulesNoBackend();
testRulesNftAbsent();
testRemovedRulesmapIptablesCli();
testRulesNftDumpFailure();
testRulesNftListRulesetOnce();
testRulesNftParseNoPerLineSed();
testNftDumpFieldsTsvEscapeNoGsub();
testRulesOverflowStopsWithoutSecondDumpPass();
testRulesNoIptablesFallback();
testPollAuthorizationFailure();
testPollMessagesReceived();
testPollUbusFailure();
testDirectHelpersIgnoreTimeoutProvider();
testPollTruncatedFilterBodyIsFilterFailed();
testResolveBudgetIgnoresDateJump();
testLegacyFileByteLimitStatus();
testAdaptiveHotSurvivesFailedPoll();
testAdaptiveHotSurvivesFilterFailures();
testAdaptiveHotSurvivesUnavailableClock();
testAdaptiveSlowSuccessfulPollInduction();
testAdaptiveMissingMessagesReceivedIsUnhealthy();
testSummaryErrorValueDoesNotFailHealthGate();
testResolveJshnMissing();
testResolveJshnLibraryMissing();
testResolveNxdomainEmptyName();
testResolveBoundsNameLength();
testPollLinesJshnCauses();
testResolveSkipsNonStringAddresses();
testLoggingStatusNeverSilent();
testToggleNoWanZone();
testToggleLockFailed();
testToggleBaselineSnapshotFailed();

console.log('fwlive rpcd security: OK');
