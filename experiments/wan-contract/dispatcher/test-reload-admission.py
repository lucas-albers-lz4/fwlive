#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Bound concurrent WAN owners in a private copy of the explicit-stop study."""

from concurrent.futures import ThreadPoolExecutor
import fcntl
import json
import os
from pathlib import Path
import runpy
import shutil
import tempfile
from threading import Barrier
import time

HERE = Path(__file__).resolve().parent
owner = runpy.run_path(str(HERE / "test-owner-pipe.py"))
wave = owner["wave"]
t = owner["t"]
replace = wave["replace"]


def install(root):
    """Apply only to a private staging tree with the separate worker."""
    if not __debug__ or root.resolve() == Path("/"):
        raise ValueError("expected a private fixture")
    worker = root / owner["worker"]
    with (worker.parent / "reload-admission.uc").open("xb") as out:
        out.write((HERE / "reload-admission.uc").read_bytes())
    replace(
        worker,
        """let run;
try {
	run = loadfile('/usr/libexec/fwlive-wan-native/dispatch-toggle.uc',
		{ raw_mode: true })();""",
        """let run, slot;
try {
	const acquire = loadfile('/usr/libexec/fwlive-wan-native/reload-admission.uc',
		{ raw_mode: true })();
	slot = acquire(ARGV[0]);
	if (slot)
		run = loadfile('/usr/libexec/fwlive-wan-native/dispatch-toggle.uc',
			{ raw_mode: true })();""",
    )
    replace(worker, "// Keep a definite", "slot?.close();\n// Keep a definite")


START = [t["UC"], "/bin/sh", t["UC"]]
GATED = """#!/bin/sh
[ "$#" = 1 ] && [ "$1" = reload ] || exit 90
echo reload >>/tmp/reloads
for gate in first second; do
	if mkdir "/tmp/$gate" 2>/dev/null; then
		i=0
		while [ ! -f "/tmp/release-$gate" ]; do
			i=$((i+1))
			[ "$i" -lt 1200 ] || exit 91
			sleep 0.01
		done
		[ "$gate" != first ] || [ ! -f /tmp/fail ]
		exit $?
	fi
done
exit 0
"""


def invoke(root, tree, action, tag):
    proc, paths = t["run"](root, tree, "call", action + "_wan_logging", trace_name=tag + ".trace")
    assert not proc.stderr and proc.returncode == 0, (proc.stderr, proc.stdout)
    assert paths[:3] == START and paths.count("/etc/init.d/firewall") == 1, paths
    return json.loads(proc.stdout)


def refused(root, tree, action):
    before = t["snapshot"](tree)
    reply, paths = wave["call"](root, tree, action)
    assert reply == dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"), (
        reply
    )
    assert paths == START and before == t["snapshot"](tree)


def wait_at(path, task):
    deadline = time.monotonic() + 8
    while not path.exists():
        if task.done():
            raise AssertionError(task.result())
        assert time.monotonic() < deadline, path
        time.sleep(0.01)


def overlap(root, tree, failure):
    t["initialize"](tree)
    if failure:
        (tree / "tmp/fail").touch()
    (tree / "etc/init.d/firewall").write_text(GATED)
    release = tree / "tmp/release-first"
    stop = tree / "tmp/release-second"
    with ThreadPoolExecutor(max_workers=2) as executor:
        first = executor.submit(invoke, root, tree, "enable", "first")
        try:
            wait_at(tree / "tmp/first", first)
            assert wave["boundary"]["status"](root, tree) == ("wide", True, [])
            refused(root, tree, "enable")
            second = executor.submit(invoke, root, tree, "disable", "second")
            wait_at(tree / "tmp/second", second)
            # Both reloads are waiting and the shared transaction lock is free.
            with (tree / "etc/fwlive/logging.lock").open("rb") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            assert wave["boundary"]["status"](root, tree) == ("wide", False, [])
            for action in wave["ACTIONS"]:
                refused(root, tree, action)
            assert not first.done() and not second.done()
            stop.touch()
            assert second.result() == dict(ok=True, changed=True, wan_zone="wide")
            saved = t["snapshot"](tree)
            assert int(saved[wave["GEN"]]) == 2 and saved["tmp/reloads"] == b"reload\n" * 2
            assert wave["MARKER"] not in saved and wave["INTENT"] not in saved
            refused(root, tree, "enable")
            assert not first.done()
        finally:
            stop.touch()
            release.touch()
        result = first.result()
    if failure:
        assert result == dict(
            ok=False, changed=None, wan_zone="wide", error="firewall_reload_failed"
        )
    else:
        assert result == dict(ok=True, changed=True, wan_zone="wide")
    assert t["snapshot"](tree) == {**saved, "tmp/release-first": b""}
    assert invoke(root, tree, "enable", "again") == dict(ok=True, changed=True, wan_zone="wide")
    assert wave["boundary"]["masks"](tree, wave["BASE"]) == [3, 4]
    assert int((tree / wave["GEN"]).read_text()) == 3
    assert (tree / "tmp/reloads").read_bytes() == b"reload\n" * 3
    print(
        "PASS explicit stop, duplicate exclusion and re-enable after late",
        "failure" if failure else "success",
    )


def burst(root, tree, action):
    # Race initial slot creation as well as acquisition. Keep the winning
    # reload open until all five refusals arrive.
    t["scenario"](tree, "normal", action)
    (tree / "etc/init.d/firewall").write_text(GATED)
    start = Barrier(6)

    def attempt(index):
        start.wait(timeout=8)
        proc, paths = t["run"](
            root, tree, "call", action + "_wan_logging", trace_name=f"{index}.trace"
        )
        assert not proc.stderr and proc.returncode == 0
        return json.loads(proc.stdout), paths

    with ThreadPoolExecutor(max_workers=6) as executor:
        tasks = [executor.submit(attempt, i) for i in range(6)]
        try:
            deadline = time.monotonic() + 8
            while not (tree / "tmp/first").is_dir() or sum(job.done() for job in tasks) < 5:
                assert time.monotonic() < deadline, "admission failed to return during reload"
                time.sleep(0.01)
            pending = [job for job in tasks if not job.done()]
            assert len(pending) == 1
            for task in tasks:
                if task != pending[0]:
                    reply, paths = task.result()
                    assert reply == dict(
                        ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"
                    )
                    assert paths == START
        finally:
            for gate in ("first", "second"):
                (tree / f"tmp/release-{gate}").touch()
        reply, paths = pending[0].result()
        assert reply == dict(ok=True, changed=True, wan_zone="wide")
        t["committed_once"](t["snapshot"](tree), paths, action)
    print("PASS one transaction from six simultaneous requests", action)


HOOK = """#!/bin/sh
[ "$#" = 1 ] && [ "$1" = reload ] || exit 90
echo reload >>/tmp/reloads
(
	echo ready > /tmp/hook
	i=0
	while [ ! -f /tmp/end-hook ]; do
		i=$((i+1))
		[ "$i" -lt 1200 ] || exit 91
		sleep 0.01
	done
	echo done > /tmp/hook-done
) </dev/null >/dev/null 2>&1 &
exit 0
"""


def hook(tmp, root, inherited):
    # Keep the namespace alive after the worker exits. Repeat with 'e'
    # deliberately removed to prove that this test observes an inherited fd.
    copy = tmp / "reader" / str(inherited)
    shutil.copytree(root, copy)
    pipe = copy / wave["WAN"] / "owner-pipe.uc"
    replace(pipe, "lstat, popen", "lstat, popen, writefile")
    replace(
        pipe,
        "const status = pipe.close();",
        """const status = pipe.close();
	writefile('/tmp/closed', '1');
	for (let i = 0; i < 1200 && !lstat('/tmp/release-reader'); i++)
		sleep(10);""",
    )
    if inherited:
        replace(copy / wave["WAN"] / "reload-admission.uc", "open(path, 're')", "open(path, 'r')")
    tree = tmp / "hook" / str(inherited)
    t["initialize"](tree)
    (tree / "etc/init.d/firewall").write_text(HOOK)
    with ThreadPoolExecutor(max_workers=1) as executor:
        first = executor.submit(invoke, copy, tree, "enable", "hook")
        try:
            wait_at(tree / "tmp/hook", first)
            wait_at(tree / "tmp/closed", first)
            if inherited:
                refused(root, tree, "enable")
            else:
                reply, paths = wave["call"](root, tree, "enable")
                assert reply == dict(ok=True, changed=False, wan_zone="wide") and paths == START
            (tree / "tmp/end-hook").touch()
            wait_at(tree / "tmp/hook-done", first)
        finally:
            (tree / "tmp/end-hook").touch()
            (tree / "tmp/release-reader").touch()
        assert first.result() == dict(ok=True, changed=True, wan_zone="wide")
    assert (tree / "tmp/reloads").read_bytes() == b"reload\n"
    print(
        "PASS background hook", "blocked in inherited-fd control" if inherited else "held no slot"
    )


def unsafe_paths(tmp, root):
    for name in ("parent", "permissions", "symlink", "file", "fifo"):
        tree = tmp / "refuse" / name
        t["initialize"](tree)
        for action in wave["ACTIONS"]:
            path = tree / ("var/run/fwlive-wan-" + action)
            if name == "parent":
                path.parent.chmod(0o777)
            elif name == "permissions":
                path.mkdir()
                path.chmod(0o755)
            elif name == "symlink":
                path.symlink_to("uci")
            elif name == "file":
                path.write_text("12345\n")
            else:
                os.mkfifo(path)
            refused(root, tree, action)
        print("PASS invalid slot layout", name)


def interruption(tmp, root):
    cut = tmp / "cut"
    shutil.copytree(root, cut)
    replace(
        cut / wave["WAN"] / "lifecycle.uc",
        "const succeeded = reload() === true;",
        "reload(); exit(75);",
    )
    for action in wave["ACTIONS"]:
        tree = tmp / "interrupt" / action
        t["scenario"](tree, "normal", action)
        result = invoke(cut, tree, action, "cut")
        assert result == dict(
            ok=False, changed=None, wan_zone=None, error="wan_logging_outcome_unknown"
        )
        assert int((tree / wave["GEN"]).read_text()) == 1 and (tree / wave["INTENT"]).is_file()
        before = (tree / wave["BASE"]).read_bytes()
        assert invoke(root, tree, action, "retry") == dict(ok=True, changed=False, wan_zone="wide")
        assert (tree / wave["BASE"]).read_bytes() == before and not (tree / wave["INTENT"]).exists()
        print("PASS slot release on interrupted owner", action)


def main(tmp):
    _, root = wave["prepare"](tmp, owner["study"]["specialize"])
    owner["install"](root)
    owner["allow_explicit_stop"](root)
    install(root)
    for action in wave["ACTIONS"]:
        burst(root, tmp / "burst" / action, action)
    for failure in (False, True):
        overlap(root, tmp / "overlap" / str(failure), failure)
    for inherited in (False, True):
        hook(tmp, root, inherited)
    unsafe_paths(tmp, root)
    interruption(tmp, root)


if __name__ == "__main__":
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
