#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const {
	DEFAULT_TIMEOUT_MS,
	execFileSync,
	spawnSync,
	withChildProcessTimeout
} = require('./lib/child-process-timeout');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const core = require('../core/fwlive-log.js');

const ROOT = path.join(__dirname, '..');
const IS_FW = path.join(ROOT,
	'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-is-firewall-event.sh');
const FILTER_SH = path.join(ROOT,
	'openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-log-filter.sh');
const FIXTURE = path.join(__dirname, 'fixtures', 'logread-mixed.json');
/* Override with SH='busybox sh' for ash parity (#103). */
const SHELL = (() => {
	const requested = process.env.SH || 'sh';
	if (requested === 'sh')
		return { command: 'sh', args: [] };
	if (requested === 'busybox sh')
		return { command: 'busybox', args: ['sh'] };
	throw new Error("SH must be exactly 'sh' or 'busybox sh'");
})();
const SH_LABEL = SHELL.args.length ? SHELL.command + ' ' + SHELL.args.join(' ') : SHELL.command;
const USING_BUSYBOX_SH = SHELL.command === 'busybox';

function shSpawn(scriptOrFile, opts) {
	if (opts && opts.argvFile) {
		return spawnSync(SHELL.command, SHELL.args.concat([opts.argvFile]), {
			input: opts.input,
			encoding: opts.encoding || 'utf8',
			env: opts.env || process.env
		});
	}
	return execFileSync(SHELL.command, SHELL.args.concat(['-c', scriptOrFile]), {
		encoding: 'utf8',
		env: opts && opts.env ? opts.env : process.env
	});
}

function filterSpawn(args, opts) {
	return spawnSync(SHELL.command, SHELL.args.concat([FILTER_SH]).concat(args || []), {
		input: opts && opts.input,
		encoding: opts && opts.encoding ? opts.encoding : 'utf8',
		env: opts && opts.env ? opts.env : process.env
	});
}

function shellIsFirewall(msg) {
	const out = shSpawn(
		'. "$IS_FW" && is_firewall_event_msg "$FW_MSG" && echo yes || echo no',
		{ env: { ...process.env, FILTER_DIR: path.dirname(IS_FW), IS_FW: IS_FW, FW_MSG: msg } }
	).trim();
	return out === 'yes';
}

function runMsgParity() {
	const fixture = JSON.parse(fs.readFileSync(FIXTURE, 'utf8'));
	const extra = [
		{ msg: 'fw4: ACCEPT without key values' },
		{ msg: '[  239.247521] fwlive-pingIN=lo OUT= SRC=127.0.0.1 DST=127.0.0.1 PROTO=ICMP' },
		{ msg: '[  123.456789] fwlive-ping: IN=br-lan OUT= SRC=192.168.1.10 DST=192.168.1.1 PROTO=ICMP' },
		{ msg: 'iptables: DROP IN=wan OUT= SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22' },
		{ msg: '' },
		{ msg: '   ' },
		/* #58 edge cases — keep shell/JS parity honest across engines */
		{ msg: 'IN=wan OUT= SRC=2001:db8::1 DST=2001:db8::2 PROTO=TCP SPT=1234 DPT=443' },
		{ msg: '\tIN=wan OUT= SRC=203.0.113.9 DST=192.0.2.9 PROTO=UDP SPT=53 DPT=53\n' },
		{ msg: 'kernel: IN=wan OUT= SRC=203.0.113.10 DST=192.0.2.10 PROTO=ICMP' },
		{ msg: 'fw4rejectIN=wan OUT= SRC=203.0.113.11 DST=192.0.2.11 PROTO=TCP DPT=22' },
		{ msg: 'IN=wan OUT= SRC=203.0.113.12 DST=192.0.2.12 PROTO=TCP MAC=aa:bb:cc:dd:ee:ff PASS=noise' },
		{ msg: 'not-a-firewall-line at all' },
		{ msg: 'Dnsmasq[123]: query[A] example.com from 192.168.1.1' },
		{ msg: 'PROCD[1]: service did something' },
		/* #100 — prefix boundary: word-suffix must not match non-firewall daemon glob */
		{ msg: 'dnsmasqfoo: IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP' },
		{ msg: 'x DST= DROP' },
		{ msg: 'IN=wan OUT= SRC= DST=2001:db8::2 PROTO=TCP' },
		/* #499 — leading whitespace before daemon prefix must trim like shell */
		{ msg: '  dnsmasq[1]: IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP' },
		{ msg: ' wpad[1]: IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP DROP' },
		{ msg: ' IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP' },
		/* #620 — NBSP + daemon + netfilter KVs: JS-false/awk-true without spec trim */
		{ msg: '\u00a0dnsmasq[1]: IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP DROP' }
	];

	for (const entry of fixture.log.concat(extra)) {
		const js = core.isFirewallEvent(entry);
		const sh = shellIsFirewall(entry.msg || '');
		assert.equal(sh, js, `parity mismatch for: ${JSON.stringify(entry.msg)}`);
	}
}

let jsonfilterModeLogged = false;
function logJsonfilterMode(msg) {
	if (jsonfilterModeLogged) return;
	jsonfilterModeLogged = true;
	console.error(msg);
}

function jsonfilterPathEnv() {
	const jf = spawnSync('sh', ['-c', 'command -v jsonfilter'], { encoding: 'utf8' });
	if (jf.status === 0 && jf.stdout.trim()) {
		logJsonfilterMode('using host jsonfilter');
		return { env: process.env, cleanup: function() {} };
	}

	/* Stub envelope: @.log[*] extract plus -t '@.log'; stdin or -s; reject
	   -s >128 KiB (#234). Empty arrays exit 1 like OpenWrt jsonfilter (#932).
	   No streaming, no other expressions, no OpenWrt error encodings. */
	logJsonfilterMode('using jsonfilter stub (@.log[*] + -t @.log; empty array rc=1; -s >128KiB rejected)');
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-jf-'));
	fs.writeFileSync(path.join(stubDir, 'jsonfilter'), [
		'#!/usr/bin/env node',
		"'use strict';",
		'const fs = require("fs");',
		'let input = "";',
		'let expr = "";',
		'let typeExpr = "";',
		'let usedS = false;',
		'const argv = process.argv.slice(2);',
		'for (let i = 0; i < argv.length; i++) {',
		'\tif (argv[i] === "-s" && i + 1 < argv.length) { input = argv[++i]; usedS = true; }',
		'\telse if (argv[i] === "-e" && i + 1 < argv.length) expr = argv[++i];',
		'\telse if (argv[i] === "-t" && i + 1 < argv.length) typeExpr = argv[++i];',
		'}',
		'/* Host stand-in for Linux MAX_ARG_STRLEN (#234): reject huge -s. */',
		'if (usedS && Buffer.byteLength(input, "utf8") > 128 * 1024) process.exit(1);',
		'if (!usedS) input = fs.readFileSync(0, "utf8");',
		'let data;',
		'try { data = JSON.parse(input); } catch (e) { process.exit(1); }',
		'if (typeExpr) {',
		'\tif (typeExpr !== "@.log") process.exit(1);',
		'\tif (data && Array.isArray(data.log)) { process.stdout.write("array\\n"); process.exit(0); }',
		'\tprocess.exit(1);',
		'}',
		'if (expr !== "@.log[*]") process.exit(1);',
		'const log = (data && Array.isArray(data.log)) ? data.log : [];',
		'if (log.length === 0) process.exit(1);',
		'for (const e of log) process.stdout.write(JSON.stringify(e) + "\\n");',
		''
	].join('\n'), { mode: 0o755 });
	return {
		env: { ...process.env, PATH: stubDir + path.delimiter + (process.env.PATH || '') },
		cleanup: function() { fs.rmSync(stubDir, { recursive: true, force: true }); }
	};
}

function assertFilterParity(payload, env) {
	const filtered = shSpawn(null, {
		argvFile: FILTER_SH, input: payload, encoding: 'utf8', env: env
	});
	assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
	const shellOut = JSON.parse(filtered.stdout);
	const jsMsgs = JSON.parse(payload).log
		.filter((e) => core.isFirewallEvent(e))
		.map((e) => e.msg)
		.sort();
	const shMsgs = (shellOut.log || []).map((e) => e.msg).sort();
	assert.deepEqual(shMsgs, jsMsgs);
	assert.equal(shellOut.error, undefined, 'parity payload must stay healthy');
	assert.equal(shellOut.messages_received, JSON.parse(payload).log.length,
		'messages_received must count every enumerated log entry before filtering');
}

function runJsonParity() {
	if (!fs.existsSync(FILTER_SH))
		throw new Error('missing fwlive-log-filter.sh');

	const jf = jsonfilterPathEnv();
	try {
		assertFilterParity(fs.readFileSync(FIXTURE, 'utf8'), jf.env);
		assertFilterParity(JSON.stringify({ log: [] }), jf.env);
		assertFilterParity(JSON.stringify({
			log: [
				{ msg: 'fw4: DROP\bIN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP' },
				{ msg: 'fw4: DROP\fIN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP' },
				{ msg: 'fw4: DROP' + String.fromCharCode(1) + 'IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP' }
			]
		}), jf.env);
	} finally {
		jf.cleanup();
	}
}

function runTempDirGuards() {
	const jf = jsonfilterPathEnv();
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-filter-tmp-'));
	const payload = JSON.stringify({ log: [] });
	try {
		fs.chmodSync(dir, 0o777);
		let filtered = filterSpawn([dir], {
			input: payload,
			encoding: 'utf8',
			env: jf.env
		});
		assert.notEqual(filtered.status, 0, 'non-sticky filter directory must fail');
		assert.equal(JSON.parse(filtered.stdout).error, 'filter_tempfile_failed');

		fs.chmodSync(dir, 0o1777);
		filtered = filterSpawn([dir], {
			input: payload,
			encoding: 'utf8',
			env: jf.env
		});
		assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
		assert.equal(JSON.parse(filtered.stdout).messages_received, 0);
	} finally {
		jf.cleanup();
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

function runSignalCleanup() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-filter-signal-'));
	const tmpDir = path.join(work, 'tmp');
	const stubDir = path.join(work, 'bin');
	const childPid = path.join(work, 'jsonfilter.pid');
	const output = path.join(work, 'stdout');
	const error = path.join(work, 'stderr');
	fs.mkdirSync(tmpDir);
	fs.mkdirSync(stubDir);
	fs.chmodSync(tmpDir, 0o1777);
	fs.writeFileSync(path.join(stubDir, 'jsonfilter'), [
		'#!/bin/sh',
		'printf "%s" "$$" >"$FWLIVE_JSONFILTER_PID"',
		'trap "exit 0" 1 2 3 15',
		'while :; do sleep 1; done',
		''
	].join('\n'), { mode: 0o755 });
	try {
		assert.ok(SHELL.command, 'signal test requires a shell command');
		const controller = [
			'_filter_pid=',
			'_child_pid=',
			'_cleanup() {',
			'\tif [ -n "$_filter_pid" ]; then kill -KILL "$_filter_pid" 2>/dev/null || true; wait "$_filter_pid" 2>/dev/null || true; fi',
			'\tif [ -n "$_child_pid" ]; then kill -KILL "$_child_pid" 2>/dev/null || true; wait "$_child_pid" 2>/dev/null || true; fi',
			'}',
			'trap _cleanup 0 1 2 3 15',
			'if [ -n "$FWLIVE_SHELL_ARG" ]; then',
			'\t"$FWLIVE_SHELL_CMD" "$FWLIVE_SHELL_ARG" "$FWLIVE_FILTER" "$FWLIVE_TMP" </dev/null >"$FWLIVE_OUT" 2>"$FWLIVE_ERR" &',
			'else',
			'\t"$FWLIVE_SHELL_CMD" "$FWLIVE_FILTER" "$FWLIVE_TMP" </dev/null >"$FWLIVE_OUT" 2>"$FWLIVE_ERR" &',
			'fi',
			'_filter_pid=$!',
			'_i=0; while [ "$_i" -lt 100 ]; do',
			'\t[ -s "$FWLIVE_JSONFILTER_PID" ] && break',
			'\t_i=$((_i + 1)); sleep 0.01',
			'done',
			'[ -s "$FWLIVE_JSONFILTER_PID" ] || { echo "jsonfilter did not start" >&2; exit 1; }',
			'_child_pid=$(cat "$FWLIVE_JSONFILTER_PID")',
			'kill -TERM "$_filter_pid"',
			'sleep 0.05',
			'kill -TERM "$_child_pid" 2>/dev/null || true',
			'_i=0; while [ "$_i" -lt 100 ]; do',
			'\tkill -0 "$_filter_pid" 2>/dev/null || break',
			'\t_i=$((_i + 1)); sleep 0.01',
			'done',
			'if kill -0 "$_filter_pid" 2>/dev/null; then echo "filter did not terminate" >&2; exit 1; fi',
			'wait "$_filter_pid"',
			'_status=$?',
			'_filter_pid=',
			'[ "$_status" -eq 143 ] || { echo "filter status=$_status, want 143" >&2; cat "$FWLIVE_OUT" "$FWLIVE_ERR" >&2; exit 1; }',
			'kill -TERM "$_child_pid" 2>/dev/null || true',
			'_i=0; while [ "$_i" -lt 50 ]; do',
			'\tkill -0 "$_child_pid" 2>/dev/null || break',
			'\t_i=$((_i + 1)); sleep 0.01',
			'done',
			'kill -KILL "$_child_pid" 2>/dev/null || true',
			'wait "$_child_pid" 2>/dev/null || true',
			'_child_pid=',
			'set -- "$FWLIVE_TMP"/fwlive-filter*',
			'[ ! -e "$1" ] || { echo "signal left tempfile: $1" >&2; exit 1; }'
		].join('\n');
		const r = spawnSync('/bin/sh', ['-c', controller], {
			encoding: 'utf8',
			env: {
				...process.env,
				PATH: stubDir + path.delimiter + (process.env.PATH || ''),
				FWLIVE_FILTER: FILTER_SH,
			FWLIVE_SHELL_CMD: SHELL.command,
			FWLIVE_SHELL_ARG: SHELL.args[0] || '',
				FWLIVE_TMP: tmpDir,
				FWLIVE_JSONFILTER_PID: childPid,
				FWLIVE_OUT: output,
				FWLIVE_ERR: error
			}
		});
		assert.equal(r.status, 0, r.stderr || r.stdout);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function runMktempFailure() {
	const jf = jsonfilterPathEnv();
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-filter-mktemp-'));
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-mktemp-stub-'));
	const stubMarker = path.join(stubDir, 'mktemp-called');
	const payload = JSON.stringify({ log: [] });
	try {
		fs.chmodSync(dir, 0o1777);
		fs.writeFileSync(path.join(stubDir, 'mktemp'), [
			'#!/bin/sh',
			'printf called >"' + stubMarker + '"',
			'exit 1',
			''
		].join('\n'), { mode: 0o755 });
		let env = {
			...jf.env,
			PATH: stubDir + path.delimiter + (jf.env.PATH || process.env.PATH || '')
		};
		let filtered = filterSpawn([dir], {
			input: payload,
			encoding: 'utf8',
			env
		});
		if (filtered.status === 0 && USING_BUSYBOX_SH) {
			// BusyBox ash resolves mktemp as a builtin, so PATH shadowing does
			// not reach the production guard. Sticky + owner r-x (01500) still
			// passes -d/-k and makes builtin mktemp fail for a non-root owner.
			// 01577 was still group/other-writable, so mktemp could succeed.
			// Root bypasses DAC, so fall back to a regular file at the path
			// (same error token, every uid).
			fs.chmodSync(dir, 0o1500);
			filtered = filterSpawn([dir], {
				input: payload,
				encoding: 'utf8',
				env: jf.env
			});
			if (filtered.status === 0) {
				fs.rmSync(dir, { recursive: true, force: true });
				fs.writeFileSync(dir, 'not a directory\n');
				filtered = filterSpawn([dir], {
					input: payload,
					encoding: 'utf8',
					env: jf.env
				});
			}
		} else {
			assert.ok(fs.existsSync(stubMarker), 'PATH-shadowed mktemp must run on dash/sh');
		}
		assert.notEqual(filtered.status, 0, 'mktemp failure must exit non-zero');
		assert.equal(JSON.parse(filtered.stdout).error, 'filter_tempfile_failed');
		if (fs.statSync(dir).isDirectory()) {
			const leftovers = fs.readdirSync(dir).filter((f) => f.startsWith('fwlive-filter.'));
			assert.equal(leftovers.length, 0, 'mktemp failure must not leave partial temp files');
		}
	} finally {
		jf.cleanup();
		fs.rmSync(dir, { recursive: true, force: true });
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function runSymlinkTempDir() {
	const jf = jsonfilterPathEnv();
	const realDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-filter-real-'));
	const linkDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-filter-link-'));
	const payload = JSON.stringify({ log: [] });
	try {
		fs.chmodSync(realDir, 0o1777);
		fs.rmSync(linkDir, { recursive: true, force: true });
		fs.symlinkSync(realDir, linkDir);
		const filtered = filterSpawn([linkDir], {
			input: payload,
			encoding: 'utf8',
			env: jf.env
		});
		assert.notEqual(filtered.status, 0, 'symlink filter directory must fail');
		assert.equal(JSON.parse(filtered.stdout).error, 'filter_tempfile_failed');
	} finally {
		jf.cleanup();
		fs.rmSync(linkDir, { force: true });
		fs.rmSync(realDir, { recursive: true, force: true });
	}
}

function runJsonGetMsgEscapes() {
	const cases = [
		'{"msg":"fw4: DROP\\bIN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP"}',
		'{"msg":"fw4: DROP\\fIN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP"}',
		'{"msg":"fw4: DROP\\u0009IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP"}',
		'{"msg":"fw4: DROP\\u0001IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP"}',
		'{"msg":"euro\\u20acrule IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP DROP"}',
		'{"msg":"cafe\\u00e9rule IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP DROP"}'
	];
	for (const line of cases) {
		const out = shSpawn(
			'. "$IS_FW" && printf \'%s\\n\' "$LINE" | _fwlive_filter_json_entries',
			{ env: { ...process.env, FILTER_DIR: path.dirname(IS_FW), IS_FW: IS_FW, LINE: line } }
		);
		assert.ok(out.includes('IN=wan'), 'json_get_msg dropped classify for ' + line);
	}
}

function runJsonModeTwoEntries() {
	/* #780 — MODE=json is a comma-joined fragment, not one record per line. */
	const keep1 = '{"msg":"fw4: DROP IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP"}';
	const noise = '{"msg":"dnsmasq[1]: query example.com"}';
	const keep2 = '{"msg":"fw4: ACCEPT IN=lan OUT= SRC=192.168.1.10 DST=192.168.1.1 PROTO=UDP"}';
	const env = { ...process.env, FILTER_DIR: path.dirname(IS_FW), IS_FW: IS_FW,
		L1: keep1, NOISE: noise, L2: keep2 };
	assert.equal(shSpawn(
		'. "$IS_FW" && printf \'%s\\n\' "$NOISE" | _fwlive_filter_json_entries',
		{ env: env }
	), '', 'MODE=json must emit empty output for zero matches');
	assert.equal(shSpawn(
		'. "$IS_FW" && printf \'%s\\n\' "$L1" | _fwlive_filter_json_entries',
		{ env: env }
	), keep1, 'MODE=json must emit one bare record without comma or newline');
	const out = shSpawn(
		'. "$IS_FW" && printf \'%s\\n\' "$L1" "$NOISE" "$L2" | _fwlive_filter_json_entries',
		{
			env: env
		}
	);
	assert.equal(out, keep1 + ',' + keep2,
		'MODE=json must join matching records with a comma and no array wrapper');
	assert.equal(out.indexOf('\n'), -1, 'MODE=json must not emit a newline');
	assert.ok(!out.includes('dnsmasq'), 'MODE=json must drop non-firewall records');
}

function jsonGetMsgReply(line) {
	return shSpawn(
		'. "$IS_FW" && printf \'%s\\n\' "$LINE" | _fwlive_filter_json_reply',
		{ env: { ...process.env, FILTER_DIR: path.dirname(IS_FW), IS_FW: IS_FW, LINE: line } }
	);
}

function runSummaryControlEscaping() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-summary-escape-'));
	try {
		// Call the actual generated function, not a copied implementation. MODE=json
		// suppresses the classifier's empty-input END output for this driver.
		const driver = path.join(work, 'escape.awk');
		fs.writeFileSync(driver, 'BEGIN { for (n = 1; n < 32; n++) printf "\\\"%s\\\"\\n", json_escape("A" sprintf("%c", n) "B"); printf "\\\"%s\\\"\\n", json_escape("A" sprintf("%c", 127) "B") }\n');
		const raw = shSpawn('LC_ALL=C awk -v MODE=json -f "$CLASSIFIER" -f "$DRIVER" </dev/null', {
			env: { ...process.env, CLASSIFIER: path.join(path.dirname(IS_FW), 'fwlive-is-firewall-event.awk'), DRIVER: driver }
		});
		const codes = Array.from({ length: 31 }, (_, i) => i + 1).concat(127);
		const encoded = raw.trim().split('\n');
		assert.equal(encoded.length, codes.length);
		for (let i = 0; i < codes.length; i++) {
			const code = codes[i];
			const value = 'A' + String.fromCharCode(code) + 'B';
			assert.equal(JSON.parse(encoded[i]), value, `summary escaper byte ${code} must round-trip`);
			const escape = ({ 9: '\\t', 10: '\\n', 13: '\\r' })[code] || '\\u' + code.toString(16).padStart(4, '0');
			assert.equal(encoded[i], '"A' + escape + 'B"', `byte ${code} uses the independent JSON encoding contract`);
		}
		// These non-whitespace controls survive summary KV parsing. Two distinct
		// values must not collapse to the same space-bearing talker string.
		for (const code of [1, 31, 127]) {
			const value = 'A' + String.fromCharCode(code) + 'B';
			const body = jsonGetMsgReply(JSON.stringify({ msg: 'fw4: DROP IN=wan SRC=' + value + ' DST=192.0.2.1 PROTO=TCP' }));
			assert.equal(JSON.parse(body).summary.top_talkers[0].value, value);
			assert.ok(body.includes('\\u' + code.toString(16).padStart(4, '0')), 'the shipped reply encodes the control');
		}
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function runJsonGetMsgUnicodeSummary() {
	const euro = jsonGetMsgReply(
		'{"msg":"euro\\u20acrule IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP DROP"}'
	);
	const euroOut = JSON.parse(euro);
	assert.equal(euroOut.summary.top_rules[0].value, 'eurorule',
		'\\u20ac outside 1..255 is collapsed; summary is ASCII/Latin-1 oriented');

	const e9 = jsonGetMsgReply(
		'{"msg":"fw4: DROP IN=wan OUT= SRC=cafe\\u00e9host DST=192.0.2.1 PROTO=TCP"}'
	);
	assert.ok(!e9.includes('"value":"cafehost"'),
		'\\u00e9 must not vanish from summary top_talkers');
	assert.ok(/"value":"cafe.+host"/.test(e9),
		'\\u00e9 Latin-1 fast path must keep cafe…host');

	const nul = JSON.parse(jsonGetMsgReply(
		'{"msg":"AB\\u0000CD IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP DROP"}'
	));
	assert.equal(nul.summary.top_rules[0].value, 'ABCD',
		'\\u0000 cannot live in BusyBox awk strings; json_get_msg drops NUL');
}

function runEmptyMalformedInput() {
	const jf = jsonfilterPathEnv();
	try {
		for (const input of ['', '{not-json', '{}', '{"log":null}', '{"log":{}}']) {
			const filtered = shSpawn(null, {
				argvFile: FILTER_SH, input, encoding: 'utf8', env: jf.env
			});
			assert.notEqual(filtered.status, 0, 'malformed input must remain an error');
			assert.equal(JSON.parse(filtered.stdout).error, 'filter_failed',
				'jsonfilter failure must not become a healthy empty result');
		}
	} finally {
		jf.cleanup();
	}
}

function runSummaryContract() {
	const jf = jsonfilterPathEnv();
	const payload = JSON.stringify({
		log: [
			{ msg: 'fw4: DROP IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP' },
			{ msg: 'fw4: DROP IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP' },
			{ msg: 'fw4: ACCEPT IN=wan SRC=203.0.113.2 DST=192.0.2.1 PROTO=TCP' },
			{ msg: 'netifd: link ready' }
		]
	});
	try {
		const filtered = shSpawn(null, {
			argvFile: FILTER_SH, input: payload, encoding: 'utf8', env: jf.env
		});
		assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
		const out = JSON.parse(filtered.stdout);
		assert.equal(out.summary.scope, 'top of shown sample');
		assert.equal(out.summary.top_drops[0].value, 'drop');
		assert.equal(out.summary.top_drops[0].count, 2);

		const allowPingSummary = JSON.stringify({
			log: [
				{
					msg: 'Allow-Ping: IN=br-lan OUT= SRC=192.168.1.10 DST=192.168.1.1 LEN=84 PROTO=ICMP'
				},
				{
					msg: 'Allow-Ping: DROP IN=wan OUT= SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22'
				},
				{
					msg: 'drop wan in: IN=wan OUT= SRC=203.0.113.6 DST=192.168.1.1 PROTO=TCP DPT=22'
				}
			]
		});
		const allowPingFiltered = shSpawn(null, {
			argvFile: FILTER_SH, input: allowPingSummary, encoding: 'utf8', env: jf.env
		});
		assert.equal(allowPingFiltered.status, 0, allowPingFiltered.stderr || allowPingFiltered.stdout);
		const allowPingOut = JSON.parse(allowPingFiltered.stdout).summary;
		assert.deepEqual(allowPingOut.top_drops, [{ value: 'drop', count: 2 }],
			'Allow-Ping without verdict must not count as pass; zone drop wan in stays drop');

		const whitespaceHintIface = 'Allow-Ping IN=br-DROP OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP';
		const whitespaceHintDeny = 'Allow-Ping IN=br-ACCEPT OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP DROP';
		const gluedHintIface = 'Allow-PingIN=br-DROP OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP';
		assert.equal(core.detectAction(whitespaceHintIface), 'UNKNOWN',
			'JS must keep IN= so br-DROP is not a verdict');
		assert.equal(core.detectAction(whitespaceHintDeny), 'DROP',
			'JS must still see a later DROP after IN=br-ACCEPT');
		assert.equal(core.detectAction(gluedHintIface), 'UNKNOWN',
			'JS glue plus hint strip must keep IN=br-DROP out of the verdict scan');
		const kvKeyHintSummary = JSON.stringify({
			log: [
				{ msg: whitespaceHintIface },
				{ msg: whitespaceHintDeny },
				{ msg: gluedHintIface }
			]
		});
		const kvKeyHintFiltered = shSpawn(null, {
			argvFile: FILTER_SH, input: kvKeyHintSummary, encoding: 'utf8', env: jf.env
		});
		assert.equal(kvKeyHintFiltered.status, 0, kvKeyHintFiltered.stderr || kvKeyHintFiltered.stdout);
		const kvKeyHintOut = JSON.parse(kvKeyHintFiltered.stdout).summary;
		assert.deepEqual(kvKeyHintOut.top_drops, [{ value: 'drop', count: 1 }],
			'whitespace/glued hints must keep the first KV key; br-DROP is not a drop');

		const colonVerdict = 'DROP: IN=wan OUT= SRC=192.0.2.3 DST=192.0.2.4 PROTO=TCP';
		assert.equal(core.detectAction(colonVerdict), 'DROP',
			'JS must keep a colon-tagged DROP prefix as the verdict');
		const colonVerdictSummary = JSON.stringify({ log: [{ msg: colonVerdict }] });
		const colonVerdictFiltered = shSpawn(null, {
			argvFile: FILTER_SH, input: colonVerdictSummary, encoding: 'utf8', env: jf.env
		});
		assert.equal(colonVerdictFiltered.status, 0, colonVerdictFiltered.stderr || colonVerdictFiltered.stdout);
		assert.deepEqual(JSON.parse(colonVerdictFiltered.stdout).summary.top_drops,
			[{ value: 'drop', count: 1 }],
			'colon-tagged DROP prefix must still count in the shell summary');

		const fw4Hint = 'fw4: Drop-Guest IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP';
		const fw4Drop = 'fw4: DROP IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP';
		assert.equal(core.detectAction(fw4Hint), 'UNKNOWN',
			'JS must strip Drop-Guest after fw4:');
		assert.equal(core.detectAction(fw4Drop), 'DROP',
			'JS must keep a real DROP after fw4:');
		const fw4HintSummary = JSON.stringify({ log: [{ msg: fw4Hint }, { msg: fw4Drop }] });
		const fw4HintFiltered = shSpawn(null, {
			argvFile: FILTER_SH, input: fw4HintSummary, encoding: 'utf8', env: jf.env
		});
		assert.equal(fw4HintFiltered.status, 0, fw4HintFiltered.stderr || fw4HintFiltered.stdout);
		assert.deepEqual(JSON.parse(fw4HintFiltered.stdout).summary.top_drops,
			[{ value: 'drop', count: 1 }],
			'fw4: Drop-Guest must not count as a drop in the shell summary');

		const ifaceVerdict = JSON.stringify({
			log: [
				{
					msg: 'kernel: IN=br-drop OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0'
				},
				{
					msg: 'kernel: IN=br-accept OUT= SRC=192.0.2.10 DST=198.51.100.20 LEN=60 PROTO=TCP SPT=12345 DPT=443 WINDOW=65535 RES=0x00 SYN URGP=0'
				}
			]
		});
		const ifaceFiltered = shSpawn(null, {
			argvFile: FILTER_SH, input: ifaceVerdict, encoding: 'utf8', env: jf.env
		});
		assert.equal(ifaceFiltered.status, 0, ifaceFiltered.stderr || ifaceFiltered.stdout);
		const ifaceSummary = JSON.parse(ifaceFiltered.stdout).summary;
		assert.deepEqual(ifaceSummary.top_drops || [], [],
			'IN=br-drop must not count as a drop verdict');
		const midToken = JSON.stringify({
			log: [{
				msg: 'kernel: tagX=DROP IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP'
			}]
		});
		const midFiltered = shSpawn(null, {
			argvFile: FILTER_SH, input: midToken, encoding: 'utf8', env: jf.env
		});
		assert.equal(midFiltered.status, 0, midFiltered.stderr || midFiltered.stdout);
		assert.equal(JSON.parse(midFiltered.stdout).summary.top_drops[0].value, 'drop',
			'a verdict after a mid-token key must still count');
		assert.equal(out.summary.top_talkers[0].value, '203.0.113.1');
		assert.ok(Buffer.byteLength(JSON.stringify(out.summary), 'utf8') <= 1024,
			'summary must stay within the escaped JSON byte bound');

		const ipv6Talkers = [
			'2001:0db8:85a3:0000:0000:8a2e:0370:7334',
			'2001:0db8:85a3:0000:0000:8a2e:0370:7335',
			'2001:0db8:85a3:0000:0000:8a2e:0370:7336'
		];
		const ipv6Payload = JSON.stringify({
			log: ipv6Talkers.map(function(src) {
				return {
					msg: 'fw4: DROP IN=wan SRC=' + src + ' DST=2001:0db8:85a3:0000:0000:8a2e:0370:0001 PROTO=TCP'
				};
			})
		});
		const ipv6Filtered = shSpawn(null, {
			argvFile: FILTER_SH, input: ipv6Payload, encoding: 'utf8', env: jf.env
		});
		assert.equal(ipv6Filtered.status, 0, ipv6Filtered.stderr || ipv6Filtered.stdout);
		const ipv6Summary = JSON.parse(ipv6Filtered.stdout).summary;
		assert.equal(ipv6Summary.truncated, undefined,
			'three expanded IPv6 talkers must fit the documented 1 KiB summary cap');
		assert.deepEqual(ipv6Summary.top_talkers.map(function(row) { return row.value; }).sort(),
			ipv6Talkers.slice().sort(),
			'1 KiB cap must keep all three IPv6 talkers instead of a truncated object');
		assert.ok(Buffer.byteLength(JSON.stringify(ipv6Summary), 'utf8') <= 1024,
			'IPv6 three-talker summary must stay within the escaped JSON byte bound');
		assert.ok(Buffer.byteLength(JSON.stringify(ipv6Summary), 'utf8') > 256,
			'IPv6 three-talker summary is the 256-byte false-truncation vector');

		const disabled = shSpawn(null, {
			argvFile: FILTER_SH,
			input: payload,
			encoding: 'utf8',
			env: { ...jf.env, FWLIVE_SUMMARY: '0' }
		});
		assert.equal(disabled.status, 0, disabled.stderr || disabled.stdout);
		assert.equal(JSON.parse(disabled.stdout).summary, undefined,
			'adaptive-off filter reply must omit summary');
	} finally {
		jf.cleanup();
	}
}

function runSummaryRuleHintParity() {
	/* #622 — awk used to keep first space/colon token; JS parseRuleHint does not. */
	const jf = jsonfilterPathEnv();
	const msgs = [
		'reject wan in: IN=eth0 SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22',
		'$(id); DROP IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP'
	];
	const payload = JSON.stringify({
		log: msgs.map(function(msg) { return { msg: msg }; })
	});
	try {
		const filtered = shSpawn(null, {
			argvFile: FILTER_SH, input: payload, encoding: 'utf8', env: jf.env
		});
		assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
		const out = JSON.parse(filtered.stdout);
		assert.equal(out.log.length, msgs.length,
			'disagreeing rule-hint shapes must still classify');
		const topRules = (out.summary && out.summary.top_rules) || [];
		const listed = {};
		for (let i = 0; i < topRules.length; i++)
			listed[topRules[i].value] = topRules[i].count;
		for (let i = 0; i < msgs.length; i++) {
			const msg = msgs[i];
			const hint = core.normalizeEntry({ msg: msg }).rule_hint;
			assert.equal(hint, core.parseRuleHint(msg),
				'normalizeEntry.rule_hint must be parseRuleHint for ' + JSON.stringify(msg));
			if (hint === '')
				assert.equal(listed[hint], undefined);
			else
				assert.ok(listed[hint] > 0,
					'top_rules must list JS rule_hint ' + JSON.stringify(hint));
		}
		assert.equal(listed.reject, undefined,
			'reject without IN=/OUT=/SRC=/DST=/PROTO= lookahead is not a rule hint');
		assert.equal(listed['$(id);'], undefined,
			'$(id); prefix is not a parseRuleHint token');
		assert.deepEqual(topRules, [],
			'top_rules must match the blank Rule column for both #622 shapes');

		const extra = [
			{
				msg: '[  239.247521] fwlive-pingIN=lo OUT= SRC=127.0.0.1 DST=127.0.0.1 PROTO=ICMP',
				hint: 'fwlive-ping'
			},
			{
				msg: '[   14.808451] My Prefix IN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 LEN=84 PROTO=ICMP TYPE=8 CODE=0',
				hint: 'My Prefix'
			},
			{
				msg: '[   14.808451] My PrefixIN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 LEN=84 PROTO=ICMP TYPE=8 CODE=0',
				hint: 'My Prefix'
			},
			{
				msg: 'My Prefix IN= OUT=lo SRC=127.0.0.1 DST=127.0.0.1 PROTO=ICMP',
				hint: ''
			},
			{
				msg: '[14.8] Guest Drop Quiet: IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP',
				hint: 'Guest Drop Quiet', action: 'unknown'
			},
			...['Guest Allow Quiet:', 'Guest-Drop Quiet:'].map(prefix => ({
				msg: `[14.8] ${prefix} IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP`,
				hint: prefix.slice(0, -1), action: 'unknown'
			})),
			{
				msg: '[14.8] My Prefix: IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP',
				hint: 'My Prefix'
			},
			{
				msg: 'fw4: DROP IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP',
				hint: 'fw4'
			},
			...[
				'drop wan in:',
				'reject wan-backup out:',
				'drop WAN.2 forward:',
				'drop wan invalid ct state:'
			].map(prefix => ({
				msg: `[14.8] ${prefix} IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP`,
				hint: ''
			})),
			{
				msg: '[14.8] drop wan inbound: IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP',
				hint: 'drop wan inbound'
			},
			{
				msg: `${'a'.repeat(64)} IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP`,
				hint: 'a'.repeat(64)
			}
		];
		for (let i = 0; i < extra.length; i++) {
			const msg = extra[i].msg;
			const hint = extra[i].hint;
			assert.equal(core.parseRuleHint(msg), hint,
				'parseRuleHint must keep ' + hint + ' for ' + JSON.stringify(msg));
			const one = shSpawn(null, {
				argvFile: FILTER_SH,
				input: JSON.stringify({ log: [{ msg: msg }] }),
				encoding: 'utf8',
				env: jf.env
			});
			assert.equal(one.status, 0, one.stderr || one.stdout);
			const oneOut = JSON.parse(one.stdout);
			const rules = (oneOut.summary && oneOut.summary.top_rules) || [];
			if (extra[i].action === 'unknown')
				assert.deepEqual(oneOut.summary.top_drops, [], 'embedded verdict must not count as a drop');
			const found = {};
			for (let j = 0; j < rules.length; j++)
				found[rules[j].value] = rules[j].count;
			if (hint === '')
				assert.deepEqual(rules, [],
					'top_rules must omit a blank JS rule_hint');
			else
				assert.ok(found[hint] > 0,
					'top_rules must list JS rule_hint ' + JSON.stringify(hint));
		}
		const longToken = 'a'.repeat(384);
		const longHints = [longToken + 'X', longToken + 'Y', longToken + ' multiword'];
		const longRows = longHints.map((hint, i) => ({
			msg: `[14.8] ${hint}${i === 1 ? ': DROP' : ''} IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP`
		}));
		assert.deepEqual(longRows.map((row) => core.parseRuleHint(row.msg)), longHints);
		const sample = [longRows[0], longRows[1], longRows[2], longRows[0], longRows[2], longRows[2]];
		const long = shSpawn(null, {
			argvFile: FILTER_SH,
			input: JSON.stringify({ log: sample }),
			encoding: 'utf8',
			env: jf.env
		});
		assert.equal(long.status, 0, long.stderr || long.stdout);
		const longReply = JSON.parse(long.stdout);
		assert.deepEqual(longReply.log, sample, 'shortening summary labels must preserve event rows');
		const summary = longReply.summary;
		assert.equal(summary.truncated, undefined, 'long rule names must not discard the summary');
		assert.ok(Buffer.byteLength(JSON.stringify(summary), 'utf8') <= 1024);
		assert.deepEqual(summary.top_talkers, [{ value: '203.0.113.1', count: 6 }]);
		assert.deepEqual(summary.top_drops, [{ value: 'drop', count: 1 }]);
		assert.deepEqual(summary.top_rules, [
			{ value: 'a'.repeat(30) + '...' + 'a'.repeat(21) + ' multiword', count: 3 },
			{ value: 'a'.repeat(30) + '...' + 'a'.repeat(30) + 'X', count: 2 },
			{ value: 'a'.repeat(30) + '...' + 'a'.repeat(30) + 'Y', count: 1 }
		], 'rule labels stay within 64 bytes and full keys determine counts and ranking');
		// Full keys can differ only in the omitted middle, or a short key can
		// exactly match another key's shortened label.
		const prefix = 'p'.repeat(30);
		const suffix = 's'.repeat(31);
		const keys = ['A', 'B', 'C'].map((middle) => prefix + middle.repeat(12) + suffix);
		const short = prefix + '...' + suffix;
		function collisionSummary(ruleKeys) {
			const rows = ruleKeys.flatMap((key, i) => Array.from({ length: 3 - i }, () => ({
				msg: `[14.8] ${key}: IN=wan SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP`
			})));
			const run = (log) => {
				const result = shSpawn(null, { argvFile: FILTER_SH, input: JSON.stringify({ log }), env: jf.env });
				assert.equal(result.status, 0, result.stderr || result.stdout);
				const summary = JSON.parse(result.stdout).summary;
				assert.equal(summary.truncated, undefined);
				assert.ok(Buffer.byteLength(JSON.stringify(summary), 'utf8') <= 1024);
				assert.deepEqual(summary.top_rules.map((item) => item.count), [3, 2, 1]);
				assert.equal(new Set(summary.top_rules.map((item) => item.value)).size, 3);
				assert.ok(summary.top_rules.every((item) => Buffer.byteLength(item.value, 'utf8') <= 64));
				return summary.top_rules;
			};
			assert.deepEqual(run(rows), run(rows.slice().reverse()), 'labels do not depend on input order');
			return run(rows);
		}
		const distinct = collisionSummary(keys);
		assert.deepEqual(distinct.map((item) => item.value.match(/[ABC]+/)[0]), ['AAAAAAAAAAAA', 'BBBBBBBBBBBB', 'CCCCCCCCCCCC'],
			'collision windows expose the differing material');
		collisionSummary([short, keys[0], keys[1]]);
		assert.deepEqual(collisionSummary(keys.slice().reverse()).map((item) => item.value).reverse(),
			distinct.map((item) => item.value), 'window labels follow their keys when counts reorder');
		const fallbackKeys = [prefix + 'A' + 'x'.repeat(100) + 'A' + suffix,
			prefix + 'B' + 'x'.repeat(100) + 'A' + suffix,
			prefix + 'A' + 'x'.repeat(100) + 'C' + suffix];
		const fallback = collisionSummary(fallbackKeys);
		assert.deepEqual(fallback.map((item) => item.value.slice(-4)), [' [1]', ' [2]', ' [3]'],
			'remaining window collisions use distinct rank suffixes');
		const untaggedMultiword = extra[3].msg;
		assert.equal(core.isFirewallEvent({ msg: untaggedMultiword }), true,
			'packet classification remains based on the existing packet fields');
		assert.equal(core.parseRuleHint(untaggedMultiword), '',
			'multiword extraction must not broaden to untimestamped prose');
	} finally {
		jf.cleanup();
	}
}

function runMetacharSafety() {
	const nasty = [
		'$(reboot); IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP SPT=1 DPT=2',
		'`id` IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=UDP SPT=1 DPT=53',
		'IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP; rm -rf /',
		'IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP $(echo pwned)',
		'dropbear[1]: Bad packet length 12345'
	];

	const wantClassify = [true, true, true, true, false];
	for (let i = 0; i < nasty.length; i++) {
		const got = shellIsFirewall(nasty[i]);
		assert.equal(got, wantClassify[i],
			'shellIsFirewall(' + JSON.stringify(nasty[i]) + ')');
		assert.equal(got, core.isFirewallEvent({ msg: nasty[i] }),
			'JS/shell classify parity for metachar line ' + i);
	}

	if (!fs.existsSync(FILTER_SH))
		throw new Error('missing fwlive-log-filter.sh');

	const payload = JSON.stringify({
		log: nasty.map((msg, i) => ({ msg, id: i }))
	});
	const jf = jsonfilterPathEnv();
	try {
		const filtered = shSpawn(null, {
			argvFile: FILTER_SH, input: payload, encoding: 'utf8', env: jf.env
		});
		assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
		const out = JSON.parse(filtered.stdout);
		assert.equal(out.error, undefined, 'metachar filter must not set error');
		assert.equal(out.messages_received, nasty.length,
			'metachar filter must count every input line');
		assert.equal((out.log || []).length, 4,
			'metachar filter must keep the four firewall lines and drop dropbear');
		assert.deepEqual((out.log || []).map((e) => e.msg), nasty.slice(0, 4));
	} finally {
		jf.cleanup();
	}
}

function runUnicodeSummaryBound() {
	const unicode = '🔥'.repeat(64);
	const payload = JSON.stringify({
		log: [0, 1, 2].map((i) => ({
			msg: `${i}${unicode}: DROP IN=wan SRC=${i}${unicode} DST=192.0.2.1 PROTO=TCP`
		}))
	});
	const jf = jsonfilterPathEnv();
	try {
		const filtered = shSpawn(null, {
			argvFile: FILTER_SH, input: payload, encoding: 'utf8', env: jf.env
		});
		assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
		const summary = JSON.parse(filtered.stdout).summary;
		assert.equal(summary.truncated, undefined,
			'Unicode summary fields must fit the documented 1 KiB cap');
		assert.ok(Buffer.byteLength(JSON.stringify(summary), 'utf8') <= 1024,
			'Unicode summary must stay within the escaped JSON byte bound');
		assert.ok(Buffer.byteLength(JSON.stringify(summary), 'utf8') > 256,
			'Unicode summary is the 256-byte false-truncation vector');
	} finally {
		jf.cleanup();
	}
}

function runUnicodeFieldTruncation() {
	const unicode = '🔥'.repeat(20);
	const payload = JSON.stringify({
		log: [0, 1].map((i) => ({
			msg: `${i}: DROP IN=wan SRC=203.0.113.1${unicode} DST=192.0.2.1 PROTO=TCP`
		}))
	});
	const jf = jsonfilterPathEnv();
	try {
		const filtered = shSpawn(null, {
			argvFile: FILTER_SH, input: payload, encoding: 'utf8', env: jf.env
		});
		assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
		const summary = JSON.parse(filtered.stdout).summary;
		assert.equal(summary.truncated, undefined,
			'field truncation fixture must stay below the whole-summary fallback bound');
		const value = summary.top_talkers[0].value;
		assert.ok(Buffer.byteLength(value, 'utf8') <= 64,
			'bounded talker value must stay within the raw byte limit');
		assert.equal(Buffer.from(value, 'utf8').toString('utf8'), value,
			'bounded talker value must end on a UTF-8 character boundary');
		assert.ok(value.endsWith('🔥'), 'bounded talker value should retain complete emoji');
	} finally {
		jf.cleanup();
	}
}

function runMissingJsonfilter() {
	const stubDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-no-jf-'));
	try {
		fs.writeFileSync(path.join(stubDir, 'logger'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
		const r = spawnSync('/bin/sh', [FILTER_SH], {
			input: '{"log":[{"msg":"IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP"}]}',
			encoding: 'utf8',
			env: { ...process.env, PATH: stubDir }
		});
		assert.notEqual(r.status, 0, 'missing jsonfilter must exit non-zero');
		const j = JSON.parse(r.stdout);
		assert.equal(j.error, 'jsonfilter_missing');
		assert.deepEqual(j.log, []);
	} finally {
		fs.rmSync(stubDir, { recursive: true, force: true });
	}
}

function runMissingClassifier() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-no-classifier-'));
	const jf = jsonfilterPathEnv();
	try {
		fs.copyFileSync(FILTER_SH, path.join(work, 'fwlive-log-filter.sh'));
		fs.copyFileSync(IS_FW, path.join(work, 'fwlive-is-firewall-event.sh'));
		const r = spawnSync('/bin/sh', [path.join(work, 'fwlive-log-filter.sh')], {
			input: '{"log":[{"msg":"IN=wan OUT= SRC=1.2.3.4 DST=5.6.7.8 PROTO=TCP"}]}',
			encoding: 'utf8',
			env: jf.env
		});
		assert.notEqual(r.status, 0, 'missing classifier must exit non-zero');
		const j = JSON.parse(r.stdout);
		assert.equal(j.error, 'classifier_missing');
		assert.deepEqual(j.log, []);
	} finally {
		jf.cleanup();
		fs.rmSync(work, { recursive: true, force: true });
	}
}

function runOversizedStdin() {
	/* Stub rejects -s over 128KiB; stdin path must still classify (#234). */
	const pad = 'x'.repeat(130 * 1024);
	const payload = JSON.stringify({
		log: [
			{ msg: 'IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP', id: 1, _pad: pad }
		]
	});
	assert.ok(Buffer.byteLength(payload, 'utf8') > 128 * 1024);
	const jf = jsonfilterPathEnv();
	try {
		const filtered = shSpawn(null, {
			argvFile: FILTER_SH, input: payload, encoding: 'utf8', env: jf.env
		});
		assert.equal(filtered.status, 0, filtered.stderr || filtered.stdout);
		const out = JSON.parse(filtered.stdout);
		assert.equal(out.log.length, 1, 'oversized stdin must not collapse to empty log');
		assert.equal(out.log[0].msg,
			'IN=wan OUT= SRC=203.0.113.1 DST=192.0.2.1 PROTO=TCP');
		assert.equal(out.error, undefined);
	} finally {
		jf.cleanup();
	}
}

function run() {
	testChildProcessTimeouts();
	runMsgParity();
	runJsonParity();
	runTempDirGuards();
	runSignalCleanup();
	runMktempFailure();
	runSymlinkTempDir();
	runJsonGetMsgEscapes();
	runJsonModeTwoEntries();
	runJsonGetMsgUnicodeSummary();
	runSummaryControlEscaping();
	runEmptyMalformedInput();
	runSummaryContract();
	runSummaryRuleHintParity();
	runMetacharSafety();
	runUnicodeSummaryBound();
	runUnicodeFieldTruncation();
	runMissingJsonfilter();
	runMissingClassifier();
	runOversizedStdin();
	console.log('fwlive shell filter parity tests passed (SH=' + SH_LABEL + ')');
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

run();
