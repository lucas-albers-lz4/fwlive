#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Host-only procfs observer test using owned inert child processes."""
import signal
import subprocess
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ACTOR = r'''
import subprocess, sys
print('START', flush=True)
if sys.stdin.readline().strip() != 'go':
    sys.exit(0)
kids = [subprocess.Popen(['sleep', '30']) for _ in range(2)]
print('CHILDREN', flush=True)
sys.stdin.readline()
for child in kids:
    child.terminate()
for child in kids:
    child.wait()
'''


def main():
    with tempfile.TemporaryDirectory(prefix='fwlive-rss-test-') as tmp:
        binary = str(Path(tmp) / 'sampler')
        subprocess.run(['cc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror',
                        str(HERE / 'reply-memory-sampler.c'), '-o', binary], check=True)
        actor = subprocess.Popen(['python3', '-u', '-c', ACTOR], stdin=subprocess.PIPE,
                                 stdout=subprocess.PIPE, text=True)
        logd = subprocess.Popen(['sleep', '30'])
        sampler = None
        try:
            assert actor.stdout.readline().strip() == 'START'
            sampler = subprocess.Popen([binary, str(actor.pid), str(logd.pid)], stdout=subprocess.PIPE, text=True)
            assert sampler.stdout.readline() == 'READY\n'
            actor.stdin.write('go\n')
            actor.stdin.flush()
            assert actor.stdout.readline().strip() == 'CHILDREN'
            time.sleep(.25)
            sampler.send_signal(signal.SIGTERM)
            output = sampler.communicate(timeout=5)[0].strip()
            assert sampler.returncode == 0 and output.startswith('RESULT '), output
            data = dict(item.split('=', 1) for item in output.split()[1:])
            assert int(data['samples']) > 1 and int(data['worker_samples']) > 0, data
            assert int(data['initial_workers']) == 0 and int(data['max_workers']) == 2, data
            assert int(data['initial_anon_kb']) <= int(data['peak_anon_kb']), data
            assert int(data['initial_rss_kb']) <= int(data['peak_rss_kb']), data
            assert 0 < int(data['overlap_anon_kb']) <= int(data['peak_anon_kb']), data
            assert 0 < int(data['overlap_rss_kb']) <= int(data['peak_rss_kb']), data
            assert int(data['initial_shmem_kb']) <= int(data['peak_shmem_kb']), data
            assert int(data['partial_samples']) == 0 and data['sample_failed'] == '0', data
            actor.stdin.write('stop\n')
            actor.stdin.flush()
            actor.wait(timeout=5)
            print('PASS READY, two direct children, RSS/anon aggregates and clean SIGTERM')
        finally:
            if sampler and sampler.poll() is None:
                sampler.terminate()
                sampler.wait(timeout=5)
            if actor.poll() is None:
                actor.stdin.write('stop\n')
                actor.stdin.flush()
                actor.wait(timeout=5)
            logd.terminate()
            logd.wait(timeout=5)


if __name__ == '__main__':
    main()
