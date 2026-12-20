#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Kill only our own private fixture process, after verifying its lock state."""

import fcntl
import os
from pathlib import Path
import select
import signal
import subprocess
import sys


def locked(handle):
    try:
        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return True
    fcntl.flock(handle, fcntl.LOCK_UN)
    return False


def interrupt(command):
    directory, route, action, point = command[-4:]
    if route != "owner" or action not in ("enable", "disable"):
        raise ValueError("expected a private toggle")
    held = {"after-stage": True, "after-commit": True,
            "during-reload": False, "before-reply": False}[point]
    with (Path(directory) / "lock").open("r+") as lock:
        with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
            try:
                if not select.select([child.stdout], [], [], 10)[0]:
                    raise TimeoutError(point)
                if os.read(child.stdout.fileno(), 256) != (point + "\n").encode():
                    raise RuntimeError(f"missing interruption barrier at {point}")
                if locked(lock) != held:
                    raise RuntimeError(f"wrong lock state at {point}")
                child.kill()
                if child.wait(timeout=5) != -signal.SIGKILL:
                    raise RuntimeError(f"worker survived {point}")
                if locked(lock) or child.stdout.read():
                    raise RuntimeError(f"lock or reply survived {point}")
            finally:
                if child.poll() is None:
                    child.kill()


if __name__ == "__main__":
    interrupt(sys.argv[1:])
