#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const {
	DEFAULT_TIMEOUT_MS,
	execFileSync,
	spawn,
	spawnSync,
	withChildProcessTimeout
} = require('./lib/child-process-timeout');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { createFwliveView } = require('./lib/load-fwlive-view');

const ROOT = path.join(__dirname, '..');
const RPCD = path.join(ROOT,
	'openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive');
const FILTER_SH = path.join(ROOT,
	'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-log-filter.sh');
const LOGGING_SH = path.join(ROOT,
	'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh');

function makeStub(dir, name, content) {
	const p = path.join(dir, name);
	fs.writeFileSync(p, content, { mode: 0o755 });
}

// Host BusyBox standalone applets can bypass PATH. Override only when a
// test supplies an nslookup fixture; production invokes nslookup directly.
function busyboxRpcdArgs(rpcdPath, args, opts) {
	// Standalone BusyBox applets can bypass PATH; intercept only explicitly
	// supplied dependency fixtures while retaining the actual ash/plugin code.
	if (opts?.env?.FWLIVE_TEST_TEMP_FIXTURES === '1')
		return ['sh', '-eu', '-c', 'mktemp() { /usr/bin/env mktemp "$@"; }; rm() { /usr/bin/env rm "$@"; }; awk() { /usr/bin/env awk "$@"; }; . "$0"', rpcdPath, ...args];
	const firstPath = (opts?.env?.PATH || '').split(path.delimiter)[0];
	if (firstPath && fs.existsSync(path.join(firstPath, 'nslookup'))) {
		return ['sh', '-eu', '-c', 'nslookup() { /usr/bin/env nslookup "$@"; }; . "$0"', rpcdPath, ...args];
	}
	return ['sh', '-eu', rpcdPath, ...args];
}

function runRpcd(shell, args, opts, rpcdPath = RPCD) {
	if (shell === 'busybox') {
		for (const p of ['/usr/bin/busybox', '/bin/busybox', 'busybox']) {
			try {
				return execFileSync(p, busyboxRpcdArgs(rpcdPath, args, opts), opts);
			} catch (e) {
				if (e.code !== 'ENOENT') throw e;
			}
		}
		throw new Error('busybox not found for runRpcd');
	}
	// opts.env may restrict PATH (e.g. no_resolver probe); spawn dash by absolute path.
	for (const p of ['/bin/dash', '/usr/bin/dash', 'dash']) {
		try {
			return execFileSync(p, [rpcdPath, ...args], opts);
		} catch (e) {
			if (e.code !== 'ENOENT') throw e;
		}
	}
	throw new Error('dash not found for runRpcd');
}

function runPosixFile(shell, file, opts) {
	if (shell === 'busybox') {
		for (const p of ['/usr/bin/busybox', '/bin/busybox', 'busybox']) {
			try {
				return execFileSync(p, ['sh', file], opts);
			} catch (e) {
				if (e.code !== 'ENOENT') throw e;
			}
		}
		throw new Error('busybox not found for runPosixFile');
	}
	for (const p of ['/bin/dash', '/usr/bin/dash', 'dash']) {
		try {
			return execFileSync(p, [file], opts);
		} catch (e) {
			if (e.code !== 'ENOENT') throw e;
		}
	}
	throw new Error('dash not found for runPosixFile');
}

function runPosixC(shell, script, opts) {
	if (shell === 'busybox') {
		for (const p of ['/usr/bin/busybox', '/bin/busybox', 'busybox']) {
			try {
				return execFileSync(p, ['sh', '-c', script], opts);
			} catch (e) {
				if (e.code !== 'ENOENT') throw e;
			}
		}
		throw new Error('busybox not found for runPosixC');
	}
	for (const p of ['/bin/dash', '/usr/bin/dash', 'dash']) {
		try {
			return execFileSync(p, ['-c', script], opts);
		} catch (e) {
			if (e.code !== 'ENOENT') throw e;
		}
	}
	throw new Error('dash not found for runPosixC');
}

function resetCalled(stubDir) {
	try { fs.unlinkSync(path.join(stubDir, 'called')); } catch { /* absent */ }
}

function readCalled(stubDir) {
	return fs.readFileSync(path.join(stubDir, 'called'), 'utf8');
}

function hostCommand(name) {
	const out = execFileSync('/bin/sh', ['-c', 'command -v "$1"', 'sh', name], {
		encoding: 'utf8',
	}).trim();
	assert.ok(out, `need host ${name} to exec from PATH stub`);
	return out;
}

function runWithShell(shell, env, rpcdPath) {
	// shell is 'dash' or 'busybox' (busybox needs 'sh' arg)
	return runRpcd(shell, ['call', 'rules'], { encoding: 'utf8', env }, rpcdPath);
}

let _posixShells;
function posixShells() {
	if (_posixShells) return _posixShells;
	const found = [];
	for (const name of ['dash', 'busybox']) {
		try {
			if (name === 'busybox') {
				execFileSync('busybox', ['sh', '-c', 'exit 0']);
			} else {
				execFileSync(name, ['-c', 'exit 0']);
			}
			found.push(name);
		} catch (e) {
			if (e.code !== 'ENOENT') throw e;
		}
	}
	assert.ok(found.length > 0, 'need dash or busybox on PATH for POSIX coverage');
	_posixShells = found;
	return found;
}

function busyboxHonorsPath(cmd) {
	let probe;
	try {
		probe = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-bbpath-'));
		makeStub(probe, cmd, '#!/bin/sh\necho STUB_RAN\nexit 0\n');
		const out = execFileSync('busybox', ['sh', '-c', `${cmd} 192.0.2.1`], {
			encoding: 'utf8',
			stdio: ['ignore', 'pipe', 'ignore'],
			env: { ...process.env, PATH: `${probe}:${process.env.PATH}` },
		});
		return out.includes('STUB_RAN');
	} catch (e) {
		if (e.code === 'ENOENT') return false;
		return false;
	} finally {
		if (probe) fs.rmSync(probe, { recursive: true, force: true });
	}
}

function pathHonouringShells(cmd) {
	const shells = posixShells().filter((s) => s !== 'busybox' || busyboxHonorsPath(cmd));
	assert.ok(shells.length > 0, `need a PATH-honouring POSIX shell for ${cmd} stub`);
	return shells;
}

function stubPathEnv(stubDir) {
	return { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
}

function installNftUciStubs(stubDir) {
	makeStub(stubDir, 'nft', `#!/bin/sh
[ "$1" = list ] && [ "$2" = ruleset ] || exit 1
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "fwlive-ssh" comment "!fw4: Allow-SSH"
	}
}
EOF
`);
	makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
}

function assertNftSshRules(shell, raw) {
	const res = JSON.parse(raw);
	assert.equal(res.backend, 'nft', `[${shell}] backend should be nft`);
	assert.equal(res.rules['fwlive-ssh'], 'Allow-SSH', `[${shell}] fwlive-ssh`);
}

async function testProductionNft() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-nft-'));
	try {
		// Stub nft with a multiword prefix and fw4 comment; the rules map strips the trailing colon and space.
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "fwlive-ssh" comment "!fw4: Allow-SSH"
	}
	chain forward {
		log prefix "My Prefix: " comment "!fw4: Allow-DNS"
	}
}
EOF
else
	exit 1
fi
`);
		// stub uci to return empty (no extra rules)
		makeStub(stubDir, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		const shells = posixShells();
		for (const shell of shells) {
			let raw;
			try {
				raw = runWithShell(shell, env);
			} catch (e) {
				// if shell not available, skip
				if (e.code === 'ENOENT') continue;
				throw e;
			}
			const res = JSON.parse(raw);
			assert.equal(res.backend, 'nft', `[${shell}] backend should be nft`);
			// log prefix labels must reach OUT (catches pipeline-subshell discard; only uci would survive)
			assert.equal(res.rules['fwlive-ssh'], 'Allow-SSH', `[${shell}] fwlive-ssh prefix should map to Allow-SSH`);
			assert.equal(res.rules['My Prefix'], 'Allow-DNS', `[${shell}] My Prefix should map`);
			// slug for "My Prefix" is "my-prefix" (catches missing slug emission)
			assert.equal(res.rules['my-prefix'], 'Allow-DNS', `[${shell}] my-prefix slug`);
			const capturedRow = {
				id: 516,
				time: 946684800015,
				msg: '[   14.808451] My Prefix: IN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 LEN=84 PROTO=ICMP TYPE=8 CODE=0'
			};
			const { view } = createFwliveView({ rpcMocks: {
				'fwlive.rules': async () => res,
				'fwlive.poll': async () => ({ log: [capturedRow] })
			} });
			await view.loadRulesMap();
			await view.fetchEntries();
			assert.equal(view.entries[0]?.rule_label, 'Allow-DNS', `[${shell}] Rule column resolves the complete prefix`);
			// raw JSON duplicate check: fwlive-ssh slug == raw so only one key (catches unconditional slug add)
			const cnt = (raw.match(/"fwlive-ssh":/g) || []).length;
			assert.equal(cnt, 1, `[${shell}] raw duplicate fwlive-ssh should be 1, got ${cnt} in ${raw}`);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testNftPrefixNormalization() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-nft-norm-'));
	try {
		// fw4 conventionally emits log prefix "name " with trailing space, and some legacy "name:"
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "fwlive-ssh " comment "!fw4: Allow-SSH"
		log prefix "fwlive-colon:" comment "!fw4: Allow-Colon"
		log prefix "fwlive-lan "
		log prefix "fwlive-trim: "
		comment "!fw4: MyCustomRule"
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		const shells = posixShells();
		for (const shell of shells) {
			let raw;
			try {
				raw = runWithShell(shell, env);
			} catch (e) {
				if (e.code === 'ENOENT') continue;
				throw e;
			}
			const res = JSON.parse(raw);
			assert.equal(res.backend, 'nft', `[${shell}] backend should be nft`);
			// Exact key contract the client uses via parseRuleHint() — must be normalized (catches single-colon strip)
			assert.equal(res.rules['fwlive-ssh'], 'Allow-SSH', `[${shell}] trailing-space nft prefix must normalize to fwlive-ssh`);
			assert.equal(res.rules['fwlive-ssh '], undefined, `[${shell}] buggy trailing-space key must not exist`);
			assert.equal(res.rules['fwlive-ssh-'], undefined, `[${shell}] buggy slug from trailing space must not exist`);
			assert.equal(res.rules['fwlive-colon'], 'Allow-Colon', `[${shell}] trailing-colon nft prefix must normalize to fwlive-colon`);
			assert.equal(res.rules['fwlive-colon:'], undefined, `[${shell}] buggy colon key must not exist`);
			// Cosmetic values must not keep trailing space either (catches normalize only raw key)
			assert.equal(res.rules['fwlive-lan'], 'fwlive lan', `[${shell}] cosmetic fwlive-lan must be trimmed`);
			assert.equal(res.rules['fwlive-lan '], undefined, `[${shell}] cosmetic trailing-space key must not exist`);
			assert.equal(res.rules['fwlive-lan-'], undefined, `[${shell}] cosmetic buggy slug must not exist`);
			assert.equal(res.rules['fwlive-trim'], 'fwlive trim', `[${shell}] cosmetic colon+space must normalize`);
			// fw4 comment-derived case must keep working (catches regression in comment path)
			assert.equal(res.rules['MyCustomRule'], 'MyCustomRule', `[${shell}] fw4 comment-derived label must map`);
			// raw JSON must not contain buggy keys at all
			assert.equal((raw.match(/"fwlive-ssh "/g) || []).length, 0, `[${shell}] raw must not contain buggy trailing-space key`);
			assert.equal((raw.match(/"fwlive-colon:"/g) || []).length, 0, `[${shell}] raw must not contain buggy colon key`);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testDashFlagUnlabeledPrefix() {
	// echo -n / -E swallows the prefix; the unlabeled log prefix must stay a hint.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-dash-prefix-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "-n "
		log prefix "-E "
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try {
				raw = runWithShell(shell, env);
			} catch (e) {
				if (e.code === 'ENOENT') continue;
				throw e;
			}
			const res = JSON.parse(raw);
			assert.equal(res.rules['-n'], ' n', `[${shell}] unlabeled -n prefix must stay a rules hint`);
			assert.equal(res.rules['-E'], ' E', `[${shell}] unlabeled -E prefix must stay a rules hint`);
			assert.equal(res.rules['-e'], ' E', `[${shell}] unlabeled -E prefix must also map its slug`);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function testDuplicateKeys() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-dup-'));
	try {
		// prefix already lowercase hyphen-only -> slug == raw -> should not duplicate key in raw JSON
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "fwlive-wan"
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		const shells = posixShells();
		for (const shell of shells) {
			let raw;
			try {
				raw = runWithShell(shell, env);
			} catch (e) {
				if (e.code === 'ENOENT') continue;
				throw e;
			}
			const res = JSON.parse(raw);
			// both lookups must resolve (catches missing raw or slug)
			assert.equal(res.rules['fwlive-wan'], 'fwlive wan', `[${shell}] raw lookup`);
			// slug is same as raw, so same value, but we check raw JSON string has no duplicate key (catches unconditional slug emit)
			const count = (raw.match(/"fwlive-wan":/g) || []).length;
			assert.equal(count, 1, `[${shell}] duplicate key fwlive-wan should appear exactly once, got ${count} in ${raw}`);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

// --- New tests for R3 findings ---

function testIdempotentNormalization() {
	// Prefix normalization must be idempotent and strip all
	// trailing colons/spaces in any interleaving (foo:: , foo: : , etc.).
	const cases = [
		{ raw: 'zz::', expect: 'zz' },
		{ raw: 'foo:: ', expect: 'foo' },
	];
	for (const c of cases) {
		const stubNft = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-xnft-'));
		try {
			makeStub(stubNft, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "${c.raw}"
	}
}
EOF
else
	exit 1
fi
`);
			makeStub(stubNft, 'uci', `#!/bin/sh
exit 0
`);
			const env = { ...process.env, PATH: `${stubNft}:${process.env.PATH}` };
			for (const shell of posixShells()) {
				let raw;
				try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
				const res = JSON.parse(raw);
				assert.equal(res.rules[c.expect], c.expect.split('-').join(' '), `[${shell}] nft ${c.raw} -> ${c.expect}`);
				assert.equal(res.rules[c.raw], undefined, `[${shell}] nft buggy key ${c.raw} must not exist`);
				assert.equal((raw.match(new RegExp('"' + c.expect.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '":')) || []).length, 1, `[${shell}] nft raw should have exactly one ${c.expect}`);
			}
		} finally { fs.rmSync(stubNft, { recursive: true, force: true }); }
	}
}

function testEmptyPrefixGuard() {
	// ":::" and variants normalize to empty and must not be added (guard fires)
	// Without idempotent normalize, ":::" -> "::" (non-empty) and junk key emitted.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-empty-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix ":::"
		log prefix "::"
		log prefix ":"
		log prefix "valid:: "
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			// catches junk "::" key surviving single-pass normalize
			assert.equal(res.rules['::'], undefined, `[${shell}] empty guard: :: must not exist`);
			assert.equal(res.rules[':'], undefined, `[${shell}] empty guard: : must not exist`);
			assert.equal(res.rules[':::' ], undefined, `[${shell}] empty guard: ::: must not exist`);
			assert.equal(res.rules[''], undefined, `[${shell}] empty key must not exist`);
			assert.equal(res.rules['valid'], 'valid', `[${shell}] valid:: must normalize to valid`);
			// raw must not contain junk keys
			assert.equal((raw.match(/"::":/g) || []).length, 0, `[${shell}] raw must not contain "::"`);
			assert.equal((raw.match(/":::"/g) || []).length, 0, `[${shell}] raw must not contain ":::"`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testUciStreamMergeAndCollision() {
	// 1. UCI + stream merge: both contribute distinct keys
	// 2. Collision: UCI authoritative name wins over log-prefix (first-wins)
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-ucimix-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "foo-bar"
		log prefix "nft-only"
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
		if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
			echo "firewall.@rule[0].name='foo-bar'"
			echo "firewall.@rule[1].name='uci-only'"
			echo "firewall.allow-ssh=rule"
			echo "firewall.allow-ssh.name='Allow-SSH'"
		else
			exit 0
fi
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			// merge: uci-only must be present (catches lost UCI when fragment overwrote)
			assert.equal(res.truncated, false, `[${shell}] ordinary rules reply has explicit false truncation`);
			assert.equal(res.error, undefined);
			assert.equal(res.rules['uci-only'], 'uci-only', `[${shell}] uci+stream merge: uci-only present`);
			assert.equal(res.rules['Allow-SSH'], 'Allow-SSH', `[${shell}] named UCI rule present`);
			// merge: nft-only must be present (catches subshell discard)
			assert.equal(res.rules['nft-only'], 'nft only', `[${shell}] uci+stream merge: nft-only present`);
			// collision: foo-bar from UCI vs nft log prefix foo-bar -> single key (catches naive case "$OUT" *"$key"*)
			const cnt = (raw.match(/"foo-bar":/g) || []).length;
			assert.equal(cnt, 1, `[${shell}] collision foo-bar must appear once, got ${cnt} in ${raw}`);
			// first-wins: UCI value wins over cosmetic nft label
			assert.equal(res.rules['foo-bar'], 'foo-bar', `[${shell}] first-wins UCI must win over nft cosmetic`);
			// also ensure value collision on "see foo" does not false-positive (regression for naive substring check)
			// foo inside value "see foo" must not hide missing key
			assert.equal(res.rules['foo'], undefined, `[${shell}] foo should not exist as key just because value contains foo`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }

	// Additional collision via slug: UCI name 'Foo_Bar' -> slug foo-bar collides with nft prefix foo-bar
	const stubDir2 = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-slugcoll-'));
	try {
		makeStub(stubDir2, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 { chain input { log prefix "foo-bar" } }
EOF
else
	exit 1
fi
`);
		makeStub(stubDir2, 'uci', `#!/bin/sh
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	echo "firewall.@rule[0].name='Foo_Bar'"
else
	exit 0
fi
`);
		const env = { ...process.env, PATH: `${stubDir2}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const cnt = (raw.match(/"foo-bar":/g) || []).length;
			// catches duplicate via slug collision (Foo_Bar slug == foo-bar)
			assert.equal(cnt, 1, `[${shell}] slug collision foo-bar must be 1, got ${cnt} in ${raw}`);
			// ensure Foo_Bar still present as raw UCI key plus deduped slug not duplicated
			const res = JSON.parse(raw);
			assert.equal(res.rules['Foo_Bar'], 'Foo_Bar', `[${shell}] UCI raw Foo_Bar present`);
		}
	} finally { fs.rmSync(stubDir2, { recursive: true, force: true }); }

	// Substring safety: "foo" vs "foobar" must not false-positive (naive *"$key"* would)
	const stubDir3 = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-substr-'));
	try {
		makeStub(stubDir3, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input { log prefix "foobar" }
	chain forward { log prefix "foo" }
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir3, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir3}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			// both keys must coexist (catches naive *foo* matching foobar)
			assert.equal(res.rules['foobar'], 'foobar', `[${shell}] foobar present`);
			assert.equal(res.rules['foo'], 'foo', `[${shell}] foo present alongside foobar`);
			assert.equal((raw.match(/"foo":/g) || []).length, 1, `[${shell}] foo raw count 1`);
			assert.equal((raw.match(/"foobar":/g) || []).length, 1, `[${shell}] foobar raw count 1`);
		}
	} finally { fs.rmSync(stubDir3, { recursive: true, force: true }); }
}

function testPollClampLinesContract() {
	// Verify poll_clamp_lines validates non-digit input (was trust-caller before)
	const shells = posixShells();
	for (const shell of shells) {
		function runClamp(val) {
			if (shell === 'busybox') {
				return execFileSync('busybox', ['sh', RPCD, '__poll_clamp', val], { encoding: 'utf8' }).trim();
			}
			return execFileSync(shell, [RPCD, '__poll_clamp', val], { encoding: 'utf8' }).trim();
		}
		try {
			const nonDigit = runClamp('12x');
			assert.equal(nonDigit, '50', `[${shell}] poll_clamp_lines 12x must return 50, got ${nonDigit} (catches trust-caller validation)`);
			const abc = runClamp('abc');
			assert.equal(abc, '50', `[${shell}] poll_clamp_lines abc must return 50`);
			const empty = runClamp('');
			assert.equal(empty, '50', `[${shell}] poll_clamp_lines empty must return 50`);
			// also verify the six digit cases still hold via __poll_clamp (catches regression in length check)
			const v50 = runClamp('0000000500');
			assert.equal(v50, '500', `[${shell}] 0000000500 -> 500`);
			const zero = runClamp('0');
			assert.equal(zero, '50', `[${shell}] 0 -> 50`);
		} catch (e) {
			if (e.code === 'ENOENT') continue;
			throw e;
		}
	}
}

function testNoMktempGracefulDegradation() {
	// Security property: rules map must not write to a predictable path
	// when mktemp is absent. With mktemp missing/failing, the helper must
	// return empty and the backend enrichment is skipped -- but UCI names
	// and backend detection must still return well-formed JSON and no
	// /tmp/fwlive-* file may appear. The old
	//   mktemp ... || mktemp ... || printf '/tmp/fwlive-nft-%s' "$$"
	// fallback would have written through a symlink at that predictable
	// path as root. Assertions below catch:
	//  1. well-formed JSON + backend + uci still present => catch missing
	//     graceful-degradation (method failing or malformed JSON when mktemp
	//     absent).
	//  2. no /tmp/fwlive-* file after call => catch predictable-path write
	//     (the symlink arbitrary-write primitive).
	//  3. nft-derived key absent => catch fallback that still wrote the
	//     ruleset dump to a fixed path instead of skipping enrichment.
	const shells = posixShells();
	// Ubuntu BusyBox ash can be built with standalone applets, so `mktemp`
	// inside `busybox sh` ignores PATH. Skip that shell when the stub
	// cannot actually hide mktemp (dash still covers the helper).
	let busyboxHonorsPath = true;
	try {
		const probe = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-mkprobe-'));
		try {
			makeStub(probe, 'mktemp', '#!/bin/sh\nexit 127\n');
			execFileSync('busybox', ['sh', '-c', 'mktemp "' + probe.replace(/"/g, '') + '/fwlive-probe.XXXXXX"'], {
				env: { ...process.env, PATH: `${probe}:${process.env.PATH}` },
				stdio: 'ignore',
			});
			busyboxHonorsPath = false;
		} catch (e) {
			if (e.code === 'ENOENT') busyboxHonorsPath = false;
		} finally {
			fs.rmSync(probe, { recursive: true, force: true });
		}
	} catch { /* probe setup failed; try busybox anyway */ }
	const runnable = shells.filter((s) => s !== 'busybox' || busyboxHonorsPath);
	assert.ok(runnable.length > 0, 'need a PATH-honouring POSIX shell for mktemp degradation');
	let ran = 0;
	for (const shell of runnable) {
		const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-nomktemp-'));
		const cookie = path.basename(stubDir).slice('fwlive-stub-nomktemp-'.length);
		const fixtureLibexec = path.join(stubDir, 'libexec');
		fs.cpSync(path.dirname(path.dirname(RPCD)), fixtureLibexec, { recursive: true });
		const fixtureRpcd = path.join(fixtureLibexec, 'rpcd', 'fwlive');
		fs.writeFileSync(fixtureRpcd, fs.readFileSync(fixtureRpcd, 'utf8')
			.replace(/fwlive-(nft|ipt|ip6t)/g, 'fwlive-' + cookie + '-$1'));
		try {
			// nft would emit a prefix that would appear if temp file were used
			makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "should-not-appear"
	}
}
EOF
else
	exit 1
fi
`);
			makeStub(stubDir, 'uci', `#!/bin/sh
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	echo "firewall.@rule[0].name='uci-keep'"
	echo "firewall.@rule[1].name='another-rule'"
else
	exit 0
fi
`);
			// shadow mktemp with a failing stub so both helper attempts fail
			// (simulates mktemp absent from PATH; real mktemp still on PATH
			// but shadowed at the front, so helper's  mktemp ... || mktemp
			// both hit this failing stub)
			makeStub(stubDir, 'mktemp', `#!/bin/sh
echo "mktemp shadow: absent" >&2
exit 127
`);
			const listTemps = () => {
				try {
					return execFileSync('sh', ['-c',
						'ls -1 /tmp/fwlive-' + cookie + '-* 2>/dev/null || true'],
						{ encoding: 'utf8' }).trim().split('\n').filter(Boolean);
				} catch { return []; }
			};
			const before = new Set(listTemps());
			const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
			let raw;
			try {
				raw = runWithShell(shell, env, fixtureRpcd);
			} catch (e) {
				if (e.code === 'ENOENT') continue;
				throw e;
			}
			ran++;
			// well-formed JSON and backend + UCI names must still be present
			let res;
			try { res = JSON.parse(raw); } catch (e) { throw new Error(`[${shell}] JSON malformed when mktemp absent: ${raw}: ${e.message}`); }
			assert.equal(res.backend, 'nft', `[${shell}] backend should still be nft when mktemp absent`);
			assert.equal(res.truncated, false, `[${shell}] uncapped UCI map must not be truncated`);
			assert.equal(res.error, 'mktemp_failed', `[${shell}] mktemp skip must surface error (#231)`);
			assert.equal(res.rules['uci-keep'], 'uci-keep', `[${shell}] uci-keep must survive mktemp absent (graceful degradation)`);
			assert.equal(res.rules['another-rule'], 'another-rule', `[${shell}] another-rule must survive`);
			// nft-derived enrichment must be skipped (no temp file to parse)
			assert.equal(res.rules['should-not-appear'], undefined, `[${shell}] nft enrichment must be skipped when mktemp absent, not written via fixed path`);
			// The fixture's unique prefix excludes peer shards while retaining
			// the production tempfile logic, including predictable fallbacks.
			const created = listTemps().filter((f) => !before.has(f));
			assert.equal(created.length, 0, `[${shell}] no new test-scoped temp file when mktemp absent, got: ${created.join(' ')}`);
			// raw JSON must not contain the nft key at all
			assert.equal((raw.match(/"should-not-appear"/g) || []).length, 0, `[${shell}] raw must not contain should-not-appear`);
		} finally {
			fs.rmSync(stubDir, { recursive: true, force: true });
		}
	}
	assert.ok(ran > 0, 'mktemp degradation must run under at least one POSIX shell');
}

function testTsvAwkFailureKeepsStructuredReply() {
	// #664: nft_dump_fields awk under set -eu must not abort call rules.
	// A failing awk is tsv_failed + UCI-only rules, never empty stdout.
	const nftDump = `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "should-not-appear" comment "!fw4: From-nft"
	}
}
EOF
else
	exit 1
fi
`;
	const uciDump = `#!/bin/sh
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	echo "firewall.@rule[0].name='uci-keep'"
else
	exit 0
fi
`;
	let ran = 0;
	const realAwk = hostCommand('awk');
	for (const shell of pathHonouringShells('awk')) {
		const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-tsv-awk-'));
		try {
			makeStub(stubDir, 'nft', nftDump);
			makeStub(stubDir, 'uci', uciDump);
			makeStub(stubDir, 'awk', `#!/bin/sh
for arg in "$@"; do
	case "$arg" in
		*'quoted_at'*)
			echo "awk stub fail" >&2
			exit 7
			;;
	esac
done
exec "${realAwk}" "$@"
`);
			const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
			let raw;
			try {
				raw = runWithShell(shell, env);
			} catch (e) {
				if (e.code === 'ENOENT') continue;
				throw new Error(`[${shell}] call rules aborted on awk failure: ${e.stdout || ''} ${e.stderr || ''} ${e.message}`);
			}
			ran++;
			let res;
			try {
				res = JSON.parse(raw);
			} catch (e) {
				throw new Error(`[${shell}] JSON malformed when awk fails: ${raw}: ${e.message}`);
			}
			assert.equal(res.backend, 'nft', `[${shell}] backend stays nft when TSV awk fails`);
			assert.equal(res.truncated, false, `[${shell}] uncapped UCI map must not be truncated`);
			assert.equal(res.error, 'tsv_failed', `[${shell}] awk failure must surface tsv_failed`);
			assert.equal(res.rules['uci-keep'], 'uci-keep', `[${shell}] UCI names survive TSV awk failure`);
			assert.equal(res.rules['should-not-appear'], undefined, `[${shell}] nft enrichment must be skipped when awk fails`);
			assert.equal((raw.match(/"should-not-appear"/g) || []).length, 0,
				`[${shell}] raw must not contain nft prefix after awk failure`);
		} finally {
			fs.rmSync(stubDir, { recursive: true, force: true });
		}
	}
	assert.ok(ran > 0, 'tsv awk degradation must run under at least one POSIX shell');
}


function testGlobMetacharDedup() {
	// BLOCKER r5: quoted+escaped dedup missed glob keys (foo*, a*b[?c). Must be single key in raw JSON.
	// Also verifies literal match: a*b[?c must not wildcard-match aXYZbYc.
	const cases = [
		{ raw: 'foo*', label: 'FooStar' },
		{ raw: 'a*b[?c', label: 'GlobKey' },
	];
	for (const c of cases) {
		const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-glob-'));
		try {
			makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "${c.raw}" comment "!fw4: ${c.label}"
		log prefix "${c.raw}"
	}
}
EOF
else
	exit 1
fi
`);
			makeStub(stubDir, 'uci', `#!/bin/sh
exit 0
`);
			const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
			for (const shell of posixShells()) {
				let raw;
				try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
				const res = JSON.parse(raw);
				// dedup: glob key must appear once in raw JSON (catches quoted+escaped miss)
				const esc = c.raw.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
				const cnt = (raw.match(new RegExp('"' + esc + '":', 'g')) || []).length;
				assert.equal(cnt, 1, `[${shell}] glob dedup ${c.raw} must appear once, got ${cnt} in ${raw}`);
				assert.equal(res.rules[c.raw], c.label, `[${shell}] glob key ${c.raw} present`);
			}
		} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
	}

	// Literal wildcard safety: a*b[?c must coexist with aXYZbYc (not wildcard-matched)
	const stubDir2 = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-glob2-'));
	try {
		makeStub(stubDir2, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "a*b[?c"
		log prefix "aXYZbYc"
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir2, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir2}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.rules['a*b[?c'], 'a*b[?c'.split('-').join(' '), `[${shell}] literal glob key a*b[?c present`);
			// note: cosmetic normalizes '-' -> ' ', but * [ ? stay; check value is cosmetic
			assert.equal(res.rules['aXYZbYc'], 'aXYZbYc', `[${shell}] aXYZbYc must coexist with a*b[?c (literal, not wildcard)`);
			assert.equal((raw.match(/"a\*b\[\?c":/g) || []).length, 1, `[${shell}] raw a*b[?c count 1`);
			assert.equal((raw.match(/"aXYZbYc":/g) || []).length, 1, `[${shell}] raw aXYZbYc count 1`);
		}
	} finally { fs.rmSync(stubDir2, { recursive: true, force: true }); }
}

function testTmpDirSticky() {
	execFileSync(RPCD, ['__tmp_dir_ok']);
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-tmpok-'));
	const link = `${dir}-link`;
	try {
		fs.chmodSync(dir, 0o777);
		let failed = false;
		try {
			execFileSync(RPCD, ['__tmp_dir_ok', dir], { stdio: 'ignore' });
		} catch (e) {
			failed = e.status !== 0;
		}
		assert.equal(failed, true, '0777 without sticky must fail');

		fs.chmodSync(dir, 0o1777);
		execFileSync(RPCD, ['__tmp_dir_ok', dir]);

		fs.symlinkSync(dir, link);
		failed = false;
		try {
			execFileSync(RPCD, ['__tmp_dir_ok', link], { stdio: 'ignore' });
		} catch (e) {
			failed = e.status !== 0;
		}
		assert.equal(failed, true, 'symlink dump dir must fail');
	} finally {
		try { fs.unlinkSync(link); } catch { /* absent */ }
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

function testTmpDirStickyBusybox() {
	if (!posixShells().includes('busybox')) return;
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-busybox-tmpok-'));
	const link = dir + '-link';
	try {
		let failed = false;
		fs.chmodSync(dir, 0o777);
		try {
			runRpcd('busybox', ['__tmp_dir_ok', dir], { stdio: 'ignore' });
		} catch (e) {
			failed = e.status !== 0;
		}
		assert.equal(failed, true, 'busybox 0777 without sticky must fail');
		fs.chmodSync(dir, 0o1777);
		runRpcd('busybox', ['__tmp_dir_ok', dir]);
		fs.symlinkSync(dir, link);
		failed = false;
		try {
			runRpcd('busybox', ['__tmp_dir_ok', link], { stdio: 'ignore' });
		} catch (e) {
			failed = e.status !== 0;
		}
		assert.equal(failed, true, 'busybox symlink dump dir must fail');
	} finally {
		try { fs.unlinkSync(link); } catch { /* absent */ }
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

function testUciWhitespaceNames() {
	// #226: "My Rule" must not word-split into My/Rule junk keys, and must
	// not shadow a real rule named Rule. Space-containing names are skipped
	// (parseRuleHint cannot match them).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-ws-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	echo "firewall.@rule[0].name='My Rule'"
	echo "firewall.@rule[1].name='Rule'"
	echo "firewall.@rule[2].name='Allow-SSH'"
else
	exit 0
fi
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.rules['My'], undefined, `[${shell}] fragment My must not exist`);
			assert.equal(res.rules['my'], undefined, `[${shell}] fragment my must not exist`);
			assert.equal(res.rules['My Rule'], undefined, `[${shell}] space-containing name is skipped`);
			assert.equal(res.rules['Rule'], 'Rule', `[${shell}] real Rule must not be shadowed`);
			assert.equal(res.rules['rule'], 'Rule', `[${shell}] Rule slug present`);
			assert.equal(res.rules['Allow-SSH'], 'Allow-SSH', `[${shell}] Allow-SSH kept`);
			assert.equal((raw.match(/"My":/g) || []).length, 0, `[${shell}] raw must not contain My`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testUciStyleNameCharset() {
	// #615: both UCI and nft comment labels admit non-empty [A-Za-z0-9_-]+
	// on the whole string. First-char-ok / later-char-illegal names must not
	// become map keys (the old [!class]* glob accepted them).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-uci-cs-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "later-dollar" comment "!fw4: rule$x"
		log prefix "later-semi" comment "!fw4: rule;id"
		log prefix "lead-hyphen" comment "!fw4: -lead"
		log prefix "ok-rule" comment "!fw4: Rule"
		log prefix "underscore-ok" comment "!fw4: Rule_1"
		log prefix "dot-bad" comment "!fw4: Rule.1"
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	cat <<'UCI'
firewall.@rule[0].name='Rule'
firewall.@rule[1].name='My Rule'
firewall.@rule[2].name='rule$x'
firewall.@rule[3].name='rule;id'
firewall.@rule[4].name='-lead'
firewall.@rule[5].name=''
firewall.@rule[6].name='Rule_1'
firewall.@rule[7].name='Rule.1'
UCI
else
	exit 0
fi
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.rules['Rule'], 'Rule', `[${shell}] Rule is in the admitted charset`);
			assert.equal(res.rules['My Rule'], undefined, `[${shell}] space-containing name is skipped`);
			assert.equal(res.rules['rule$x'], undefined, `[${shell}] later-char $ must not be a map key`);
			assert.equal(res.rules['rule;id'], undefined, `[${shell}] later-char ; must not be a map key`);
			assert.equal(res.rules['-lead'], '-lead', `[${shell}] leading hyphen is in the charset`);
			assert.equal(res.rules[''], undefined, `[${shell}] empty name is skipped`);
			assert.equal(res.rules['Rule_1'], 'Rule_1', `[${shell}] UCI underscore and digit are in the charset`);
			assert.equal(res.rules['rule-1'], 'Rule_1', `[${shell}] UCI slug retains underscore-to-hyphen mapping`);
			assert.equal(res.rules['Rule.1'], undefined, `[${shell}] UCI dot is outside the charset`);
			assert.equal(res.rules['later-dollar'], 'later dollar',
				`[${shell}] !fw4: rule$x must not label; got ${JSON.stringify(res.rules['later-dollar'])}`);
			assert.equal(res.rules['later-semi'], 'later semi',
				`[${shell}] !fw4: rule;id must not label; got ${JSON.stringify(res.rules['later-semi'])}`);
			assert.equal(res.rules['lead-hyphen'], '-lead', `[${shell}] !fw4: -lead is an admitted suffix`);
			assert.equal(res.rules['ok-rule'], 'Rule', `[${shell}] !fw4: Rule is an admitted suffix`);
			assert.equal(res.rules['underscore-ok'], 'Rule_1', `[${shell}] !fw4: underscore and digit are in the charset`);
			assert.equal(res.rules['dot-bad'], 'dot bad', `[${shell}] !fw4: dot is outside the charset`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testResolveNslookup() {
	const bindOut = 'Server: 127.0.0.1\nAddress: 127.0.0.1:53\n\n1.2.0.192.in-addr.arpa\tname = ptr.example.';
	let got = execFileSync(RPCD, ['__parse_nslookup', bindOut], { encoding: 'utf8' }).trim();
	assert.equal(got, 'ptr.example', 'bind-style name = host');

	const bbOut = 'Server:\t\t127.0.0.1\nAddress:\t127.0.0.1:53\n\nAddress 1: 192.0.2.1 ptr.example.';
	got = execFileSync(RPCD, ['__parse_nslookup', bbOut], { encoding: 'utf8' }).trim();
	assert.equal(got, 'ptr.example', 'busybox Address N: ip host');

	const miniOut = 'Server: 192.168.1.1\nAddress 1: 192.168.1.1 router.lan\n\nName: 8.8.8.8\nAddress 1: 8.8.8.8 dns.google';
	got = execFileSync(RPCD, ['__parse_nslookup', miniOut], { encoding: 'utf8' }).trim();
	assert.equal(got, 'dns.google', 'mini nslookup must skip resolver Address N');

	let emptyStatus = 0;
	try {
		got = execFileSync(RPCD, ['__parse_nslookup', 'Server: 127.0.0.1\nAddress: 127.0.0.1:53'], { encoding: 'utf8' }).trim();
	} catch (e) {
		emptyStatus = e.status;
		got = String(e.stdout || '').trim();
	}
	assert.equal(got, '', 'server-only is not a name');
	assert.equal(emptyStatus, 1, 'empty parse must fail');

	function parseNslookup(input) {
		try {
			return {
				got: execFileSync(RPCD, ['__parse_nslookup', input], { encoding: 'utf8' }).trim(),
				status: 0,
			};
		} catch (e) {
			return { got: String(e.stdout || '').trim(), status: e.status };
		}
	}
	let parsed = parseNslookup('hostname = evil.example.');
	assert.equal(parsed.got, '', 'hostname = is not a PTR name field');
	assert.equal(parsed.status, 1, 'hostname = parse must fail');
	parsed = parseNslookup('domain name = other.example.');
	assert.equal(parsed.got, '', 'domain name = is not a PTR name field');
	assert.equal(parsed.status, 1, 'domain name = parse must fail');
	parsed = parseNslookup('domain  name = two.example.');
	assert.equal(parsed.got, '', 'domain  name = (repeated space) is not a PTR name field');
	assert.equal(parsed.status, 1, 'domain  name = parse must fail');
	parsed = parseNslookup('domain\t name = tab.example.');
	assert.equal(parsed.got, '', 'domain<tab> name = is not a PTR name field');
	assert.equal(parsed.status, 1, 'domain tab-space name = parse must fail');
	parsed = parseNslookup('8.8.8.8.in-addr.arpa\tname = dns.google.');
	assert.equal(parsed.got, 'dns.google', 'bind-style name = still parses');
	assert.equal(parsed.status, 0, 'bind-style name = must succeed');
	parsed = parseNslookup('name = dns.google. hostname = evil.example.');
	assert.equal(parsed.got, 'dns.google', 'standalone name = must beat hostname =');
	assert.equal(parsed.status, 0, 'standalone name = must succeed');
	const rfc2317 = 'Server:\t\t127.0.0.1\nAddress:\t127.0.0.1:53\n\nNon-authoritative answer:\n37.191.152.204.in-addr.arpa\tcanonical name = 37.32-27.191.152.204.in-addr.arpa\n37.32-27.191.152.204.in-addr.arpa\tname = zeus-pub2.kernel.org';
	parsed = parseNslookup(rfc2317);
	assert.equal(parsed.got, 'zeus-pub2.kernel.org', 'RFC 2317 PTR must beat canonical name');
	assert.equal(parsed.status, 0, 'RFC 2317 PTR must succeed');
	parsed = parseNslookup('37.191.152.204.in-addr.arpa\tcanonical name = 37.32-27.191.152.204.in-addr.arpa');
	assert.equal(parsed.got, '', 'CNAME-only must not return canonical target');
	assert.equal(parsed.status, 1, 'CNAME-only parse must fail');

	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-ns-'));
	try {
		makeStub(stubDir, 'nslookup', `#!/bin/sh
echo "marker-nslookup $1" >> "${stubDir}/called"
cat <<'EOF'
Server: 127.0.0.1
Address: 127.0.0.1:53

1.2.0.192.in-addr.arpa	name = ptr.example.
EOF
`);
		makeStub(stubDir, 'getent', `#!/bin/sh
echo "getent-must-not-run" >> "${stubDir}/called"
exit 1
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		const shells = posixShells().filter((s) => s !== 'busybox' || busyboxHonorsPath('nslookup'));
		assert.ok(shells.length > 0, 'need a PATH-honouring POSIX shell for nslookup stub');
		for (const shell of shells) {
			const out = runRpcd(shell, ['__resolve_one', '192.0.2.1'], { encoding: 'utf8', env }).trim();
			assert.equal(out, 'ptr.example', `[${shell}] resolve_hostname uses nslookup`);
			const called = fs.readFileSync(path.join(stubDir, 'called'), 'utf8');
			assert.ok(called.includes('marker-nslookup 192.0.2.1'), `[${shell}] nslookup saw the validated IP`);
			assert.ok(!called.includes('getent-must-not-run'), `[${shell}] getent must not run`);

			let rejected = false;
			try {
				runRpcd(shell, ['__resolve_one', 'dead.beef.cafe.baad'], {
					encoding: 'utf8', env, stdio: ['ignore', 'pipe', 'pipe']
				});
			} catch (e) {
				rejected = e.status !== 0;
			}
			assert.equal(rejected, true, `[${shell}] hostname-shaped token must not reach nslookup`);
			const called2 = fs.readFileSync(path.join(stubDir, 'called'), 'utf8');
			assert.ok(!called2.includes('dead.beef'), `[${shell}] invalid token must not reach nslookup`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }

	const noNs = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-nons-'));
	try {
		makeStub(noNs, 'true', '#!/bin/sh\nexit 0\n');
		// dirname is needed to source logging.sh; keep nslookup off PATH.
		makeStub(noNs, 'dirname', '#!/bin/sh\n/usr/bin/dirname "$@"\n');
		const env = { ...process.env, PATH: noNs };
		const shells = posixShells().filter((s) => s !== 'busybox' || busyboxHonorsPath('nslookup'));
		assert.ok(shells.length > 0, 'need a PATH-honouring POSIX shell for no_resolver probe');
		for (const shell of shells) {
			const raw = runRpcd(shell, ['call', 'resolve'], {
				encoding: 'utf8', env, input: '{"addresses":["192.0.2.1"]}'
			});
			const res = JSON.parse(raw);
			assert.equal(res.error, 'no_resolver', `[${shell}] missing nslookup must surface error`);
			assert.deepEqual(res.names, {}, `[${shell}] names empty when resolver missing`);
		}
	} finally { fs.rmSync(noNs, { recursive: true, force: true }); }
}

function testFw4LabeledBeatsCosmetic() {
	// Unlabeled shared-pfx then !fw4: Authoritative-Name must prefer the label (#230).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-fw4pref-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "shared-pfx"
		log prefix "shared-pfx" comment "!fw4: Authoritative-Name"
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.rules['shared-pfx'], 'Authoritative-Name',
				`[${shell}] !fw4: must beat earlier cosmetic, got ${JSON.stringify(res.rules['shared-pfx'])}`);
			assert.notEqual(res.rules['shared-pfx'], 'shared pfx',
				`[${shell}] cosmetic must not win`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}


function testTruncatedWithEnrichmentFailure() {
	// Duplicate UCI names hit the processing limit with one key; retain both
	// that fact and the independent discovery/enrichment failure (#1038).
	const realAwk = hostCommand('awk');
	for (const error of ['mktemp_failed', 'tsv_failed', 'no_backend']) {
		const shells = error === 'mktemp_failed' ? pathHonouringShells('mktemp')
			: error === 'tsv_failed' ? pathHonouringShells('awk') : posixShells();
		let ran = 0;
		for (const shell of shells) {
			const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-combined-map-'));
			try {
				makeStub(stubDir, 'uci', `#!/bin/sh
if [ "$1" = -q ] && [ "$2" = show ] && [ "$3" = firewall ]; then
	i=0
	while [ "$i" -lt 600 ]; do
		printf "firewall.@rule[%s].name='keep-name'\\n" "$i"
		i=$((i + 1))
	done
fi
`);
				makeStub(stubDir, 'nft', error === 'no_backend' ? '#!/bin/sh\nexit 1\n'
					: '#!/bin/sh\nprintf \'table inet fw4 { }\\n\'\n');
				if (error === 'mktemp_failed') makeStub(stubDir, 'mktemp', '#!/bin/sh\nexit 1\n');
				if (error === 'tsv_failed') makeStub(stubDir, 'awk', `#!/bin/sh
for arg in "$@"; do
	case "$arg" in *'quoted_at'*) exit 7 ;; esac
done
exec "${realAwk}" "$@"
`);
				const res = JSON.parse(runWithShell(shell, { ...process.env, PATH: `${stubDir}:${process.env.PATH}` }));
				assert.equal(res.truncated, true, `[${shell}] ${error} must not hide truncation`);
				assert.equal(res.error, error, `[${shell}] truncation must not hide ${error}`);
				assert.deepEqual(res.rules, { 'keep-name': 'keep-name' });
				ran++;
			} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
		}
		assert.ok(ran > 0, `${error} combined outcome must run on a POSIX shell`);
	}
}

function testRulesMapKeyBound() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-bound-'));
	try {
		const lines = [];
		for (let i = 0; i < 600; i++)
			lines.push(`\t\tlog prefix "pfx-${i}"`);
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
${lines.join('\n')}
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.error, undefined, `[${shell}] truncation alone is not an enrichment error`);
			assert.equal(res.truncated, true, `[${shell}] oversized map must set truncated=true`);
			const keys = Object.keys(res.rules || {});
			assert.ok(keys.length <= 512, `[${shell}] keys ${keys.length} must be <= 512`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testRulesMapLineBound() {
	// First-wins dups never trip the key cap; the line cap must still stop work (#767).
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-line-bound-'));
	try {
		const lines = [];
		for (let i = 0; i < 600; i++)
			lines.push('\t\tlog prefix "same-pfx" comment "!fw4: Same-Rule"');
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
${lines.join('\n')}
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.error, undefined, `[${shell}] truncation alone is not an enrichment error`);
			assert.equal(res.truncated, true, `[${shell}] duplicate flood must set truncated=true`);
			assert.equal(res.rules['same-pfx'], 'Same-Rule', `[${shell}] first-wins still maps the prefix`);
			const keys = Object.keys(res.rules || {});
			assert.ok(keys.length <= 512, `[${shell}] keys ${keys.length} must be <= 512`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testUciShowOnce() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-uci-once-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 { chain input { log prefix "x" } }
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
echo "uci $*" >> "${stubDir}/uci.log"
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	echo "firewall.@rule[0].name='Once-UCI'"
	echo "firewall.@rule[0].target='REJECT'"
	echo "firewall.allow-ssh=rule"
	echo "firewall.allow-ssh.name='Allow-SSH'"
	echo "firewall.allow-ssh.target='ACCEPT'"
fi
exit 0
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			try { fs.unlinkSync(path.join(stubDir, 'uci.log')); } catch { /* absent */ }
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.rules['Once-UCI'], 'Once-UCI', `[${shell}] anonymous UCI name mapped`);
			assert.equal(res.rules['Allow-SSH'], 'Allow-SSH', `[${shell}] named UCI rule mapped`);
			assert.equal(res.targets['Once-UCI'], 'REJECT', `[${shell}] anonymous UCI target mapped`);
			assert.equal(res.targets['Allow-SSH'], 'ACCEPT', `[${shell}] named UCI target mapped`);
			assert.equal(res.targets['x'], undefined, `[${shell}] nft prefix must not appear in targets`);
			const uciCalls = fs.readFileSync(path.join(stubDir, 'uci.log'), 'utf8').trim().split('\n');
			assert.deepEqual(uciCalls, ['uci -q show firewall'],
				`[${shell}] one rules call must use one UCI show and no per-section get`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testUciTargetsMap() {
	// Display-only UCI target sibling (#1264). Name/slug keys only; nft
	// prefixes stay out of targets. Empty/invalid targets are omitted.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-uci-tgt-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 {
	chain input {
		log prefix "fwlive-ssh" comment "!fw4: Allow-SSH"
		log prefix "nft-only"
	}
}
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	cat <<'UCI'
firewall.@zone[0]=zone
firewall.@zone[0].name='lan'
firewall.wan=zone
firewall.wan.name='wan'
firewall.@rule[0].name='Kids-Bedtime'
firewall.@rule[0].target='REJECT'
firewall.@rule[1].target='ACCEPT'
firewall.@rule[1].name='Allow-Ping'
firewall.@rule[2].name='no-target'
firewall.@rule[3].name='empty-tgt'
firewall.@rule[3].target=''
firewall.@rule[4].name='weird-tgt'
firewall.@rule[4].target='reject with tcp reset'
firewall.@rule[5].name='bad-semi'
firewall.@rule[5].target='DROP;id'
firewall.@rule[6].name='QuietGuest'
firewall.@rule[7].name='QUIETGUEST'
firewall.@rule[7].target='DROP'
firewall.allow-ssh=rule
firewall.allow-ssh.name='Allow-SSH'
firewall.allow-ssh.target='ACCEPT'
UCI
else
	exit 0
fi
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(typeof res.targets, 'object', `[${shell}] targets object always present`);
			assert.equal(Array.isArray(res.targets), false, `[${shell}] targets is not an array`);
			assert.equal(res.targets['Kids-Bedtime'], 'REJECT', `[${shell}] name-then-target`);
			assert.equal(res.targets['kids-bedtime'], 'REJECT', `[${shell}] Kids-Bedtime slug key`);
			assert.equal(res.target_folds['kids-bedtime'], true, `[${shell}] unique fold is authorized`);
			assert.equal(res.targets['Allow-Ping'], 'ACCEPT', `[${shell}] target-then-name`);
			assert.equal(res.targets['Allow-SSH'], 'ACCEPT', `[${shell}] named section target`);
			assert.equal(res.rules['Kids-Bedtime'], 'Kids-Bedtime');
			assert.equal(res.rules['no-target'], 'no-target');
			assert.equal(res.targets['no-target'], undefined, `[${shell}] missing target omitted`);
			assert.equal(res.rules.quietguest, 'QuietGuest');
			assert.equal(res.targets.quietguest, undefined, `[${shell}] alias must not inherit another rule's target`);
			assert.equal(res.targets.QUIETGUEST, 'DROP');
			assert.equal(res.targets['empty-tgt'], undefined, `[${shell}] empty target omitted`);
			assert.equal(res.rules['weird-tgt'], 'weird-tgt');
			assert.equal(res.targets['weird-tgt'], undefined, `[${shell}] is_uci_style_name rejects spaced target`);
			assert.equal(res.rules['bad-semi'], 'bad-semi');
			assert.equal(res.targets['bad-semi'], undefined, `[${shell}] is_uci_style_name rejects ; in target`);
			assert.equal(res.targets['fwlive-ssh'], undefined, `[${shell}] nft labeled prefix absent from targets`);
			assert.equal(res.targets['nft-only'], undefined, `[${shell}] nft cosmetic prefix absent from targets`);
			assert.equal(res.rules['nft-only'], 'nft only', `[${shell}] nft cosmetic still in rules`);
			assert.equal(res.rules['lan'], undefined, `[${shell}] zone name must not be a rule key`);
			assert.equal(res.targets['lan'], undefined, `[${shell}] zone name must not be a target key`);
			assert.equal(res.rules['wan'], undefined);
			assert.equal(res.targets['wan'], undefined);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}


function testQuotedRuleMemberBoundaries() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-quoted-members-'));
	try {
		makeStub(stubDir, 'uci', `#!/bin/sh
cat <<'UCI'
firewall.@rule[0].name='Fw'
firewall.@rule[1].name='FW'
firewall.@rule[1].target='DROP'
firewall.@rule[2].name='Key'
firewall.@rule[3].name='key'
firewall.@rule[3].target='REJECT'
UCI
`);
		makeStub(stubDir, 'nft', String.raw`#!/bin/sh
cat <<'NFT'
table inet fw4 {
 log prefix "note \"fw" comment "!fw4: FW"
 log prefix "note \"key" comment "!fw4: key"
 log prefix "service \"tail"
 log prefix "tail"
}
NFT
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			const result = JSON.parse(runWithShell(shell, env));
			assert.equal(result.rules.fw, 'Fw', `[${shell}] first folded label wins`);
			assert.equal(result.targets.FW, 'DROP', `[${shell}] exact owner retained`);
			assert.equal(result.targets.fw, undefined, `[${shell}] quoted nft key cannot own folded target`);
			assert.equal(result.rules.key, 'key', `[${shell}] exact UCI key beats folded alias`);
			assert.equal(result.targets.key, 'REJECT', `[${shell}] exact UCI key retains its target`);
			assert.equal(result.rules.tail, 'tail', `[${shell}] complete key is not hidden by quoted suffix`);
			const view = createFwliveView().view;
			view.rulesMap = result.rules;
			view.ruleTargets = result.targets;
			assert.equal(view.resolveRuleTarget('fw'), '', `[${shell}] folded row has no foreign target`);
			assert.equal(view.resolveRuleTarget('key'), 'REJECT', `[${shell}] exact row uses its own target`);
			assert.equal(view.resolveRuleTarget('FW'), 'DROP', `[${shell}] valid exact target remains`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testDuplicateRuleTargets() {
	const entries = [
		['Guest', 'ACCEPT'], ['Guest', 'DROP'],
		['Reverse', 'DROP'], ['Reverse', 'ACCEPT'],
		['Same_Rule', 'REJECT'], ['Same_Rule', 'REJECT'],
		['Missing', 'DROP'], ['Missing', null],
		['Invalid', 'DROP'], ['Invalid', 'bad target'],
		['CaseRule', 'DROP'], ['CaseRule', 'ACCEPT'],
		['CASERULE', 'REJECT'],
		['AliasOwner', 'ACCEPT'], ['aliasowner', 'DROP'], ['aliasowner', 'REJECT'],
		['ORDERFIRST', 'REJECT'], ['OrderFirst', 'DROP'], ['OrderFirst', 'ACCEPT'],
		['FOLD_NET', 'REJECT'], ['Fold-Net', 'DROP'], ['Fold-Net', 'ACCEPT'],
		['Other-Net', 'DROP'], ['Other-Net', 'ACCEPT'], ['OTHER_NET', 'REJECT'],
		['Same-Fold', 'REJECT'], ['SAME_FOLD', 'REJECT'],
		['Single', 'ACCEPT']
	];
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-dupe-targets-'));
	try {
		const show = entries.flatMap(([name, target], i) => {
			const section = i % 2 ? `firewall.named${i}` : `firewall.@rule[${i}]`;
			return [ `${section}=rule`, `${section}.name='${name}'`,
				...(target === null ? [] : [`${section}.target='${target}'`]) ];
		}).join('\n');
		makeStub(stubDir, 'uci', `#!/bin/sh\ncat <<'EOF'\n${show}\nEOF\n`);
		makeStub(stubDir, 'nft', '#!/bin/sh\nprintf "table inet fw4 {}\\n"\n');
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			const res = JSON.parse(runWithShell(shell, env));
			for (const name of ['Guest', 'Reverse', 'Missing', 'Invalid', 'CaseRule']) {
				assert.equal(res.rules[name], name, `[${shell}] label retained for ${name}`);
				assert.equal(res.targets[name], undefined, `[${shell}] ambiguous ${name} omitted`);
			}
			for (const alias of ['guest', 'reverse', 'missing', 'invalid', 'caserule'])
				assert.equal(res.targets[alias], undefined, `[${shell}] ambiguous alias ${alias} omitted`);
			assert.equal(res.rules.caserule, 'CaseRule', `[${shell}] alias keeps first label`);
			assert.equal(res.targets.CASERULE, 'REJECT', `[${shell}] separate exact name remains eligible`);
			assert.equal(res.rules.aliasowner, 'aliasowner', `[${shell}] exact label beats folded alias`);
			assert.equal(res.targets.AliasOwner, 'ACCEPT', `[${shell}] unambiguous exact owner remains`);
			assert.equal(res.targets.aliasowner, undefined, `[${shell}] ambiguous exact name blocks earlier alias`);
			assert.equal(res.targets.Same_Rule, 'REJECT', `[${shell}] identical duplicates retained`);
			assert.equal(res.targets['same-rule'], 'REJECT');
			assert.equal(res.targets.Single, 'ACCEPT');
			for (const [exact, alias, expectedLabel] of [
				['ORDERFIRST', 'orderfirst', 'ORDERFIRST'],
				['FOLD_NET', 'fold-net', 'FOLD_NET'],
				['OTHER_NET', 'other-net', 'Other-Net']
			]) {
				assert.equal(res.rules[alias], expectedLabel, `[${shell}] folded label keeps first winner`);
				assert.equal(res.targets[exact], 'REJECT', `[${shell}] unique exact target survives`);
				assert.equal(res.targets[alias], undefined, `[${shell}] ambiguous folded group has no target`);
			}
			assert.equal(res.targets['Same-Fold'], 'REJECT');
			assert.equal(res.targets['same-fold'], 'REJECT', `[${shell}] consistent folded alias retained`);
			assert.equal(res.target_folds['same-fold'], true, `[${shell}] consistent fold is authorized`);
			assert.equal(res.truncated, false);
			const view = createFwliveView().view;
			view.rulesMap = res.rules;
			view.ruleTargets = res.targets;
			for (const hint of ['Guest', 'guest', 'CaseRule', 'caserule', 'CaSeRuLe', 'aliasowner', 'AlIaSoWnEr', 'orderfirst', 'fold-net', 'other-net']) {
				assert.equal(view.resolveRuleTarget(hint), '', `[${shell}] no ambiguous fallback for ${hint}`);
			}
			assert.equal(view.resolveRuleLabel('Guest'), 'Guest');
			assert.equal(view.resolveRuleTarget('CASERULE'), 'REJECT');
			for (const hint of ['ORDERFIRST', 'FOLD_NET', 'OTHER_NET'])
				assert.equal(view.resolveRuleTarget(hint), 'REJECT', `[${shell}] unique exact ${hint}`);
			assert.equal(view.resolveRuleTarget('Same_Rule'), 'REJECT');
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testExactTargetDoesNotAuthorizeAmbiguousFold() {
	for (const lowerFirst of [false, true]) {
		const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-target-fold-'));
		try {
			const entries = lowerFirst
				? [['guest', 'REJECT'], ['Guest', 'ACCEPT'], ['Guest', 'DROP']]
				: [['Guest', 'ACCEPT'], ['Guest', 'DROP'], ['guest', 'REJECT']];
			entries.push(['allow_ping', 'REJECT'], ['mixed_net', 'DROP'], ['Mixed-Net', 'ACCEPT']);
			const show = entries.flatMap(([name, target], i) => [
				`firewall.@rule[${i}].name='${name}'`,
				`firewall.@rule[${i}].target='${target}'`
			]).join('\n');
			makeStub(stubDir, 'uci', `#!/bin/sh\ncat <<'UCI'\n${show}\nUCI\n`);
			makeStub(stubDir, 'nft', '#!/bin/sh\nprintf "table inet fw4 {}\\n"\n');
			const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
			for (const shell of posixShells()) {
				const res = JSON.parse(runWithShell(shell, env));
				const view = createFwliveView().view;
				view.rulesMap = res.rules;
				view.ruleTargets = res.targets;
				view.ruleTargetFolds = res.target_folds;
				assert.equal(res.targets.guest, 'REJECT', `[${shell}] exact lowercase target survives`);
				assert.equal(res.targets.Guest, undefined, `[${shell}] repeated exact name is ambiguous`);
				assert.equal(res.target_folds.guest, undefined, `[${shell}] fold is not authorized`);
				assert.equal(view.resolveRuleTarget('guest'), 'REJECT', `[${shell}] exact lowercase hint`);
				assert.equal(view.resolveRuleTarget('Guest'), '', `[${shell}] ambiguous exact hint`);
				assert.equal(view.resolveRuleTarget('GuEsT'), '', `[${shell}] unmatched fold hint`);
				assert.equal(res.targets.allow_ping, 'REJECT');
				assert.equal(res.target_folds['allow-ping'], true);
				assert.equal(view.resolveRuleTarget('ALLOW_PING'), 'REJECT', `[${shell}] authorized underscore hint`);
				assert.equal(res.targets.mixed_net, 'DROP');
				assert.equal(res.target_folds['mixed-net'], undefined);
				assert.equal(view.resolveRuleTarget('MIXED_NET'), '', `[${shell}] conflicting underscore/hyphen fold`);
			}
		} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
	}
}

function testTruncatedUciSuppressesTargets() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-dupe-cap-'));
	try {
		makeStub(stubDir, 'nft', '#!/bin/sh\nprintf "table inet fw4 {}\\n"\n');
		for (const count of [512, 513]) {
			const show = Array.from({ length: count }, (_, i) => [
				`firewall.@rule[${i}].name='Same'`,
				`firewall.@rule[${i}].target='${i === 512 ? 'DROP' : 'ACCEPT'}'`
			].join('\n')).join('\n');
			makeStub(stubDir, 'uci', `#!/bin/sh\ncat <<'EOF'\n${show}\nEOF\n`);
			const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
			for (const shell of posixShells()) {
				const res = JSON.parse(runWithShell(shell, env));
				assert.equal(res.rules.Same, 'Same');
				assert.equal(res.truncated, count === 513);
				assert.equal(res.targets.Same, count === 512 ? 'ACCEPT' : undefined);
				assert.equal(res.targets.same, count === 512 ? 'ACCEPT' : undefined);
				assert.equal(res.target_folds.same, count === 512 ? true : undefined);
			}
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testUciNameWalkBound() {
	// Duplicate names do not grow the output map, so the UCI input walk needs its own cap.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-uci-bound-'));
	try {
		makeStub(stubDir, 'nft', `#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then
cat <<'EOF'
table inet fw4 { }
EOF
else
	exit 1
fi
`);
		makeStub(stubDir, 'uci', `#!/bin/sh
printf 'uci %s\\n' "$*" >> "${stubDir}/uci.log"
if [ "$1" = "-q" ] && [ "$2" = "show" ] && [ "$3" = "firewall" ]; then
	i=0
	while [ "$i" -lt 600 ]; do
		printf "firewall.rule-%s=rule\\n" "$i"
		printf "firewall.rule-%s.name='same-rule'\\n" "$i"
		i=$((i + 1))
	done
else
	exit 1
fi
`);
		const env = { ...process.env, PATH: `${stubDir}:${process.env.PATH}` };
		for (const shell of posixShells()) {
			try { fs.unlinkSync(path.join(stubDir, 'uci.log')); } catch { /* absent */ }
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) { if (e.code === 'ENOENT') continue; throw e; }
			const res = JSON.parse(raw);
			assert.equal(res.error, undefined, `[${shell}] truncation alone is not an enrichment error`);
			assert.equal(res.truncated, true, `[${shell}] duplicate UCI-name flood must hit the line cap`);
			assert.equal(res.rules['same-rule'], 'same-rule', `[${shell}] the first UCI name remains available`);
			assert.deepEqual(fs.readFileSync(path.join(stubDir, 'uci.log'), 'utf8').trim().split('\n'),
				['uci -q show firewall'], `[${shell}] the flood must not fork one uci get per rule`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testRulesMapByteBound() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-stub-byte-bound-'));
	const hugeA = 'A'.repeat(30000) + 'a';
	const hugeB = 'B'.repeat(30000) + 'b';
	try {
		const nft = [
			'#!/bin/sh',
			'if [ "$1" = "list" ] && [ "$2" = "ruleset" ]; then',
			"cat <<'EOF'",
			'table inet fw4 {',
			'\tchain input {',
			'\t\tlog prefix "' + hugeA + '"',
			'\t\tlog prefix "' + hugeB + '"',
			'\t}',
			'}',
			'EOF',
			'else',
			'\texit 1',
			'fi',
			''
		].join('\n');
		makeStub(stubDir, 'nft', nft);
		makeStub(stubDir, 'uci', '#!/bin/sh\nexit 0\n');
		const env = {
			...process.env,
			PATH: stubDir + ':' + process.env.PATH
		};
		for (const shell of posixShells()) {
			let raw;
			try { raw = runWithShell(shell, env); } catch (e) {
				if (e.code === 'ENOENT') continue;
				throw e;
			}
			const res = JSON.parse(raw);
			assert.equal(res.error, undefined, `[${shell}] truncation alone is not an enrichment error`);
			assert.equal(res.truncated, true, '[' + shell + '] byte cap must set truncated=true');
			assert.equal(res.rules[hugeA], hugeA, '[' + shell + '] first ASCII huge key should fit');
			assert.equal(res.rules[hugeB], undefined, '[' + shell + '] second huge key must be capped');
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testRulesReplyByteBoundWithTargets() {
	// Check the complete wire reply, including the envelope and both maps.
	// Large values, long keys, and many ordinary pairs can each overflow it.
	// truncated is for rule-label caps only; target overflow stays silent (#1372).
	const maxBytes = 65536;
	const longName = 'a'.repeat(15000);
	const laterName = 'b'.repeat(9000);
	const flood = Array.from({ length: 100 }, (_, i) => [
		`rule-${String(i).padStart(3, '0')}-${'x'.repeat(290)}`, 'DROP'
	]);
	const edgeLength = maxBytes - Buffer.byteLength(JSON.stringify({
		backend: 'unknown', rules: { edge: 'edge' }, targets: { edge: '' }, target_folds: {},
		truncated: false, error: 'mktemp_failed'
	}));
	const cases = [
		{ name: 'oversized target', entries: [['rule', 'T'.repeat(70000)]],
			kept: [], omitted: ['rule'] },
		{ name: 'conflicting duplicate targets', entries: [['same', 'DROP'], ['same', 'T'.repeat(70000)]],
			kept: [], omitted: ['same'] },
		{ name: 'slug target overflow', entries: [['Mixed_Rule', 'T'.repeat(40000)]],
			kept: ['Mixed_Rule'], omitted: ['mixed-rule'] },
		{ name: 'long keys', entries: [[longName, 'DROP'], [laterName, 'REJECT']],
			kept: [longName], omitted: [laterName] },
		{ name: 'aggregate targets', entries: flood,
			kept: [flood[0][0]], omitted: [flood.at(-1)[0]] },
		{ name: 'nft label priority', entries: [['rule', 'T'.repeat(8000)]],
			prefix: 'p'.repeat(30000), kept: [], omitted: ['rule'] },
		{ name: 'envelope reserve', entries: [['rule', 'DROP']],
			prefix: 'p'.repeat(32740), prefixOmitted: true, truncated: true,
			kept: ['rule'], omitted: [] },
		{ name: 'exact payload fit', entries: [['edge', 'T'.repeat(edgeLength)]],
			nftFails: true, kept: ['edge'], omitted: [] },
		{ name: 'one byte over', entries: [['edge', 'T'.repeat(edgeLength + 1)]],
			nftFails: true, kept: [], omitted: ['edge'] },
		{ name: 'enrichment error', entries: [['rule', 'T'.repeat(70000)]],
			tempFails: true, kept: [], omitted: ['rule'] },
		{ name: 'UTF-8 byte accounting', entries: [['rule', 'T'.repeat(8000)]],
			prefix: 'é'.repeat(15000), kept: [], omitted: ['rule'] }
	];
	for (const fixture of cases) {
		const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-target-bytes-'));
		try {
			const uci = fixture.entries.flatMap(([name, target], i) => [
				`firewall.@rule[${i}].name='${name}'`,
				`firewall.@rule[${i}].target='${target}'`
			]).join('\n');
			makeStub(stubDir, 'uci', `#!/bin/sh
printf '%s\\n' "$*" >> "${stubDir}/uci.log"
cat <<'EOF'
${uci}
EOF
`);
			const prefix = fixture.prefix || 'nft-kept';
			makeStub(stubDir, 'nft', fixture.nftFails ? '#!/bin/sh\nexit 1\n' :
				`#!/bin/sh\ncat <<'EOF'\nlog prefix "${prefix}"\nEOF\n`);
			if (fixture.tempFails) makeStub(stubDir, 'mktemp', '#!/bin/sh\nexit 1\n');
			const env = { ...process.env, LC_ALL: 'C.utf8', PATH: `${stubDir}:${process.env.PATH}`,
				FWLIVE_TEST_TEMP_FIXTURES: '1' };
			for (const shell of posixShells()) {
				fs.rmSync(path.join(stubDir, 'uci.log'), { force: true });
				const raw = runWithShell(shell, env);
				const res = JSON.parse(raw);
				const context = `[${shell}] ${fixture.name}`;
				assert.ok(Buffer.byteLength(raw) <= maxBytes, `${context}: complete reply exceeds cap`);
				assert.equal(res.truncated, fixture.truncated ?? false, `${context}: truncation signal`);
				assert.equal(res.error, fixture.tempFails ? 'mktemp_failed' :
					fixture.nftFails ? 'no_backend' : undefined, `${context}: independent backend status`);
				for (const [name] of fixture.entries) {
					assert.equal(res.rules[name], name, `${context}: UCI label preserved`);
					if (fixture.kept.includes(name))
						assert.equal(res.targets[name], fixture.entries.find(([key]) => key === name)[1],
							`${context}: first fitting target preserved`);
				}
				for (const name of fixture.omitted)
					assert.equal(res.targets[name], undefined, `${context}: overflowing target omitted`);
				if (!fixture.nftFails && !fixture.tempFails)
					assert.equal(res.rules[prefix], fixture.prefixOmitted ? undefined : prefix.replace(/-/g, ' '),
						`${context}: targets cannot steal nft label space`);
				assert.deepEqual(fs.readFileSync(path.join(stubDir, 'uci.log'), 'utf8').trim().split('\n'),
					['-q show firewall'], `${context}: UCI snapshot is read once`);
			}
		} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
	}
}

function installNslookupStub(stubDir) {
	makeStub(stubDir, 'nslookup', `#!/bin/sh
echo "marker-nslookup $1" >> "${stubDir}/called"
cat <<'EOF'
Server: 127.0.0.1
Address: 127.0.0.1:53

1.2.0.192.in-addr.arpa	name = ptr.example.
EOF
`);
}

function testBusyboxPathShadowNslookup() {
	// The host-only nslookup function routes BusyBox fixture calls through PATH.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-bbshadow-ns-'));
	try {
		installNslookupStub(stubDir);
		const env = stubPathEnv(stubDir);
		for (const shell of posixShells()) {
			resetCalled(stubDir);
			const out = runRpcd(shell, ['__resolve_one', '192.0.2.1'], { encoding: 'utf8', env }).trim();
			assert.equal(out, 'ptr.example', `[${shell}] PATH-first nslookup still parses`);
			assert.ok(readCalled(stubDir).includes('marker-nslookup 192.0.2.1'),
				`[${shell}] nslookup stub ran`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testBusyboxPathShadowTimeout() {
	// Even an installed timeout provider must never be invoked.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-bbshadow-to-'));
	try {
		makeStub(stubDir, 'timeout', `#!/bin/sh
echo "marker-timeout $*" >> "${stubDir}/called"
exit 99
`);
		installNftUciStubs(stubDir);
		const env = stubPathEnv(stubDir);
		for (const shell of posixShells()) {
			resetCalled(stubDir);
			assertNftSshRules(shell, runWithShell(shell, env));
			assert.ok(!fs.existsSync(path.join(stubDir, 'called')) || !readCalled(stubDir).includes('marker-timeout'),
				`[${shell}] timeout provider must never run`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testBusyboxPathShadowJsonfilter() {
	// Production: fwlive-log-filter.sh pipes poll JSON through jsonfilter -e '@.log[*]'.
	// rules never calls jsonfilter — drive the filter, not the rules map.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-bbshadow-jf-'));
	try {
		makeStub(stubDir, 'jsonfilter', `#!/bin/sh
echo "marker-jsonfilter $*" >> "${stubDir}/called"
printf '%s\\n' '{"msg":"IN=wan OUT= SRC=203.0.113.77 DST=192.0.2.77 PROTO=TCP","id":"path-shadow-jsonfilter"}'
`);
		const env = stubPathEnv(stubDir);
		const payload = JSON.stringify({
			log: [{ msg: 'not-a-firewall-line', id: 'host-jsonfilter-must-not-win' }]
		});
		for (const shell of pathHonouringShells('jsonfilter')) {
			resetCalled(stubDir);
			const raw = runPosixFile(shell, FILTER_SH, { encoding: 'utf8', env, input: payload });
			assert.ok(readCalled(stubDir).includes('marker-jsonfilter'),
				`[${shell}] jsonfilter stub ran`);
			assert.ok(raw.includes('path-shadow-jsonfilter'),
				`[${shell}] filter used PATH-first jsonfilter output`);
			assert.ok(!raw.includes('host-jsonfilter-must-not-win'),
				`[${shell}] host jsonfilter must not win`);
		}
	} finally { fs.rmSync(stubDir, { recursive: true, force: true }); }
}

function testBusyboxPathShadowStat() {
	// Production dropped `stat -c` from wan_log_lock_dir_safe (#232).
	// Lock-dir safety is `[ -O ]` + `find -prune -perm`. PATH-shadow find.
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-bbshadow-stat-'));
	const safeDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-bbshadow-lockdir-'));
	try {
		fs.chmodSync(safeDir, 0o755);
		const realFind = hostCommand('find');
		makeStub(stubDir, 'find', `#!/bin/sh
echo "marker-find $*" >> "${stubDir}/called"
exec "${realFind}" "$@"
`);
		const env = stubPathEnv(stubDir);
		const script = `. "${LOGGING_SH}" && wan_log_lock_dir_safe "${safeDir}"`;
		for (const shell of pathHonouringShells('find')) {
			resetCalled(stubDir);
			runPosixC(shell, script, { encoding: 'utf8', env });
			const called = readCalled(stubDir);
			assert.ok(called.includes('marker-find'),
				`[${shell}] find stub ran (stat replacement #232)`);
			assert.ok(called.includes(safeDir), `[${shell}] find saw the lock dir`);
		}
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
		fs.rmSync(safeDir, { recursive: true, force: true });
	}
}

function testResolveDedupesBeforeLookup() {
	// Dash rejects libubox `export -n`; matched jshn + busybox ash,
	// Uses the same BusyBox shell as the compat harness.
	const prefix = process.env.FWLIVE_JSHN_PREFIX || path.join(os.homedir(), '.cache/fwlive-jshn');
	const release = process.env.FWLIVE_JSHN_RELEASE || '24.10';
	const pair = path.join(prefix, release);
	const jshn = path.join(pair, 'bin', 'jshn');
	const jshnSh = path.join(pair, 'share', 'jshn.sh');
	assert.ok(fs.existsSync(jshn), `matched jshn binary missing: ${jshn}`);
	assert.ok(fs.existsSync(jshnSh), `matched jshn library missing: ${jshnSh}`);

	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-rdedup-work-'));
	try {
		const libexec = path.join(work, 'libexec');
		fs.cpSync(path.dirname(path.dirname(RPCD)), libexec, { recursive: true });
		const plugin = path.join(libexec, 'rpcd', 'fwlive');
		fs.writeFileSync(plugin, fs.readFileSync(RPCD, 'utf8'), { mode: 0o755 });
		const stubDir = path.join(work, 'stubs');
		fs.mkdirSync(stubDir);
		makeStub(stubDir, 'nslookup', `#!/bin/sh
echo "marker-nslookup $1" >> "${stubDir}/called"
cat <<'EOF'
Server: 127.0.0.1
Address: 127.0.0.1:53

1.2.0.192.in-addr.arpa	name = ptr.example.
EOF
`);
		const env = {
			...process.env,
			PATH: `${stubDir}:${path.dirname(jshn)}:/usr/bin:/bin`,
			FWLIVE_JSHN_SH: jshnSh,
			FWLIVE_ADAPTIVE: '1',
			FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'adaptive-state.json'),
			FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off-absent')
		};
		const raw = execFileSync('busybox', busyboxRpcdArgs(plugin, ['call', 'resolve'], { env }), {
			encoding: 'utf8',
			env,
			input: JSON.stringify({ addresses: Array(33).fill('192.0.2.1') })
		});
		const res = JSON.parse(raw);
		assert.equal(res.truncated, undefined, 'duplicate IPs must not set truncated');
		assert.equal(res.names['192.0.2.1'], 'ptr.example', 'one lookup fills the name');
		const called = readCalled(stubDir);
		const hits = (called.match(/marker-nslookup 192.0.2.1/g) || []).length;
		assert.equal(hits, 1, `33 identical addresses must cost one nslookup, got ${hits}`);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testRulesPrefixUtilitiesAreBounded() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-prefix-cost-'));
	const calls = path.join(work, 'calls');
	try {
		makeStub(work, 'uci', '#!/bin/sh\nexit 0\n');
		for (const utility of ['sed', 'tr', 'awk', 'cat'])
			makeStub(work, utility, `#!/bin/sh
printf '%s\\n' ${utility} >> "${calls}"
exec /usr/bin/${utility} "$@"
`);
		for (const count of [1, 400]) {
			const entries = Array.from({ length: count }, (_, i) => `log prefix "pfx-${i}" comment "!fw4: Rule-${i}"`);
			// Include non-whitespace controls through the real prepared JSON path.
			entries.push('log prefix "A\x01B\x7fC" comment "!fw4: Control-Rule"');
			makeStub(work, 'nft', '#!/bin/sh\n/bin/cat <<\'EOF\'\n' + entries.join('\n') + '\nEOF\n');
			fs.rmSync(calls, { force: true });
			const raw = runRpcd('dash', ['call', 'rules'], {
				encoding: 'utf8', env: { ...process.env, LC_ALL: 'C', PATH: `${work}:/usr/bin:/bin` }
			});
			const reply = JSON.parse(raw);
			const expected = Object.fromEntries(Array.from({ length: count }, (_, i) => [`pfx-${i}`, `Rule-${i}`]));
			expected['A\x01B\x7fC'] = 'Control-Rule';
			expected['a\x01b\x7fc'] = 'Control-Rule';
			assert.deepEqual(reply.rules, expected, 'prepared fields preserve labels and controls');
			assert.equal(reply.truncated, false);
			const invoked = fs.readFileSync(calls, 'utf8').trim().split('\n');
			assert.ok(invoked.length <= 4, `${count} prefixes must use bounded utility calls, got ${invoked.length}`);
			assert.ok(invoked.every((utility) => utility === 'awk'),
				`nft prefix mapping must not fork sed/tr/cat per field: ${invoked}`);
		}
		for (const count of [1, 400]) {
			const uciLines = Array.from({ length: count }, (_, i) =>
				`firewall.@rule[${i}].name='ucirule-${i}'`).join('\n');
			makeStub(work, 'uci', `#!/bin/sh
if [ "$1" = -q ] && [ "$2" = show ] && [ "$3" = firewall ]; then
cat <<'EOF'
${uciLines}
EOF
fi
`);
			makeStub(work, 'nft', '#!/bin/sh\nprintf \'table inet fw4 { }\\n\'\n');
			fs.rmSync(calls, { force: true });
			const raw = runRpcd('dash', ['call', 'rules'], {
				encoding: 'utf8', env: { ...process.env, LC_ALL: 'C', PATH: `${work}:/usr/bin:/bin` }
			});
			const reply = JSON.parse(raw);
			const expected = Object.fromEntries(Array.from({ length: count }, (_, i) => {
				const name = `ucirule-${i}`;
				return [name, name];
			}));
			assert.deepEqual(reply.rules, expected, `${count} UCI names map without per-name escape forks`);
			assert.equal(reply.truncated, false);
			const invoked = fs.readFileSync(calls, 'utf8').trim().split('\n').filter(Boolean);
			assert.ok(invoked.length <= 4, `${count} UCI names must use bounded utility calls, got ${invoked.length}`);
			assert.ok(!invoked.includes('tr'),
				`UCI name mapping must not fork tr per rule: ${invoked.join(',')}`);
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function testRulesAnonymousTempSetupFailures() {
	for (const shell of ['dash', 'busybox']) {
		for (const [operation, failedAt] of [['open', 1], ['open', 2], ['unlink', 1], ['unlink', 2]]) {
			const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-anonymous-setup-'));
			const pathsFile = path.join(work, 'paths');
			try {
				makeStub(work, 'uci', '#!/bin/sh\nprintf "firewall.@rule[0].name=\'keep\'\\n"\n');
				makeStub(work, 'nft', '#!/bin/sh\nprintf \'log prefix "must-not-appear"\\n\'\n');
				makeStub(work, 'mktemp', `#!/bin/sh
n=0
[ ! -f "${work}/mk-count" ] || read -r n < "${work}/mk-count"
n=$((n + 1)); printf '%s\\n' "$n" > "${work}/mk-count"
if [ "${operation}" = open ] && [ "$n" = "${failedAt}" ]; then
	printf '%s\\n' "${work}/missing-parent/open"
else
	file=$(/usr/bin/mktemp "$@") || exit $?
	printf '%s\\n' "$file" >> "${pathsFile}"
	printf '%s\\n' "$file"
fi
`);
				makeStub(work, 'rm', `#!/bin/sh
n=0
[ ! -f "${work}/rm-count" ] || read -r n < "${work}/rm-count"
n=$((n + 1)); printf '%s\\n' "$n" > "${work}/rm-count"
if [ "${operation}" = unlink ] && [ "$n" = "${failedAt}" ]; then exit 1; fi
exec /bin/rm "$@"
`);
				const reply = JSON.parse(runRpcd(shell, ['call', 'rules'], {
					encoding: 'utf8', env: { ...process.env, PATH: `${work}:/usr/bin:/bin`, FWLIVE_TEST_TEMP_FIXTURES: '1' }
				}));
				assert.equal(reply.backend, 'nft');
				assert.equal(reply.error, 'mktemp_failed', `${shell}: ${operation}/${failedAt} must remain structured`);
				assert.deepEqual(reply.rules, { keep: 'keep' }, 'setup failure preserves UCI-only map');
				if (fs.existsSync(pathsFile))
					for (const file of fs.readFileSync(pathsFile, 'utf8').trim().split('\n'))
						assert.equal(fs.existsSync(file), false, 'failed setup cleans its own named file');
			} finally {
				if (fs.existsSync(pathsFile))
					for (const file of fs.readFileSync(pathsFile, 'utf8').trim().split('\n'))
						if (file) fs.rmSync(file, { force: true });
				fs.rmSync(work, { recursive: true, force: true });
			}
		}
	}
}

async function testRulesTempsCleanedOnKill() {
	// Track only this invocation's mktemp results, never a global /tmp snapshot:
	// other suites/requests may legitimately create matching files concurrently.
	for (const shell of ['dash', 'busybox']) {
		// Concurrent invocations must clean only their own files/descriptors.
		await Promise.all([['SIGTERM', 'dump'], ['SIGKILL', 'dump'], ['SIGKILL', 'tsv']].map(async ([signal, stage]) => {
			const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-rules-kill-'));
			const pathsFile = path.join(work, 'paths');
			const startedFile = path.join(work, 'started');
			let child;
			try {
				makeStub(work, 'mktemp', `#!/bin/sh
file=$(/usr/bin/mktemp "$@") || exit $?
printf '%s\\n' "$file" >> "${pathsFile}"
printf '%s\\n' "$file"
`);
				makeStub(work, 'uci', '#!/bin/sh\nexit 0\n');
				makeStub(work, 'nft', stage === 'dump' ? `#!/bin/sh
printf '%s\\n' "$$" > "${startedFile}"
exec /bin/sleep 20
` : '#!/bin/sh\nprintf \'log prefix "fixture"\\n\'\n');
				makeStub(work, 'awk', stage === 'tsv' ? `#!/bin/sh
case "$*" in
	*mode=prepared*) printf '%s\\n' "$$" > "${startedFile}"; exec /bin/sleep 20 ;;
esac
exec /usr/bin/awk "$@"
` : '#!/bin/sh\nexec /usr/bin/awk "$@"\n');
				const env = { ...process.env, PATH: `${work}:/usr/bin:/bin`, FWLIVE_TEST_TEMP_FIXTURES: '1' };
				const args = shell === 'busybox'
					? busyboxRpcdArgs(RPCD, ['call', 'rules'], { env })
					: [RPCD, 'call', 'rules'];
				// Exercise the empty marker seen between shell redirection and printf.
				if (stage === 'tsv')
					fs.writeFileSync(startedFile, '');
				child = spawn(shell === 'dash' ? '/bin/dash' : 'busybox', args, {
					env,
					detached: true, stdio: 'ignore'
				});
				const deadline = Date.now() + 3000;
				let marker = '';
				while (Date.now() < deadline) {
					if (fs.existsSync(startedFile)) {
						marker = fs.readFileSync(startedFile, 'utf8');
						if (marker.endsWith('\n')) break;
					}
					await new Promise((resolve) => setTimeout(resolve, 10));
				}
				assert.match(marker, /^[1-9]\d*\n$/, `${shell}: ${stage} must publish its PID`);
				const helperPid = Number(marker);
				const paths = fs.readFileSync(pathsFile, 'utf8').trim().split('\n');
				assert.equal(paths.length, stage === 'tsv' ? 2 : 1, 'the selected phase must create its actual temporaries');
				const exited = new Promise((resolve, reject) => {
					const timer = setTimeout(() => reject(new Error('plugin signal exit exceeded bound')), 3000);
					child.once('exit', () => { clearTimeout(timer); resolve(); });
				});
				child.kill(signal);
				await exited;
				for (const file of paths)
					assert.equal(fs.existsSync(file), false, `${shell}: ${signal}/${stage} must leave no owned pathname: ${file}`);
				if (signal === 'SIGKILL') {
					// This intentionally demonstrates the accepted residual, not full
					// cleanup: a surviving helper retains the unlinked tmpfs inode.
					process.kill(helperPid, 0);
					const fdDir = `/proc/${helperPid}/fd`;
					const held = fs.readdirSync(fdDir).some((fd) => {
						try { return paths.some((file) => fs.readlinkSync(path.join(fdDir, fd)) === file + ' (deleted)'); }
						catch { return false; }
					});
					assert.ok(held, 'surviving helper can retain anonymous tmpfs storage after plugin-only SIGKILL');
				}
			} finally {
				// This detached process group belongs only to this fixture. No
				// global process pattern or foreign temp sweep is used.
				if (child && child.pid) {
					try { process.kill(-child.pid, 'SIGKILL'); } catch (error) { if (error.code !== 'ESRCH') throw error; }
				}
				if (fs.existsSync(pathsFile))
					for (const file of fs.readFileSync(pathsFile, 'utf8').trim().split('\n'))
						if (file) fs.rmSync(file, { force: true });
				fs.rmSync(work, { recursive: true, force: true });
			}
		}));
	}
}

function testBusyboxPathShadowGetent() {
	// getent is not on the production resolve path (#218/#228).
	// PATH-shadow coverage is testBusyboxPathShadowNslookup (the replacement).
	// A "must not run" stub is not PATH-shadow coverage — do not add one.
	const src = fs.readFileSync(RPCD, 'utf8');
	assert.equal(src.includes('getent'), false,
		'rpcd/fwlive must not call getent; resolve uses nslookup (#218/#228)');
}


async function run() {
	testChildProcessTimeouts();
	await testProductionNft();
	testNftPrefixNormalization();
	testDashFlagUnlabeledPrefix();
	testDuplicateKeys();
	testIdempotentNormalization();
	testEmptyPrefixGuard();
	testUciStreamMergeAndCollision();
	testFw4LabeledBeatsCosmetic();
	testPollClampLinesContract();
	testNoMktempGracefulDegradation();
	testTsvAwkFailureKeepsStructuredReply();
	testTruncatedWithEnrichmentFailure();
	testRulesMapKeyBound();
	testRulesMapLineBound();
	testUciShowOnce();
	testUciTargetsMap();
	testQuotedRuleMemberBoundaries();
	testDuplicateRuleTargets();
	testExactTargetDoesNotAuthorizeAmbiguousFold();
	testTruncatedUciSuppressesTargets();
	testUciNameWalkBound();
	testRulesMapByteBound();
	testRulesReplyByteBoundWithTargets();
	testGlobMetacharDedup();
	testTmpDirSticky();
	testTmpDirStickyBusybox();
	testUciWhitespaceNames();
	testUciStyleNameCharset();
	testResolveNslookup();
	testResolveDedupesBeforeLookup();
	testRulesPrefixUtilitiesAreBounded();
	testRulesAnonymousTempSetupFailures();
	await testRulesTempsCleanedOnKill();
	testBusyboxPathShadowNslookup();
	testBusyboxPathShadowTimeout();
	testBusyboxPathShadowJsonfilter();
	testBusyboxPathShadowStat();
	testBusyboxPathShadowGetent();
	console.log('fwlive rules map tests passed');
}

function testChildProcessTimeouts() {
	assert.equal(withChildProcessTimeout().timeout, DEFAULT_TIMEOUT_MS,
		'child helpers must apply their default timeout');
	assert.equal(withChildProcessTimeout({ timeout: DEFAULT_TIMEOUT_MS * 2 }).timeout,
		DEFAULT_TIMEOUT_MS, 'caller options must not remove the helper time bound');
	assert.equal(withChildProcessTimeout({ shell: true }).shell, false,
		'child helpers must keep executable and argv separate from shell parsing');
	const result = spawnSync(process.execPath, ['-e', 'setTimeout(() => {}, 2000)'], {
		encoding: 'utf8',
		timeout: 200
	});
	assert.equal(result.error && result.error.code, 'ETIMEDOUT',
		'a hung child must fail at the timeout');
}

run().catch((error) => { console.error(error); process.exitCode = 1; });
