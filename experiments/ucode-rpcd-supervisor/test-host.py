#!/usr/bin/env python3
"""Isolated host process tests; uses only processes created by this test."""
import os
import fcntl
import pathlib
import signal
import subprocess
import tempfile
import time

SOURCE = pathlib.Path(__file__).with_name('nft-supervisor.c')
FAKE = r'''
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char **argv) {
 if (argc != 3 || strcmp(argv[1], "list") || strcmp(argv[2], "ruleset")) return 3;
 const char *mode = getenv("TEST_MODE");
 if (!strcmp(mode,"ok")) { puts("fixed output"); return 0; }
 if (!strcmp(mode,"bad")) return 7;
 if (!strcmp(mode,"large") || !strcmp(mode,"publish")) {
  int limit = !strcmp(mode,"large") ? 4300000 : 200000;
  for (int i=0;i<limit;i++) putchar('x'); return 0;
 }
 if (!strcmp(mode,"early-eof")) { close(1); sleep(20); return 0; }
 pid_t p=fork(); if (p<0) return 8;
 if (!p) { sleep(20); return 0; }
 const char *pidfile=getenv("TEST_PIDFILE");
 char *tmp=malloc(strlen(pidfile)+5); if (!tmp) return 9;
 sprintf(tmp,"%s.tmp",pidfile);
 FILE *f=fopen(tmp,"w"); if (!f) return 9;
 if (fprintf(f,"%ld %ld\n",(long)getpid(),(long)p)<0 || fclose(f)) return 9;
 if (rename(tmp,pidfile)) return 9;
 free(tmp);
 sleep(20); return 0;
}
'''

def alive(pid):
    try:
        fields = pathlib.Path(f'/proc/{pid}/stat').read_text().split()
        return fields[2] != 'Z'
    except (FileNotFoundError, ProcessLookupError):
        return False

def wait_for(test, description, timeout=4):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if test():
            return
        time.sleep(.02)
    raise AssertionError(description)

with tempfile.TemporaryDirectory(prefix='fwlive-nft-supervisor-') as tmp:
    tmp = pathlib.Path(tmp)
    fake, binary, pidfile = tmp / 'nft-fixture', tmp / 'supervisor', tmp / 'pids'
    (tmp / 'fake.c').write_text(FAKE)
    subprocess.run(['cc', '-O2', str(tmp / 'fake.c'), '-o', str(fake)], check=True)
    subprocess.run(['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
                    f'-DNFT_PATH="{fake}"', '-DDEADLINE_MS=700', str(SOURCE), '-o', str(binary)], check=True)
    slow_binary = tmp / 'supervisor-long'
    subprocess.run(['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
                    f'-DNFT_PATH="{fake}"', '-DDEADLINE_MS=10000', str(SOURCE), '-o', str(slow_binary)], check=True)
    env = dict(os.environ, TEST_PIDFILE=str(pidfile))
    for mode, expected in [('ok', 0), ('bad', 1), ('large', 1)]:
        result = subprocess.run([str(binary)], env=dict(env, TEST_MODE=mode), capture_output=True, timeout=4)
        assert result.returncode == expected, (mode, result.returncode)
        assert result.stdout == (b'fixed output\n' if mode == 'ok' else b'')
    reader, writer = os.pipe()
    try:
        initial_flags = fcntl.fcntl(writer, fcntl.F_GETFL)
        proc = subprocess.Popen([str(binary)], env=dict(env, TEST_MODE='publish'), stdout=writer)
        start = time.monotonic()
        assert proc.wait(timeout=4) == 1
        assert time.monotonic() - start < 3, 'stalled output exceeded deadline'
        assert fcntl.fcntl(writer, fcntl.F_GETFL) == initial_flags, 'stdout flags changed'
    finally:
        os.close(reader)
        os.close(writer)
    result = subprocess.run([str(binary)], env=dict(env, TEST_MODE='early-eof'), capture_output=True, timeout=4)
    assert result.returncode == 1
    print('PASS stalled output and early EOF honor deadline')
    for mode in ['timeout', 'owner-death']:
        pidfile.unlink(missing_ok=True)
        selected = slow_binary if mode == 'owner-death' else binary
        proc = subprocess.Popen([str(selected)], env=dict(env, TEST_MODE=mode), stdout=subprocess.DEVNULL)
        wait_for(pidfile.exists, 'fixture process IDs not written')
        leader, child = map(int, pidfile.read_text().split())
        if mode == 'owner-death':
            killed_at = time.monotonic()
            os.kill(proc.pid, signal.SIGKILL)
        proc.wait(timeout=4)
        wait_for(
            lambda leader=leader, child=child: not alive(leader) and not alive(child),
            f'{mode}: descendants survived',
            timeout=3 if mode == 'owner-death' else 4,
        )
        if mode == 'owner-death':
            assert time.monotonic() - killed_at < 3, 'owner death cleanup exceeded three seconds'
        if mode == 'timeout':
            assert proc.returncode == 1
        print(f'PASS {mode}: direct worker and descendant stopped')
    print('PASS fixed argv, output cap, success, failure')
