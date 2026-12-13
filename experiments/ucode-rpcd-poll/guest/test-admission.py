#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the installed-owner slot code with local temporary files."""
import fcntl
import json
from pathlib import Path
import select
import shutil
import subprocess
import tempfile


SOURCE = Path(__file__).resolve().with_name('admission.sh')
POLL = r'''
. "$1"
shift
fetch_firewall_logs() {
	printf '%s\n' "$1"
	read -r finish
}
poll_admitted_fetch "$1" 'fixture request'
'''


def lock(file):
    fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)


def unlock(file):
    fcntl.flock(file, fcntl.LOCK_UN)


def check(shell):
    with tempfile.TemporaryDirectory() as directory:
        first = Path(directory) / 'slot-one'
        second = Path(directory) / 'slot-two'
        first.touch()
        second.touch()
        command = [*shell, '-ec', POLL, 'poll-admission-test', str(SOURCE), directory]
        with first.open('rb') as first_fd, second.open('rb') as second_fd:
            lock(first_fd)
            with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as child:
                try:
                    assert select.select([child.stdout], [], [], 3)[0], 'poll did not become ready'
                    assert child.stdout.readline() == 'fixture request\n'
                    try:
                        lock(second_fd)
                    except BlockingIOError:
                        pass
                    else:
                        raise AssertionError('poll did not hold the second slot')
                    full = subprocess.run(command, input='', capture_output=True, text=True, check=True, timeout=3)
                    assert json.loads(full.stdout) == {'log': [], 'error': 'poll_busy'}
                    child.communicate('done\n', timeout=3)
                    assert child.returncode == 0
                finally:
                    if child.poll() is None:
                        child.kill()
            lock(second_fd)
            unlock(second_fd)
            unlock(first_fd)
        first.unlink()
        first.symlink_to(second)
        unavailable = subprocess.run(command, input='', capture_output=True, text=True, check=True, timeout=3)
        assert json.loads(unavailable.stdout) == {'log': [], 'error': 'poll_admission_unavailable'}
    print(f'PASS {" ".join(shell)} poll slot fallback, busy reply, release and unsafe path rejection')


if __name__ == '__main__':
    check(['sh'])
    if shutil.which('busybox'):
        check(['busybox', 'ash'])
