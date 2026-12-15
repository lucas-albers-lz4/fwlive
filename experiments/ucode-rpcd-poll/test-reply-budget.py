#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise the lab collector with inert direct child processes."""

import fcntl
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

LIMIT = 4 * 1024 * 1024
PRODUCER = """
import json
import os
from pathlib import Path
import resource
import signal
import sys
import time

path, size, status, mode = sys.argv[1:]
Path(path).write_text(json.dumps({
    'pid': os.getpid(),
    'file_limit': resource.getrlimit(resource.RLIMIT_FSIZE)[0],
}))
if mode == 'stall':
    time.sleep(10)

signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
remaining = int(size)
try:
    while remaining:
        remaining -= os.write(1, b'x' * min(remaining, 65536))
except OSError:
    if mode != 'ignore-write-error':
        raise

if mode == 'close-and-exit':
    os.close(1)
    time.sleep(0.25)
elif mode == 'close-and-stall':
    os.close(1)
    time.sleep(10)
elif mode == 'signal':
    os.kill(os.getpid(), signal.SIGTERM)
sys.exit(int(status))
"""


def check_packaged_filter(ucode, work):
    runtime = Path(__file__).resolve().parents[2] / 'openwrt-feed/fwlive-poll-runtime/files'
    module = json.dumps(str(runtime / 'reply-budget.uc'))
    driver = f"""
    import {{ captureReply, publishReply }} from {module};
    const source = captureReply(['/bin/busybox', 'cat', shift(ARGV)], 2000, false);
    if (!source)
        exit(2);
    const filtered = captureReply(ARGV, 2000, false, source.file);
    source.file.close();
    if (!filtered || !publishReply(filtered))
        exit(3);
    """
    packet = {'msg': 'fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.1', 'id': 41}
    source = Path(work) / 'logd.json'
    source.write_text(json.dumps({'log': [{'msg': 'dnsmasq: ignored'}, packet]}))
    command = [*ucode, '-S', '-e', driver, '--', str(source)]
    worker = [*ucode, '-S', str(runtime / 'poll-filter-worker.uc'), '50', '1']
    env = dict(os.environ, LC_ALL='C')

    def run(filter_command):
        return subprocess.run([*command, *filter_command], env=env, capture_output=True, timeout=6)

    result = run(worker)
    assert result.returncode == 0, result
    body = json.loads(result.stdout)
    assert body['log'] == [packet] and body['messages_received'] == 2 and 'summary' in body, body

    result = run([sys.executable, '-c',
                  "import sys; assert sys.stdin.read(); print('{'); sys.exit(9)"])
    assert result.returncode == 3 and not result.stdout, result

    source.write_text(json.dumps({'log': [packet, None]}))
    result = run(worker)
    assert result.returncode == 3 and not result.stdout, result
    print('PASS shipped reply capture sends source spool to the filter and discards failed output')


def check_packaged_owner(ucode, work):
    root = Path(__file__).resolve().parents[2]
    runtime = root / 'openwrt-feed/fwlive-poll-runtime/files'
    scratch = Path(work) / 'owner'
    scratch.mkdir(mode=0o700)
    owner_path = scratch / 'poll-owner.uc'
    for path in runtime.glob('*.uc'):
        if path.name != owner_path.name:
            (scratch / path.name).symlink_to(path)
    guard = scratch / 'guard'
    source = (runtime / owner_path.name).read_text()
    guard_path = "'/usr/libexec/fwlive-poll-runtime/guard'"
    assert source.count(guard_path) == 1
    owner_path.write_text(source.replace(guard_path, json.dumps(str(guard))))
    guard.write_text(f"#!{sys.executable}\n" + """
import os
from pathlib import Path
import sys

mode, parent, arg, *rest = sys.argv[1:]
assert int(parent) == os.getppid()
fail = os.environ.get('FWLIVE_TEST_FAIL')
if mode == fail:
    sys.exit(7)
if mode == 'source':
    sys.stdout.buffer.write(Path(os.environ['FWLIVE_TEST_LOG']).read_bytes())
elif mode == 'filter' and fail == 'final_size':
    prefix = '{"log":[{"msg":"'
    suffix = '"}],"messages_received":1}'
    sys.stdout.write(prefix + 'x' * ((4 * 1024 * 1024) - len(prefix) - len(suffix)) + suffix)
elif mode == 'filter':
    import json
    command = json.loads(os.environ['FWLIVE_TEST_FILTER']) + [arg, *rest]
    os.execv(command[0], command)
else:
    assert mode == 'publish'
    os.execv('/bin/busybox', ['busybox', 'cat', '/proc/self/fd/' + arg])
""")
    guard.chmod(0o700)
    log = scratch / 'logd.json'
    log.write_text(json.dumps({'log': [{'msg': 'fw4: DROP IN=wan SRC=192.0.2.1'}, {'msg': 'unrelated'}]}))
    state = scratch / 'state'
    off = scratch / 'off'
    env = dict(os.environ, LC_ALL='C', FWLIVE_ADAPTIVE='1', FWLIVE_ADAPTIVE_STATE_FILE=str(state),
               FWLIVE_ADAPTIVE_LOCK_FILE=str(scratch / 'lock'), FWLIVE_ADAPTIVE_OFF_FILE=str(off),
               FWLIVE_TEST_LOG=str(log),
               FWLIVE_TEST_FILTER=json.dumps([shutil.which(ucode[0]), *ucode[1:], '-S',
                                              str(runtime / 'poll-filter-worker.uc')]))

    def run(lines, fail=''):
        return subprocess.run([*ucode, '-S', str(owner_path), str(lines)],
                              env=dict(env, FWLIVE_TEST_FAIL=fail), capture_output=True, timeout=8)

    result = run(50)
    assert result.returncode == 0, result
    body = json.loads(result.stdout)
    assert body['messages_received'] == 2 and body['effective_limit'] == 50 and body['truncated'] == 0, body
    assert len(body['log']) == 1 and 'summary' in body, body
    assert state.read_bytes().endswith(b'\n')
    assert json.loads(state.read_bytes())['completed_cs'] == 1

    # The stock recorder still publishes on a busy sibling lock.
    state.unlink()
    with (scratch / 'lock').open('a') as locked:
        fcntl.flock(locked, fcntl.LOCK_EX | fcntl.LOCK_NB)
        result = run(50)
        assert result.returncode == 0 and json.loads(result.stdout)['effective_limit'] == 50, result
        assert json.loads(state.read_bytes())['completed_cs'] == 1

    hot = '{"duration_ms":901,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1}\n'
    state.write_text(hot)
    for failure, kind, clipped in [('source', 'log_read_failed', 0), ('filter', 'filter_failed', 1),
                                   ('final_size', 'filter_failed', 1)]:
        result = run(2000, failure)
        assert result.returncode == 0, result
        assert json.loads(result.stdout) == {
            'log': [], 'error': kind, 'adaptive': 1, 'messages_received': 0, 'truncated': clipped,
            'shed': {'level': 'hot', 'limit': 250},
        }, result.stdout
        assert state.read_text() == hot
    result = run(2000, 'publish')
    assert result.returncode == 1 and not result.stdout and state.read_text() == hot, result

    off.touch()
    result = run(500)
    assert result.returncode == 0, result
    body = json.loads(result.stdout)
    assert body['adaptive'] == 0 and body['messages_received'] == 2 and len(body['log']) == 1, body
    assert 'summary' not in body and 'effective_limit' not in body and state.read_text() == hot, body
    print('PASS packaged owner assembles complete replies and preserves state on read, filter and publish failure')


def main():
    ucode = sys.argv[1:] or ['ucode']
    module = json.dumps(str(Path(__file__).with_name('reply-budget.uc').resolve()))
    driver = f"""
    import {{ captureReply, publishReply }} from {module};
    const deadline = int(shift(ARGV));
    const legacy = shift(ARGV) == 'legacy';
    const reply = captureReply(ARGV, deadline, legacy);
    if (!reply || !publishReply(reply))
        exit(1);
    exit(reply.status);
    """

    with tempfile.TemporaryDirectory(prefix='fwlive-reply-budget-') as work:
        state = Path(work) / 'producer.json'

        def run(size, status=0, mode='write', legacy=False, deadline=2000, block_output=False):
            state.unlink(missing_ok=True)
            start = time.monotonic()
            command = [
                *ucode, '-S', '-e', driver, '--', str(deadline),
                'legacy' if legacy else 'logd',
                sys.executable, '-c', PRODUCER, str(state), str(size), str(status), mode,
            ]
            with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
                try:
                    if block_output:
                        process.wait(timeout=5)
                    body, errors = process.communicate(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.communicate()
                    raise
            elapsed = time.monotonic() - start
            assert state.is_file(), (process.returncode, errors.decode(errors='replace'))
            producer = json.loads(state.read_text())
            assert producer['file_limit'] == LIMIT + 512, producer
            assert not Path(f"/proc/{producer['pid']}").exists(), 'producer still live'
            return process.returncode, body, elapsed

        for size in (0, 73, LIMIT):
            code, body, _ = run(size)
            assert code == 0 and body == b'x' * size
        for size in (LIMIT + 1, LIMIT + 65536):
            code, body, _ = run(size, mode='ignore-write-error')
            assert code == 1 and not body, 'oversized sample escaped'
        code, body, _ = run(73, 3, legacy=True)
        assert code == 3 and body == b'x' * 73
        for status in (3, 7):
            code, body, _ = run(73, status)
            assert code == 1 and not body, 'producer error escaped'
        code, body, _ = run(73, 7, legacy=True)
        assert code == 1 and not body
        code, body, _ = run(73, mode='signal')
        assert code == 1 and not body, 'signaled producer escaped'

        code, body, elapsed = run(73, mode='close-and-exit')
        assert code == 0 and body == b'x' * 73 and elapsed >= 0.2
        for mode in ('stall', 'close-and-stall'):
            code, body, elapsed = run(73, mode=mode, deadline=800)
            assert code == 1 and not body and elapsed < 4, (mode, elapsed)

        code, body, elapsed = run(LIMIT, block_output=True)
        assert code == 1 and 0 < len(body) < LIMIT and elapsed < 4, elapsed
        check_packaged_filter(ucode, work)
        check_packaged_owner(ucode, work)

    print('PASS reply bytes, source status, producer reaping and blocked-output deadline')


if __name__ == '__main__':
    main()
