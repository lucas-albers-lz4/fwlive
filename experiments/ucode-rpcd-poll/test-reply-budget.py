#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise the lab collector with inert direct child processes."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time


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

    print('PASS reply bytes, source status, producer reaping and blocked-output deadline')


if __name__ == '__main__':
    main()
