#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Host-only checks for the disposable fixed-command guard."""
import os
import signal
from pathlib import Path
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent


def main():
    with tempfile.TemporaryDirectory(prefix='fwlive-owner-guard-') as tmp:
        binary = str(Path(tmp) / 'guard')
        subprocess.run(['cc', '-std=c11', '-DCOMPANION="/usr/libexec/fwlive-poll/fwlive.sh"', '-O2', '-Wall', '-Wextra', '-Werror',
                        os.environ.get('FWLIVE_GUARD_TEST_SOURCE', str(HERE / 'guard.c')), '-o', binary], check=True)
        owner = str(os.getpid())

        def run(*args, fds=()):
            return subprocess.run([binary, *args], pass_fds=fds, capture_output=True, timeout=3)

        for args in [(), ('list',), ('call', 'poll'), ('list', 'extra'),
                     ('source', owner, '0'), ('source', owner, '2001'),
                     ('source', owner, '1x'), ('collector', owner, '-1'),
                     ('source', '1', '50'), ('source', 'not-a-pid', '50'),
                     ('publish', owner, '0'), ('publish', owner, '999999999999999999'),
                     ('unexpected', owner, '50')]:
            p = run(*args)
            assert p.returncode == 125 and not p.stdout, (args, p.returncode, p.stderr)
        read_fd, write_fd = os.pipe()
        try:
            p = run('publish', owner, str(read_fd), fds=(read_fd,))
            assert p.returncode == 125 and not p.stdout
        finally:
            os.close(read_fd)
            os.close(write_fd)
        with tempfile.TemporaryFile() as file:
            data = b'fixed spool bytes\x00with newline\n'
            file.write(data)
            file.flush()
            p = run('publish', owner, str(file.fileno()), fds=(file.fileno(),))
            assert p.returncode == 0 and p.stdout == data, (p.returncode, p.stdout, p.stderr)
        print('PASS host guard rejects invalid modes, parents, inputs and non-file descriptors; fixed publish preserves bytes')
        # Keep the consumer open but do not drain it. The direct BusyBox
        # publisher blocks on output until its owning actor exits.
        read_fd, write_fd = os.pipe()
        actor_code = r"""
import os, subprocess, sys, tempfile, time
binary, out = sys.argv[1], int(sys.argv[2])
f = tempfile.TemporaryFile()
f.write(b'x' * (1024 * 1024)); f.flush()
p = subprocess.Popen([binary, 'publish', str(os.getpid()), str(f.fileno())],
                     stdout=out, stderr=subprocess.DEVNULL, pass_fds=(f.fileno(),))
for _ in range(200):
    try:
        if os.path.basename(os.readlink('/proc/%d/exe' % p.pid)) == 'busybox':
            start = open('/proc/%d/stat' % p.pid).read().rsplit(')', 1)[1].split()[19]
            print(p.pid, start, flush=True)
            sys.exit(0)
    except FileNotFoundError:
        break
    time.sleep(.005)
p.kill(); p.wait(); sys.exit(1)
"""
        child_pid = None
        pidfd = None
        completed = False
        try:
            actor = subprocess.run(['python3', '-c', actor_code, binary, str(write_fd)],
                                   pass_fds=(write_fd,), capture_output=True, timeout=5, check=True)
            pid_text, start = actor.stdout.decode().split()
            child_pid = int(pid_text)
            try:
                pidfd = os.pidfd_open(child_pid)
            except ProcessLookupError:
                pass
            os.close(write_fd)
            write_fd = -1
            for _ in range(200):
                try:
                    stat = Path(f'/proc/{child_pid}/stat').read_text()
                except FileNotFoundError:
                    break
                if stat.rsplit(')', 1)[1].split()[0] == 'Z':
                    break
                time.sleep(.005)
            else:
                raise AssertionError('publisher survived owner exit')
            completed = True
        finally:
            if not completed and pidfd is not None:
                try:
                    stat = Path(f'/proc/{child_pid}/stat').read_text()
                    if stat.rsplit(')', 1)[1].split()[19] == start:
                        signal.pidfd_send_signal(pidfd, signal.SIGKILL)
                except (FileNotFoundError, ProcessLookupError):
                    pass
            if pidfd is not None:
                os.close(pidfd)
            os.close(read_fd)
            if write_fd >= 0:
                os.close(write_fd)
        print('PASS host direct publisher exits after owner loss with a blocked consumer')


if __name__ == '__main__':
    main()
