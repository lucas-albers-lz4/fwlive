#!/usr/bin/env node
'use strict';

/*
 * Targeted 24.10 integration: pinned native file worker -> shipped rpcd filter
 * and reply merge -> shipped LuCI host view. RPC authorization, legacy source
 * resolution, and jsonfilter extraction are stubbed because root-owned OpenWrt
 * package files, ubus, and the target jsonfilter binary are unavailable here.
 * The shipped shell filter/AWK classifier and reply decorator remain real.
 */
const assert = require('node:assert/strict');
const child = require('./lib/child-process-timeout');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createFwliveView } = require('./lib/load-fwlive-view');

const ROOT = path.join(__dirname, '..');
const FEED = path.join(ROOT, 'openwrt-feed/luci-app-fwlive');
const UCODE = process.env.FWLIVE_UCODE;
const UCODE_LIB = process.env.FWLIVE_UCODE_LIB;
const JSHN_PREFIX = process.env.FWLIVE_JSHN_PREFIX ||
	path.join(os.homedir(), '.cache/fwlive-jshn');
const JSHN_PAIR = path.join(JSHN_PREFIX, '24.10');
const JSHN_BIN = path.join(JSHN_PAIR, 'bin/jshn');
const JSHN_SH = path.join(JSHN_PAIR, 'share/jshn.sh');

assert.ok(UCODE && UCODE_LIB, 'Set FWLIVE_UCODE and FWLIVE_UCODE_LIB to the pinned 24.10 host build');
for (const required of [UCODE, path.join(UCODE_LIB, 'fs.so'), JSHN_BIN, JSHN_SH])
	assert.ok(fs.existsSync(required), `missing pinned integration prerequisite: ${required}`);

function writeExecutable(filename, contents) {
	fs.writeFileSync(filename, contents, { mode: 0o755 });
}

function syslogEvent(second, source) {
	return `Sat Dec  5 10:00:${String(second).padStart(2, '0')} 2026 kern.info kernel: DROP IN=wan SRC=${source} DST=192.0.2.2 PROTO=TCP DPT=22\n`;
}

function makeFixture(work) {
	const bin = path.join(work, 'bin');
	const libexec = path.join(work, 'libexec');
	const uciLib = path.join(work, 'ucode-fixtures');
	fs.mkdirSync(bin);
	fs.mkdirSync(uciLib);
	fs.cpSync(path.join(FEED, 'root/usr/libexec'), libexec, { recursive: true });
	const plugin = path.join(libexec, 'rpcd/fwlive');
	const source = fs.readFileSync(plugin, 'utf8');
	assert.match(source, /^LEGACY_POLL_SERIES=$/m);
	fs.writeFileSync(plugin, source.replace(/^LEGACY_POLL_SERIES=$/m, 'LEGACY_POLL_SERIES=24.10'));
	fs.copyFileSync(path.join(FEED, 'legacy/fwlive-poll-legacy.uc'),
		path.join(libexec, 'fwlive-poll-legacy.uc'));

	fs.writeFileSync(path.join(uciLib, 'uci.uc'), `function cursor() {
	return { get: function() { return getenv('FWLIVE_TEST_LOG_FILE'); } };
}
export { cursor };
`);

	writeExecutable(path.join(bin, 'jsonfilter'), `#!/usr/bin/env python3
import json, sys
args = sys.argv[1:]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(2)
if args[:1] == ['-t'] and args[1:] == ['@.log']:
    value = data.get('log') if isinstance(data, dict) else None
    if isinstance(value, list):
        print('array')
        sys.exit(0)
    print('null')
    sys.exit(0)
if args[:1] == ['-e'] and args[1:] == ['@.log[*]']:
    value = data.get('log') if isinstance(data, dict) else None
    if not isinstance(value, list):
        sys.exit(2)
    for item in value:
        print(json.dumps(item, ensure_ascii=False, separators=(',', ':')))
    sys.exit(0 if value else 1)
sys.exit(2)
`);

	writeExecutable(path.join(bin, 'ucode'), `#!/usr/bin/env python3
import json, os, subprocess, sys
args = sys.argv[1:]
if len(args) > 1 and args[0] == '-S' and args[1] == '-e':
    # Scope stub: authorize the production poll path as a 24.10 legacy file
    # source. All source reading below still uses the pinned native worker.
    request = json.loads(sys.stdin.read() or '{}')
    st = os.stat(os.environ['FWLIVE_TEST_LOG_FILE'])
    source = {
        'kind': 'file', 'path': os.environ['FWLIVE_TEST_LOG_FILE'],
        'dev': {'major': os.major(st.st_dev), 'minor': os.minor(st.st_dev)},
        'inode': st.st_ino
    }
    print(json.dumps({'addresses': request.get('addresses', []), 'source': source},
                     separators=(',', ':')))
    sys.exit(3)
if len(args) >= 5 and args[0] == '-S' and args[1].endswith('/fwlive-poll-legacy.uc'):
    # Scope stub: replace only the OpenWrt source resolver/supervisor call.
    # Preserve the real file child and its bounded read/descriptor checks.
    stat = os.stat(os.environ['FWLIVE_TEST_LOG_FILE'])
    argv = [os.environ['FWLIVE_NATIVE_UCODE'], '-L', os.environ['FWLIVE_UCI_LIB'],
            '-L', os.environ['FWLIVE_UCODE_LIB'], '-S', os.environ['FWLIVE_NATIVE_WORKER'],
            args[-1], str(os.major(stat.st_dev)), str(os.minor(stat.st_dev)), str(stat.st_ino)]
    result = subprocess.run(argv, env=os.environ.copy())
    sys.exit(result.returncode)
print('unexpected host ucode call: ' + repr(args), file=sys.stderr)
sys.exit(2)
`);

	const env = {
		...process.env,
		PATH: [bin, path.dirname(JSHN_BIN), '/usr/bin', '/bin'].join(path.delimiter),
		FWLIVE_JSHN_SH: JSHN_SH,
		FWLIVE_NATIVE_UCODE: UCODE,
		FWLIVE_NATIVE_WORKER: path.join(FEED, 'legacy/fwlive-log-file.uc'),
		FWLIVE_UCODE_LIB: UCODE_LIB,
		FWLIVE_UCI_LIB: uciLib,
		FWLIVE_ADAPTIVE: '0',
		FWLIVE_ADAPTIVE_STATE_FILE: path.join(work, 'adaptive-state'),
		FWLIVE_ADAPTIVE_OFF_FILE: path.join(work, 'adaptive-off'),
		TZ: 'UTC'
	};

	return { plugin, env };
}

function rpcPoll(fixture, logFile, lines) {
	const input = JSON.stringify({
		ubus_rpc_session: '0123456789abcdef0123456789abcdef',
		addresses: [String(lines)]
	});
	const stdout = child.execFileSync('busybox', ['sh', fixture.plugin, 'call', 'poll'], {
		encoding: 'utf8', input, env: { ...fixture.env, FWLIVE_TEST_LOG_FILE: logFile }
	});
	return JSON.parse(stdout);
}

function applyReply(view, reply) {
	view.applyPollReply({ rtt: 20, reply }, {
		resumeMerge: false,
		pausedAtStart: false,
		fetchLines: 2000,
		beforeLength: view.entries.length
	});
}

function runSequence(dropSnapshotOnShrink) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-native-rpc-view-'));
	try {
		const fixture = makeFixture(work);
		const file = path.join(work, 'system.log');
		const initialLines = Array.from({ length: 30 }, (_, i) =>
			syslogEvent(i, `198.51.100.${i + 1}`)).join('');
		fs.writeFileSync(file, initialLines);
		const view = createFwliveView().view;
		view.rowLimit = 25;
		view.onClearEntriesClick();

		const first = rpcPoll(fixture, file, 25);
		const initialSize = String(Buffer.byteLength(initialLines));
		assert.equal(first.error, undefined);
		assert.equal(first.file_snapshot.size, initialSize);
		assert.equal(first.log.length, 25);
		const firstOffset = Buffer.byteLength(initialLines.split('\n').slice(0, 5).join('\n') + '\n');
		assert.equal(first.log[0].id, `file:${first.file_snapshot.id}:${firstOffset}`);
		applyReply(view, first);
		assert.equal(view.entries.length, 25);
		const retainedKeys = view.entries.map(row => row._clearKey);

		/* Wider intact lookback must keep all buffered rows eligible at cap. */
		const wider = rpcPoll(fixture, file, 35);
		assert.deepEqual(wider.file_snapshot, first.file_snapshot);
		assert.equal(wider.log.length, 30);
		applyReply(view, wider);
		assert.deepEqual(view.entries.map(row => row._clearKey), retainedKeys);

		/* A real empty reply carries the observed zero-size snapshot. */
		fs.writeFileSync(file, '');
		const emptied = rpcPoll(fixture, file, 35);
		assert.deepEqual(emptied.log, []);
		assert.deepEqual(emptied.file_snapshot, { id: first.file_snapshot.id, size: '0' });
		if (dropSnapshotOnShrink) delete emptied.file_snapshot;
		applyReply(view, emptied);
		assert.equal(view.entries.length, 25, 'empty configured-file sample keeps buffered rows');

		/* Regrow beyond the old size. Only the genuine firewall record is in
		 * the view payload; ordinary filler makes its native byte offset zero
		 * older than the prior high-water mark. */
		const newEvent = 'Sat Dec  5 10:10:00 2026 kern.info kernel: DROP IN=wan SRC=203.0.113.200 DST=192.0.2.2 PROTO=TCP DPT=443\n';
		const regrownContents = newEvent + Array.from({ length: 500 }, (_, i) =>
			`ordinary non-firewall filler ${i}\n`).join('');
		assert.ok(Buffer.byteLength(regrownContents) > Number(initialSize));
		fs.writeFileSync(file, regrownContents);
		const regrown = rpcPoll(fixture, file, 2000);
		assert.ok(Number(regrown.file_snapshot.size) > Number(initialSize));
		assert.equal(regrown.log.length, 1, 'shipped filter retains only the new firewall event');
		assert.equal(regrown.file_snapshot.id, first.file_snapshot.id);
		assert.equal(regrown.log[0].id, `file:${first.file_snapshot.id}:0`);
		applyReply(view, regrown);
		assert.equal(view.entries.length, 25, 'regrowth must respect the view cap');
		return view.entries.some(row => row.id === 'log:' + regrown.log[0].id);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

assert.equal(runSequence(false), true, 'observed shrink lets the new low-offset event survive at a full view cap');
assert.equal(runSequence(true), false, 'without the shrink snapshot the same event is lost at a full view cap');

console.log('native worker -> shipped rpcd reply/filter -> LuCI view integration passed; missing-snapshot control failed as expected');
