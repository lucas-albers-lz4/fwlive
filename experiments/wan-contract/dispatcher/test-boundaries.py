#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Probe the v2 and input boundaries of the disposable native-only tree."""

import json
import os
from pathlib import Path
import re
import runpy
import shutil
import tempfile

experiment = runpy.run_path(str(Path(__file__).with_name("test-native-only.py")))
t = experiment["t"]
BASE = "etc/config/firewall"
OVERRIDE = "var/run/uci/firewall"
MARKER = "etc/fwlive/wan-log-baseline-v2"
LIMIT = 256 * 1024


def call(root, tree, action):
    proc, paths = t["run"](root, tree, "call", action + "_wan_logging")
    assert proc.returncode == 0 and not proc.stderr, (action, proc.stderr, proc.stdout)
    return json.loads(proc.stdout), paths


def aliases(tmp, roots):
    for key in ("network", "device"):
        for kind, items, scalar in (
            ("single", ["wan"], "wan"),
            ("pair", ["wan", "lan"], "wan lan"),
            ("quote", ["wan lan"], "'wan lan'"),
        ):
            markers = []
            for root in roots:
                for reverse in (False, True):
                    tree = tmp / key / kind / root.name / str(reverse)
                    t["initialize"](tree)
                    config = tree / BASE
                    fields = [
                        "\n".join(f"list {key} '{x}'" for x in items),
                        f'option {key} "{scalar}"',
                    ]
                    if reverse:
                        fields.reverse()
                    original = t["FIREWALL"].replace(
                        "list network 'wan'\n list network 'lan'", fields[0]
                    )
                    config.write_text(original)
                    reply, _ = call(root, tree, "enable")
                    assert reply["changed"] is True, (key, kind, reply)
                    marker = tree / MARKER
                    markers.append(marker.read_bytes())
                    shutil.rmtree(tree / "var/run/fwlive")
                    (tree / "tmp/reloads").unlink()
                    config.write_text(
                        original.replace(fields[0], fields[1]).replace("log '2'", "log '3'")
                    )
                    helper = root if root.name == "control" else tmp / "bare"
                    proc, paths = t["run"](helper, tree, restore=True)
                    assert proc.returncode == 0 and not marker.exists()
                    assert paths.count("/etc/init.d/firewall") == 1 and t["UC"] not in paths
                    assert masks(tree, BASE) == [2, 4]
                assert len(set(markers)) == 1 and markers[0].startswith(
                    b"FWLIVE_WAN_LOG_BASELINE_V2\n"
                )
                print(
                    "OBSERVED equivalent v2 records and recovery in both directions",
                    key,
                    kind,
                    root.name,
                )


def masks(tree, path):
    return [int(x) for x in re.findall(r"option\s+log\s+'(\d+)'", (tree / path).read_text())]


def status(root, tree):
    proc, _ = t["run"](root, tree, "call", "logging_status")
    assert proc.returncode == 0 and not proc.stderr
    reply = json.loads(proc.stdout)
    return reply["wan_zone"], reply["wan_log"], reply["blockers"]


def refused(root, tree, action):
    before = t["snapshot"](tree)
    reply, paths = call(root, tree, action)
    assert reply == dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"), (
        reply
    )
    assert paths == [t["UC"]] and before == t["snapshot"](tree)


def changed(root, tree, action):
    reply, paths = call(root, tree, action)
    assert reply == dict(ok=True, changed=True, wan_zone="wide"), reply
    assert paths.count("/etc/init.d/firewall") == 1
    if root.name != "control":
        assert paths == [t["UC"], *t["RELOAD"]]


def overrides(tmp, roots):
    for base in (2, 6, 7):
        for root in roots:
            tree = tmp / "override" / str(base) / root.name
            t["initialize"](tree)
            original = t["FIREWALL"].replace("log '2'", f"log '{base}'")
            (tree / BASE).write_text(original)
            (tree / OVERRIDE).write_text(t["FIREWALL"].replace("log '2'", "log '6'"))
            if root.name != "control":
                refused(root, tree, "enable")
                refused(root, tree, "disable")
                continue
            changed(root, tree, "enable")
            assert (tree / BASE).read_text() == original and masks(tree, OVERRIDE) == [7, 4]
            assert (tree / MARKER).read_bytes().endswith(b"\nwide\n6\n")
            (tree / OVERRIDE).unlink()
            shutil.rmtree(tree / "var/run/fwlive")
            (tree / "tmp/reloads").unlink()
            before = t["snapshot"](tree)
            # Use the complete control helper, not the reduced recovery experiment.
            proc, paths = t["run"](root, tree, restore=True)
            if base == 2:
                assert proc.returncode != 0 and t["snapshot"](tree) == before
                assert "/etc/init.d/firewall" not in paths
            else:
                assert proc.returncode == 0 and not (tree / MARKER).exists()
                assert paths.count("/etc/init.d/firewall") == 1 and masks(tree, BASE) == [6, 4]
        print("OBSERVED override loss with persistent mask", base)


def padded(tree, size, count=0, enabled=False):
    t["initialize"](tree)
    config = tree / BASE
    text = t["FIREWALL"].replace("log '2'", "log '3'") if enabled else t["FIREWALL"]
    text += "config rule\noption src wan\noption target DROP\noption proto tcp\n" * count
    config.write_text(text + "#" + "x" * (size - len(text) - 2) + "\n")
    assert config.stat().st_size == size


def boundaries(tmp, roots):
    for root in roots:
        for case in ("exact", "over", "expanded"):
            tree = tmp / case / root.name
            rows = 3800 if case == "expanded" else 0
            size = LIMIT + (case == "over")
            padded(tree, size, rows)
            if case == "over" and root.name != "control":
                refused(root, tree, "enable")
                continue
            changed(root, tree, "enable")
            assert masks(tree, BASE) == [3, 4] and (tree / MARKER).exists()
            saved = (tree / BASE).stat().st_size
            if case == "expanded":
                assert LIMIT < saved <= 2 * LIMIT
                if root.name != "room":
                    assert status(root, tree) == (None, False, ["no_wan_zone"])
                else:
                    assert status(root, tree) == ("wide", True, [])
                if root.name == "native":
                    refused(root, tree, "disable")
                    shutil.rmtree(tree / "var/run/fwlive")
                    proc, paths = t["run"](tmp / "bare", tree, restore=True)
                    assert proc.returncode == 0 and paths.count("/etc/init.d/firewall") == 1
                else:
                    changed(root, tree, "disable")
            else:
                changed(root, tree, "disable")
            assert masks(tree, BASE) == [2, 4] and not (tree / MARKER).exists()
            print("PASS", case, root.name, size, saved)
    for size in (LIMIT + 1, 2 * LIMIT, 2 * LIMIT + 1):
        tree = tmp / "disable" / str(size)
        padded(tree, size, enabled=True)
        if size <= 2 * LIMIT:
            assert status(roots[2], tree) == ("wide", True, [])
            changed(roots[2], tree, "disable")
            assert masks(tree, BASE) == [2, 4]
        else:
            assert status(roots[2], tree) == (None, False, ["no_wan_zone"])
            refused(roots[2], tree, "disable")
        print("PASS disable boundary", size)

    for excess in (0, 1):
        tree = tmp / "pending" / str(excess)
        edit = "firewall.local.log='6'\n"
        padded(tree, 2 * LIMIT - len(edit) + excess, enabled=True)
        (tree / "tmp/.uci/firewall").write_text(edit)
        if excess:
            refused(roots[2], tree, "disable")
        else:
            before = t["snapshot"](tree)
            reply, paths = call(roots[2], tree, "disable")
            assert reply["error"] == "firewall_changes_pending" and reply["changed"] is False, reply
            after = t["snapshot"](tree)
            after.pop("etc/fwlive/logging.lock", None)
            assert paths == [t["UC"]] and before == after
        print("PASS combined base and staged input", 2 * LIMIT + excess)


def selection(tmp, roots):
    # First match wins, even ahead of a zone named wan.
    for case, binding, expected in (
        ("wan6", "list network 'wan6'", "early"),
        ("scalar", "option network 'lan wan'", "early"),
        ("quoted", "list network 'lan wan'", "wide"),
        ("suffix", "list network 'wan60'", "wide"),
        ("list", "list network 'lan'\n list network 'wan'", "early"),
    ):
        for root in roots[:2]:
            tree = tmp / "selection" / case / root.name
            t["initialize"](tree)
            config = tree / BASE
            config.write_text(
                "config zone 'early'\n option name 'backup'\n "
                + binding
                + "\n option log '6'\n"
                + t["FIREWALL"]
            )
            for action in ("enable", "disable"):
                assert status(root, tree)[:2] == (expected, action == "disable")
                reply, paths = call(root, tree, action)
                assert reply == dict(ok=True, changed=True, wan_zone=expected), (case, root, reply)
                if root.name == "native":
                    assert paths == [t["UC"], *t["RELOAD"]]
                enabled = [7, 2, 4] if expected == "early" else [6, 3, 4]
                assert masks(tree, BASE) == (enabled if action == "enable" else [6, 2, 4])
        print("PASS selection", case, expected)


def reserve_disable_capacity(root):
    lib = root / "usr/libexec"
    replace = experiment["replace"]
    replace(
        lib / "fwlive-logging-status.uc",
        "const UCI_INPUT_BYTES = 256 * 1024;",
        "const UCI_INPUT_BYTES = 512 * 1024;",
    )
    pre = lib / "fwlive-wan-native/direct-preflight.uc"
    replace(pre, "function snapshot(paths)", "function snapshot(paths, limit)")
    replace(pre, "> 256 * 1024", "> limit")
    replace(
        pre,
        "const before = snapshot(paths);",
        """const limit = action === 'disable' ? 512 * 1024 : 256 * 1024;
	const before = snapshot(paths, limit);""",
    )
    replace(pre, "const after = snapshot(paths);", "const after = snapshot(paths, limit);")


def main(tmp, transform=None):
    roots = [tmp / "control", tmp / "native", tmp / "room"]
    for i, root in enumerate(roots[:2]):
        t["prepare"](root, i)
    experiment["install"](roots[1])
    if transform:
        transform(roots[1])
    helper = Path("usr/libexec/fwlive-logging.sh")
    (tmp / "bare" / helper.parent).mkdir(parents=True)
    shutil.copyfile(roots[1] / helper, tmp / "bare" / helper)
    shutil.copytree(roots[1], roots[2])
    reserve_disable_capacity(roots[2])
    selection(tmp, roots)
    boundaries(tmp, roots)
    overrides(tmp, roots)
    aliases(tmp, roots[:2])


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as d:
        main(Path(d))
