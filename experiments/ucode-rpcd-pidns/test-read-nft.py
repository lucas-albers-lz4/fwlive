#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0

import fcntl
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent

FIXTURE = r"""
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	if (argc != 3 || strcmp(argv[1], "list") != 0 || strcmp(argv[2], "ruleset") != 0)
		return 90;
	const char *mode = getenv("FWLIVE_PIDNS_FIXTURE");
	if (strcmp(mode, "ok") == 0)
		return puts("fixture ruleset") < 0;
	if (strcmp(mode, "fail") == 0) {
		puts("partial");
		return 7;
	}
	if (strcmp(mode, "large") == 0 || strcmp(mode, "medium") == 0) {
		size_t size = strcmp(mode, "large") == 0 ? 131073 : 65536;
		for (size_t i = 0; i < size; i++)
			if (putchar('x') == EOF)
				return 91;
		return 0;
	}
	pid_t child = fork();
	if (child < 0)
		return 92;
	if (child == 0) {
		if (setsid() < 0)
			_exit(93);
		int fd = open(getenv("FWLIVE_PIDNS_READY"), O_WRONLY | O_CREAT, 0600);
		if (fd < 0)
			_exit(94);
		close(fd);
	}
	for (;;)
		pause();
}
"""


def wait_for(predicate, timeout=3):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = predicate()
        if result:
            return result
        time.sleep(0.01)
    raise AssertionError("condition did not become true before deadline")


def namespace(pid):
    try:
        return os.readlink(f"/proc/{pid}/ns/pid")
    except OSError:
        return None


def members(identity):
    return [entry.name for entry in Path("/proc").iterdir()
            if entry.name.isdigit() and namespace(entry.name) == identity]


def wait_for_tree(supervisor, marker):
    def locate():
        if not marker.is_file():
            return None
        children = Path(f"/proc/{supervisor}/task/{supervisor}/children").read_text().split()
        identity = namespace(children[0]) if len(children) == 1 else None
        return identity if identity and len(members(identity)) >= 2 else None

    return wait_for(locate)


def command(work, deadline, name):
    fixture_source = work / "fixture.c"
    fixture_source.write_text(FIXTURE)
    cc = ["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-O2"]
    exe = work / name
    target = work / "fixture"
    subprocess.run([*cc, fixture_source, "-o", target], check=True)
    subprocess.run([
        *cc, f'-DNFT_PATH="{target}"', "-DMAX_BYTES=131072", f"-DDEADLINE_MS={deadline}",
        HERE / "read-nft.c", "-o", exe,
    ], check=True)
    return exe


def environment(mode, ready):
    ready.unlink(missing_ok=True)
    return {**os.environ, "FWLIVE_PIDNS_FIXTURE": mode, "FWLIVE_PIDNS_READY": str(ready)}


def verify(work):
    exe = command(work, 1200, "read-nft")
    cancel_exe = command(work, 10000, "read-nft-cancel")
    ready = work / "ready"
    for mode, status, stdout in [
        ("ok", 0, b"fixture ruleset\n"),
        ("fail", 7, b""),
        ("large", 126, b""),
    ]:
        res = subprocess.run([exe], env=environment(mode, ready), capture_output=True, timeout=3)
        assert (res.returncode, res.stdout) == (status, stdout), (res, mode)

    with subprocess.Popen([exe], env=environment("hang", ready), stdout=subprocess.PIPE) as proc:
        identity = wait_for_tree(proc.pid, ready)
        assert proc.communicate(timeout=3)[0] == b""
        assert proc.returncode == 124
        wait_for(lambda: not members(identity))

    # A long deadline decouples the cancellation checks from timer expiry.
    with subprocess.Popen([cancel_exe], env=environment("hang", ready), stdout=subprocess.PIPE) as proc:
        identity = wait_for_tree(proc.pid, ready)
        proc.kill()
        assert proc.communicate(timeout=3)[0] == b""
        assert proc.returncode == -signal.SIGKILL
        wait_for(lambda: not members(identity))

    # The RPC reader stays open but drains nothing. The deadline still applies
    # to publishing, so the supervisor must exit while the pipe is full.
    source, sink = os.pipe()
    with os.fdopen(source, "rb") as source, os.fdopen(sink, "wb") as sink:
        fcntl.fcntl(source.fileno(), fcntl.F_SETPIPE_SZ, 4096)
        original_flags = fcntl.fcntl(sink.fileno(), fcntl.F_GETFL)
        with subprocess.Popen([exe], env=environment("medium", ready), stdout=sink) as proc:
            assert proc.wait(timeout=3) == 124
            assert fcntl.fcntl(sink.fileno(), fcntl.F_GETFL) == original_flags
        sink.close()
        assert len(source.read()) == 4096

    # Simulate an owning process (e.g. the ucode entry point) disappearing.
    identity = None
    pidfile = work / "reader.pid"
    with subprocess.Popen(
        ["python3", "-c", """
import subprocess
import sys
from pathlib import Path
p = subprocess.Popen([sys.argv[1]], stdout=subprocess.DEVNULL)
pidfile = Path(sys.argv[2])
tmpfile = pidfile.with_suffix(".tmp")
tmpfile.write_text(str(p.pid))
tmpfile.replace(pidfile)
p.wait()
""", cancel_exe, pidfile],
        env=environment("hang", ready),
    ) as launcher:
        reader = wait_for(lambda: int(pidfile.read_text()) if pidfile.is_file() else 0)
        identity = wait_for_tree(reader, ready)
        launcher.kill()
        assert launcher.wait(timeout=3) == -signal.SIGKILL
        wait_for(lambda: not members(identity))
    print("PASS fixed args, overflow, timeout, owner death, reader SIGKILL and backpressure")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="fwlive-pidns-host-") as directory:
        verify(Path(directory))
