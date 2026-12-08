#!/usr/bin/env python3
"""Host tests for the legacy file adapter using pinned ucode and a mock UCI module.

Set FWLIVE_UCODE and FWLIVE_UCODE_LIB to a 24.10-compatible host build. The
mock supplies only the configured source; production always imports real UCI.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
ADAPTER = ROOT / 'openwrt-feed/luci-app-fwlive/legacy/fwlive-log-file.uc'
UCODE = os.environ.get('FWLIVE_UCODE', 'ucode')
UCODE_LIB = os.environ.get('FWLIVE_UCODE_LIB')


def ident(path):
    st = os.stat(path)
    return [str(os.major(st.st_dev)), str(os.minor(st.st_dev)), str(st.st_ino)]


def main():
    with tempfile.TemporaryDirectory(prefix='fwlive-file-test-') as tmp:
        d = Path(tmp)
        (d / 'uci.uc').write_text("""function cursor() { return { get: function() { return getenv('FWLIVE_TEST_LOG_FILE'); } }; }
export { cursor };
""")
        log = d / 'system.log'
        env = dict(os.environ, FWLIVE_TEST_LOG_FILE=str(log), TZ='UTC')
        # Keep the fixture UCI module ahead of host libraries: a host build
        # may also provide a real uci module, while fs still comes from it.
        base = [UCODE, '-L', str(d)]
        if UCODE_LIB:
            base += ['-L', UCODE_LIB]
        base += ['-S', str(ADAPTER)]

        def run(args, success=True, timeout=3, status=0):
            p = subprocess.run(base + args, env=env, capture_output=True, timeout=timeout)
            if success:
                assert p.returncode == status, (p.returncode, p.stderr)
                return json.loads(p.stdout)
            assert p.returncode != 0 and not p.stdout, (p.returncode, p.stdout, p.stderr)

        entry = 'Sat Dec  5 10:00:00 2026 kern.info kernel: DROP IN=wan SRC=1\n'
        log.write_text(entry + entry + 'partial')
        signature = ident(log)
        initial = run(['2000'] + signature)
        assert initial['file_snapshot'] == {
            'id': ':'.join(signature), 'size': str(log.stat().st_size),
        }
        first = initial['log']
        assert len(first) == 2 and first[0]['id'] != first[1]['id']
        assert first[0]['msg'] == 'DROP IN=wan SRC=1'
        assert first[0]['time'] == 1796464800000 and first[0]['priority'] == 6
        assert first[0]['source'] == 0
        log.write_text('Sat Dec  5 10:00:00 2026 kern.warn kernel: DROP IN=wan SRC=1\n')
        assert run(['10'] + ident(log))['log'][0]['priority'] == 4
        log.write_text('Sat Dec  5 10:00:00 2026 [1796464800.123] kern.info kernel: DROP IN=wan\n')
        assert run(['10'] + ident(log))['log'][0]['time'] == 1796464800123
        log.write_text(entry + entry + 'partial')
        signature = ident(log)
        first = run(['2000'] + signature)['log']
        assert list(first[0]) == ['id', 'time', 'priority', 'source', 'msg']
        assert run(['1'] + signature)['log'] == first[-1:]
        with log.open('a') as f:
            f.write('\n' + entry)
        appended = run(['2000'] + signature)['log']
        assert appended[:2] == first and len(appended) == 4
        log.rename(d / 'system.log.old')
        log.write_text(entry)
        run(['10'] + signature, False)
        rotated = run(['10'] + ident(log))['log']
        assert rotated[0]['id'] != first[0]['id']
        log.write_text('')
        empty = run(['10'] + ident(log))
        assert empty['log'] == []
        assert empty['file_snapshot'] == {'id': ':'.join(ident(log)), 'size': '0'}
        log.write_bytes(b'good before\nbad\xffbytes\ngood after\n')
        assert [row['msg'] for row in run(['10'] + ident(log))['log']] == ['good before', 'good after']
        log.write_bytes(
            b'good before\nembedded\x00zero\n'
            b'Sat Dec  5 10:00:00 2026 daemon.info service started\x00incomplete\n'
            b'good after\n'
        )
        assert [row['msg'] for row in run(['10'] + ident(log))['log']] == ['good before', 'good after']
        log.write_text('valid UTF-8: café ☀\n')
        assert run(['10'] + ident(log))['log'][0]['msg'] == 'valid UTF-8: café ☀'
        log.write_text('x' * 524288 + '\n' + entry)
        bounded = run(['10'] + ident(log), status=3)['log']
        assert len(bounded) == 1 and bounded[0]['msg'] == 'DROP IN=wan SRC=1'

        long_entry = entry.rstrip('\n') + ' PAD=' + 'x' * 700 + '\n'
        log.write_text(long_entry * 2500)
        signature = ident(log)
        byte_limited = run(['2000'] + signature, status=3)['log']
        assert 50 < len(byte_limited) < 2000
        assert run(['50'] + signature)['log'] == byte_limited[-50:]
        # Do not allocate one object per newline in an attacker-controlled
        # suffix; only the requested last records are materialized.
        log.write_bytes(b'\n' * 524288)
        assert len(run(['2000'] + ident(log))['log']) == 2000
        if UCODE_LIB:
            # Interpose only the host test's fs module to append or truncate
            # immediately after the descriptor stat has captured its size.
            # The real open/stat implementations still operate on the file.
            (d / 'adapter.uc').write_text(ADAPTER.read_text().replace("from 'fs';", "from 'fs_override';", 1))
            (d / 'fs_override.uc').write_text("""
import { open as actual_open, stat as actual_stat } from 'fs';
let changed = false;
function stat(path) {
    let value = actual_stat(path);
    if (!changed && substr(path, 0, 14) == '/proc/self/fd/') {
        changed = true;
        let file = actual_open(getenv('FWLIVE_TEST_LOG_FILE'), getenv('FWLIVE_TEST_MUTATE') == 'grow' ? 'a' : 'w');
        if (getenv('FWLIVE_TEST_MUTATE') == 'grow') file.write('new record\\n');
        file.close();
    }
    return value;
}
function open(path, mode) { return actual_open(path, mode); }
export { open, stat };
""")
            original_script = base[-1]
            base[-1] = str(d / 'adapter.uc')
            log.write_text(entry)
            signature = ident(log)
            env['FWLIVE_TEST_MUTATE'] = 'grow'
            snapshot = run(['10'] + signature)['log']
            assert len(snapshot) == 1 and snapshot[0]['msg'] == 'DROP IN=wan SRC=1'
            log.write_text(entry)
            env['FWLIVE_TEST_MUTATE'] = 'shrink'
            run(['10'] + ident(log), False)
            del env['FWLIVE_TEST_MUTATE']
            base[-1] = original_script
        run(['0'] + ident(log), False)
        run(['2001'] + ident(log), False)
        run(['10', 'garbage', '0', '1'], False)
        log.unlink()
        run(['10'] + signature, False)
        os.mkfifo(log)
        start = time.monotonic()
        run(['10'] + ident(log), False)
        assert time.monotonic() - start < 1, 'FIFO type check blocked'
        # The integration supervisor must pass a fixed argv and a deadline;
        # pinned ucode kills and reaps its single child on expiry.
        start = time.monotonic()
        supervised = subprocess.run(
            [UCODE, '-S', '-e', 'printf("%d\\n", system(["/bin/sleep", "2"], 100));'],
            env=env, capture_output=True, timeout=3, check=True,
        )
        assert supervised.stdout.strip() == b'-9'
        assert time.monotonic() - start < 1, 'ucode supervisor deadline failed'
        print('legacy log file: native ucode bounded read, IDs, rotation, FIFO and supervisor OK')


if __name__ == '__main__':
    main()
