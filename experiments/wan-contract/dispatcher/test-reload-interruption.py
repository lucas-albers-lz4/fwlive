#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare indistinguishable reload outcomes on the private combined candidate."""

import os
from pathlib import Path
import runpy
import shutil
import tempfile

here = Path(__file__).resolve().parent
study = runpy.run_path(str(here / "test-recovery.py"))
wave = runpy.run_path(str(here / "test-wave3.py"))
t = wave["t"]
boundary = wave["boundary"]
call = wave["call"]
marker = wave["MARKER"]
generation = wave["GEN"]
intent = wave["INTENT"]
base = wave["BASE"]


def interrupt(root, cut, tree, action, outcome):
    t["initialize"](tree)
    if action == "disable":
        boundary["changed"](root, tree, "enable")
        (tree / "tmp/reloads").unlink()
    if outcome == "failure":
        (tree / "tmp/fail").touch()
    proc, paths = t["run"](cut, tree, "call", action + "_wan_logging")
    assert proc.returncode == 75 and not proc.stdout and not proc.stderr, proc
    assert paths == [t["UC"], *t["RELOAD"]], paths
    if outcome == "failure":
        (tree / "tmp/fail").unlink()
    files = t["snapshot"](tree)
    assert files["tmp/reloads"] == b"reload\n"
    assert int(files[generation]) == (1 if action == "enable" else 2)
    assert files[intent] and files[marker]
    assert boundary["masks"](tree, base) == [3 if action == "enable" else 2, 4]
    # Status describes committed UCI, even when the reload recorder failed.
    status = boundary["status"](root, tree)
    assert status == ("wide", action == "enable", []), status
    assert t["snapshot"](tree) == files
    return files


def recover(root, tree, first, second, files):
    staged = tree / "tmp/.uci/firewall"
    staged.write_text("firewall.local.log='6'\n")
    pending = t["snapshot"](tree)
    blocked, paths = call(root, tree, second)
    assert blocked["error"] == "firewall_changes_pending" and blocked["changed"] is False
    assert paths == [t["UC"]] and t["snapshot"](tree) == pending
    if "tmp/.uci/firewall" in files:
        staged.write_bytes(files["tmp/.uci/firewall"])
    else:
        staged.unlink()
    reply, paths = call(root, tree, second)
    assert reply == dict(ok=True, changed=first != second, wan_zone="wide"), reply
    assert paths == [t["UC"], *t["RELOAD"]]
    after = t["snapshot"](tree)
    assert after["tmp/reloads"] == b"reload\nreload\n"
    assert int(after[generation]) == int(files[generation]) + 1 and intent not in after
    assert boundary["masks"](tree, base) == [3 if second == "enable" else 2, 4]
    if first == second:
        assert after[base] == files[base]
    if second == "enable":
        assert after[marker] == files[marker]
    else:
        assert marker not in after


def main(tmp):
    _, root = wave["prepare"](tmp, study["specialize"])
    cut = tmp / "interrupted"
    shutil.copytree(root, cut)
    # Exit immediately after the reload, before finish() can compensate or
    # retire state. This models the missing owner, not the rpcd timer itself.
    wave["replace"](
        cut / wave["WAN"] / "lifecycle.uc",
        "const succeeded = reload() === true;",
        "reload(); exit(75);",
    )
    for first in wave["ACTIONS"]:
        results = []
        for outcome in ("success", "failure"):
            tree = tmp / first / outcome
            files = interrupt(root, cut, tree, first, outcome)
            results.append(files)
            for second in wave["ACTIONS"]:
                retry = tmp / "retry" / first / outcome / second
                shutil.copytree(tree, retry)
                recover(root, retry, first, second, files)
                print("PASS explicit recovery", first, outcome, second)
        assert results[0] == results[1]
        print("PASS identical persistent and volatile evidence", first)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as d:
        main(Path(d))
