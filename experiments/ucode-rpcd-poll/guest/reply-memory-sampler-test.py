#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Host-only procfs observer tests with scripted scans and owned inert children."""
import os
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

# Run the real sampler for two deterministic scans. proc/ supplies the
# enumeration identities. After a status lookup, 0/ or 1/ supplies that
# process's status, rechecked stat and PID directory for the current scan.
# Keep all redirection in this test binary, outside the guest sampler.
FIXTURE = r'''
#define _POSIX_C_SOURCE 200809L
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
static unsigned scan, checked[64];
static FILE *fixture_open(const char *path, const char *mode)
{
    if (!strcmp(path, "/proc/meminfo")) return fopen(path + 1, mode);
    unsigned pid;
    char field[16], file[64];
    if (sscanf(path, "/proc/%u/%15s", &pid, field) != 2 || pid >= 64) abort();
    if (!strcmp(field, "status")) checked[pid] = scan + 1;
    if (checked[pid] != scan + 1) return fopen(path + 1, mode);
    snprintf(file, sizeof(file), "%u/%u/%s", scan, pid, field);
    return fopen(file, mode);
}
static int fixture_stat(const char *path, struct stat *info)
{
    unsigned pid;
    char file[64];
    if (sscanf(path, "/proc/%u", &pid) != 1) abort();
    snprintf(file, sizeof(file), "%u/%u", scan, pid);
    return stat(file, info);
}
static int advance(const struct timespec *, struct timespec *);
#define opendir(path) opendir((path) + 1)
#define fopen fixture_open
#define stat(path, info) fixture_stat(path, info)
#define nanosleep advance
#include "reply-memory-sampler.c"
static int advance(const struct timespec *delay, struct timespec *remaining)
{
    (void)delay;
    (void)remaining;
    if (++scan == 2) stopping = 1;
    return 0;
}
'''


def scripted_scans(tmp, cc):
    binary = Path(tmp) / 'scripted'
    subprocess.run([*cc, '-I', str(HERE), '-x', 'c', '-', '-o', str(binary)],
                   input=FIXTURE, text=True, check=True)
    # rpcd, logd, two direct children and one helper.
    parents = {10: 1, 20: 1, 30: 10, 31: 10, 40: 30}

    def identity(pid, state='S', start=123, parent=None):
        ppid = parents[pid] if parent is None else parent
        return f'{pid} (test) {state} {ppid} ' + '0 ' * 17 + f'{start} 0\n'

    def run(first, second, *, fatal=False):
        with tempfile.TemporaryDirectory(dir=tmp) as work:
            root = Path(work)
            for pid in parents:
                d = root / 'proc' / str(pid)
                d.mkdir(parents=True)
                (d / 'stat').write_text(identity(pid))
            (root / 'proc/meminfo').write_text('Shmem: 1 kB\n')
            for index, changes in enumerate((first, second)):
                for pid in parents:
                    event = changes.get(pid, 'ok')
                    if event == 'gone':
                        continue
                    d = root / str(index) / str(pid)
                    d.mkdir(parents=True)
                    if event != 'missing-stat':
                        stat = {
                            'bad-stat': 'malformed\n',
                            'reused': identity(pid, start=124),
                            'reparented': identity(pid, parent=1),
                            'wrong-zombie': identity(pid, 'Z', start=124),
                        }.get(event, identity(pid, 'Z' if event.endswith('zombie') else 'S'))
                        (d / 'stat').write_text(stat)
                    # A rejected process must not inflate the peak, even when
                    # all memory fields were read before identity validation.
                    status = d / 'status'
                    if event == 'error-zombie':
                        status.mkdir()  # EISDIR on a Linux read
                    elif event in ('incomplete', 'incomplete-zombie'):
                        status.write_text('VmRSS: 1000 kB\n')
                    elif event != 'missing-status':
                        rss = 10 if event == 'ok' else 1000
                        status.write_text(f'VmRSS: {rss} kB\nRssAnon: 5 kB\nVmHWM: {rss} kB\n')
            proc = subprocess.run([str(binary), '10', '20'], cwd=work, timeout=5,
                                  capture_output=True, text=True)
            assert proc.returncode == int(fatal), (proc, first, second)
            ready, result = proc.stdout.splitlines()
            assert ready == 'READY' and result.startswith('RESULT ')
            assert result.endswith(f' sample_failed={int(fatal)}')
            data = {k: int(v) for k, v in (item.split('=') for item in result.split()[1:])}
            assert data['samples'] == (1 if fatal else 2) and data['peak_rss_kb'] <= 50, data
            assert data['initial_partial'] == bool(first), data
            assert data['partial_samples'] == data['exit_only_samples'] + data['unexplained_samples'], data
            return data

    def counts(data):
        return tuple(data[name] for name in ('partial_samples', 'exit_only_samples',
                                              'unexplained_samples', 'direct_exit_samples',
                                              'helper_exit_samples'))

    # Multiple exits in one role count once. A mixed scan stays unexplained.
    both = {30: 'gone', 31: 'zombie', 40: 'incomplete-zombie'}
    data = run(both, {30: 'gone', 40: 'incomplete'})
    assert counts(data) == (2, 1, 1, 2, 1), data
    assert data['initial_workers'] == 0 and data['max_workers'] == 1, data
    assert data['initial_rss_kb'] == 20 and data['peak_rss_kb'] == 30, data
    assert counts(run({}, {40: 'gone'})) == (1, 1, 0, 0, 1)
    for event in ('missing-status', 'incomplete', 'error-zombie', 'missing-stat',
                  'bad-stat', 'reused', 'reparented', 'wrong-zombie'):
        assert counts(run({}, {30: event})) == (1, 0, 1, 0, 0), event
    for pid in (10, 20):
        for event in ('gone', 'zombie', 'reused', 'missing-status'):
            assert counts(run({}, {pid: event}, fatal=True)) == (0, 0, 0, 0, 0)
    print('PASS per-scan exit attribution, mixed and unexplained failures, fatal daemon loss')


def test_gate(binary, directory):
    gate = directory / 'go'
    command = [binary, '--wait-gate', gate]
    for token, expected in [(b'G', 0), (b'X', 1)]:
        markers = [directory / f'ready.{lane}' for lane in (1, 2)]
        clients = [subprocess.Popen([*command, marker]) for marker in markers]
        try:
            deadline = time.monotonic() + 2
            while not all(marker.exists() for marker in markers):
                assert time.monotonic() < deadline and all(p.poll() is None for p in clients)
                time.sleep(.001)
            assert all(p.poll() is None for p in clients)
            assert gate.is_fifo()
            fd = os.open(gate, os.O_RDWR | os.O_NONBLOCK)
            try:
                assert os.write(fd, token * 2) == 2
            finally:
                os.close(fd)
            assert [p.wait(timeout=4) for p in clients] == [expected, expected]
        finally:
            for p in clients:
                if p.poll() is None:
                    p.kill()
                p.wait()
        # Reused readiness flags must fail closed.
        assert subprocess.run([*command, markers[0]], timeout=1).returncode == 1
        for marker in markers:
            marker.unlink()
        gate.unlink()
    gate.touch()
    assert subprocess.run([*command, directory / 'invalid'], timeout=1).returncode == 1
    gate.unlink()
    assert subprocess.run([*command, directory / 'timeout'], timeout=8).returncode == 1
    assert (directory / 'timeout').exists()


def test_mixed_cleanup(binary, directory):
    # Exercise the driver traps and gate with real FIFO waiters and a private
    # lock. Skip guest service setup, HTTP and the procfs measurement itself.
    driver = (HERE / 'reply-memory.sh').read_text()
    peers = (HERE / 'mixed-peers.sh').read_text().replace('/etc/config/firewall', '"$work/firewall"')

    def section(start, end):
        pos = driver.index(start)
        return driver[pos:driver.index(end, pos)]

    script = 'set -eu\n' + peers + section('absent() {', 'for path in')
    script += section('drain_clients() {', 'password=$(cat')
    script += section('run_lane() {', 'measure() {') + r'''
work=$1
sampler=$2
fault=$3
mode=mixed
mixed_work=$work
peer=$work
: >"$work/firewall"
: >"$peer/silent"
: >"$work/fetched"
peer_marker=1
clients=''
lanes=2
system_changed=0 rpcd_changed=0 owns_adaptive=0
adaptive_state=$work/state adaptive_off=$work/off
target='' before='' before_signatures=''
signatures() { :; }
sha256sum() { if [ "$fault" = restore ]; then echo changed; fi; }
ubus() { :; }
stop_sampler() { :; }
fetch() { echo poll >>"$work/fetched"; }
ticks() { awk '{printf "%.0f", $1 * 100}' /proc/uptime; }
ucode() { sleep 0.01; }
mixed_rules_waiting() { :; }
mixed_resolver_waiting() { :; }
mixed_peers_active() {
	: >"$work/peers-ready"
	if [ "$fault" != helper ]; then kill -TERM "$$"; fi
}
flock() {
	if [ "$1" = -u ]; then
		[ "$fault" != unlock ] || return 1
		# Only the parent knows the PID of the release helper.
		if [ "$fault" = helper ] && [ -z "$rules_release" ]; then
			: >"$work/helper-failed"
			return 1
		fi
		: >"$work/unlocked"
	fi
	command flock "$@"
}
'''
    # In the helper case both polls start. Enter cleanup after the batch
    # and require the delayed unlock failure to suppress restoration too.
    script += section('for lane in $(seq "$lanes"); do', 'elapsed=$((') + 'exit 1\n'
    for fault in ('cancel', 'unlock', 'restore', 'helper'):
        with tempfile.TemporaryDirectory(dir=directory) as tmp:
            run = subprocess.run(['sh', '-c', script, 'mixed', tmp, binary, fault],
                                 text=True, capture_output=True, timeout=5)
            work = Path(tmp)
            assert run.returncode == 1 and (work / 'peers-ready').exists(), run.stderr
            assert 'Measurement evidence retained' in run.stderr, run.stderr
            assert ('PASS restored rpcd' in run.stdout) == (fault == 'cancel'), (fault, run.stdout)
            assert (work / 'unlocked').exists() == (fault != 'unlock')
            assert not (work / 'silent').exists() and not (work / 'gate').exists()
            assert (work / 'helper-failed').exists() == (fault == 'helper')
            assert (work / 'fetched').read_text() == ('poll\npoll\n' if fault == 'helper' else '')
    print('PASS mixed cancellation keeps both polls idle and distinguishes unlock and helper failures')


def main():
    with tempfile.TemporaryDirectory(prefix='fwlive-rss-test-') as tmp:
        cc = ['cc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror']
        scripted_scans(tmp, cc)
        binary = str(Path(tmp) / 'sampler')
        subprocess.run([*cc, str(HERE / 'reply-memory-sampler.c'), '-o', binary], check=True)
        test_mixed_cleanup(binary, Path(tmp))
        test_gate(binary, Path(tmp))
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
            for field in ('exit_only_samples', 'unexplained_samples', 'direct_exit_samples', 'helper_exit_samples'):
                assert data[field] == '0', data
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
