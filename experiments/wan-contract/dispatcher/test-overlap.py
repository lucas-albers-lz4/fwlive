#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Hold one reload while a second dispatcher uses the same private UCI state."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import runpy
import tempfile
import time

scan = runpy.run_path(str(Path(__file__).with_name("test-zone-scan.py")))
t = scan["t"]
boundary = scan["boundary"]
MARKER = boundary["MARKER"]
GEN = "var/run/fwlive/wan-log-generation"
INTENT = "var/run/fwlive/wan-log-reload-intent"
STUB = """#!/bin/sh
[ "$#" = 1 ] && [ "$1" = reload ] || exit 90
echo reload >>/tmp/reloads
if mkdir /tmp/first 2>/dev/null; then
	n=0
	while [ ! -f /tmp/release ]; do
		n=$((n+1))
		[ "$n" -lt 1200 ] || exit 91
		sleep 0.01
	done
	echo released >/tmp/finished
	exit 1
fi
exit 0
"""


def invoke(root, tree, method, tag):
    proc, paths = t["run"](root, tree, "call", method, trace_name=tag + ".trace")
    assert proc.returncode == 0 and not proc.stderr, (proc.stdout, proc.stderr)
    assert paths[0] == t["UC"] and paths.count(t["UC"]) == 1
    assert paths.count("/etc/init.d/firewall") == int(method != "logging_status")
    return json.loads(proc.stdout)


def overlap(root, tree, first, second):
    t["scenario"](tree, "normal", "enable")
    if first == "disable":
        boundary["changed"](root, tree, "enable")
        (tree / "tmp/reloads").unlink()
    (tree / "etc/init.d/firewall").write_text(STUB)
    with ThreadPoolExecutor(max_workers=1) as executor:
        older = executor.submit(invoke, root, tree, first + "_wan_logging", "older")
        try:
            deadline = time.monotonic() + 8
            while not (tree / "tmp/first").is_dir():
                if older.done():
                    raise AssertionError(older.result())
                assert time.monotonic() < deadline, "reload gate timeout"
                time.sleep(0.01)
            generation = int((tree / GEN).read_text())
            assert (tree / INTENT).is_file() and (tree / MARKER).is_file()
            status = invoke(root, tree, "logging_status", "during")
            assert status["wan_zone"] == "wide" and status["wan_log"] is (first == "enable")
            reply = invoke(root, tree, second + "_wan_logging", "newer")
            assert reply == dict(ok=True, changed=first != second, wan_zone="wide"), reply
            assert not older.done()
            assert int((tree / GEN).read_text()) == generation + 1
            assert not (tree / INTENT).exists()
            assert boundary["masks"](tree, boundary["BASE"]) == [3 if second == "enable" else 2, 4]
            if second == "enable":
                assert (
                    tree / MARKER
                ).read_bytes() == b"FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan lan\n\nwide\n2\n"
            else:
                assert not (tree / MARKER).exists()
            saved = t["snapshot"](tree)
            assert saved["tmp/reloads"] == b"reload\nreload\n"
        finally:
            (tree / "tmp/release").touch()
        result = older.result()
    assert result == dict(
        ok=False, changed=None, error="firewall_reload_failed", wan_zone="wide"
    ), result
    assert t["snapshot"](tree) == {**saved, "tmp/release": b"", "tmp/finished": b"released\n"}
    print("PASS late reload failure", root.name, first, second)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as d:
        for variant in ("full", "filtered"):
            root = Path(d) / variant
            t["prepare"](root, True)
            scan["native"]["install"](root)
            if variant == "filtered":
                scan["narrow"](root)
            for first in ("enable", "disable"):
                for second in ("enable", "disable"):
                    overlap(root, Path(d) / "cases" / variant / first / second, first, second)
