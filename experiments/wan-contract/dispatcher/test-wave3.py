#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare updated C1 and filtered WAN backends in private host namespaces.

Run python3 -B experiments/wan-contract/dispatcher/test-wave3.py with the
native-only.md host prerequisites and the Git object at SOURCE available
locally. Only the generated C1 copies receive the backend fixes. The reload
recorder exercises neither firewall application nor package installation.
"""

import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
scan = runpy.run_path(str(HERE / "test-zone-scan.py"))
native = scan["native"]
boundary = scan["boundary"]
t = scan["t"]
replace = native["replace"]
call = boundary["call"]
BASE = boundary["BASE"]
MARKER = boundary["MARKER"]
OVERRIDE = boundary["OVERRIDE"]
GEN = "var/run/fwlive/wan-log-generation"
INTENT = "var/run/fwlive/wan-log-reload-intent"
WAN = Path(t["WAN"][1:])
ACTIONS = ("enable", "disable")
SOURCE = "18953c9f5bade547f02da4db762ed04c5d5889ea"


def overlay(root):
    """Apply only the seven changed backend files to an unpacked C1 copy."""
    if root.resolve() == Path("/") or not (root / t["APP"][1:] / "wan.sh").is_file():
        raise ValueError("expected a staged C1 root")
    app = "openwrt-feed/luci-app-fwlive/"
    files = {
        WAN / name: "current/wan/" + name
        for name in (
            "installed-entry.uc",
            "installed-map.uc",
            "lifecycle.uc",
            "preflight-entry.uc",
            "toggle.sh",
        )
    }
    for name in ("fwlive-logging-status.uc", "fwlive-logging.sh"):
        files[WAN.parent / name] = "root/usr/libexec/" + name
    for path, src in files.items():
        target = root / path
        if target.resolve(strict=True) != root.resolve() / path or target.stat().st_nlink != 1:
            raise ValueError(target)
        target.write_bytes(
            subprocess.check_output(["git", "cat-file", "blob", SOURCE + ":" + app + src], cwd=HERE)
        )


def install(root, transform=None, *, reserve=True):
    """Convert a separate updated C1 copy to the filtered layout."""
    if not __debug__:
        raise RuntimeError("fixture transformations require assertions")
    t["install_candidate"](root)
    native["install"](root)
    scan["narrow"](root)
    if reserve:
        boundary["reserve_disable_capacity"](root)
    # The updated mapper now handles unverified compensation directly.
    wan = root / WAN
    (wan / "original-map.uc").replace(wan / "installed-map.uc")
    # The filtered owner has no shell fallback to diagnose this refusal.
    # Leave the independent snapshot and transaction checks in place.
    before = "const before = snapshot(paths, limit);" if reserve else "const before = snapshot(paths);"
    replace(
        wan / "direct-preflight.uc",
        before,
        """if (lstat(paths.overrides + '/firewall'))
		return { body: { ok: false, changed: false, wan_zone: null, error: 'firewall_override_present' } };
	""" + before,
    )
    if transform:
        transform(root)


def prepare(tmp, transform=None):
    roots = [tmp / "control", tmp / "filtered"]
    t["prepare"](roots[0], False)
    overlay(roots[0])
    shutil.copytree(*roots)
    install(roots[1], transform)
    return roots


def lost_replies(tmp, roots):
    # #1713: remove the completion byte after the real worker commits. The
    # filtered owner returns in process, so discard the return value instead.
    for route, source in (("preflight", roots[0]), ("installed", roots[0]), ("direct", roots[1])):
        root = tmp / "faults" / route
        shutil.copytree(source, root)
        if route == "direct":
            replace(root / WAN / "dispatch-toggle.uc", "return runToggle(", "runToggle(")
        else:
            entry = root / WAN / (route + "-entry.uc")
            replace(entry, r"printf('%J\t', reply", "printf('%J', reply")
        for action in ACTIONS:
            tree = tmp / "lost" / route / action
            t["scenario"](tree, "other" if route == "installed" else "normal", action)
            reply, paths = call(root, tree, action)
            assert reply == dict(
                ok=False,
                changed=None,
                wan_zone="wide" if route == "installed" else None,
                error="wan_logging_outcome_unknown",
            ), reply
            t["committed_once"](t["snapshot"](tree), paths, action)
            assert paths.count(t["UC"]) == {"preflight": 2, "installed": 4, "direct": 1}[route]
            if route == "direct":
                assert paths == [t["UC"], *t["RELOAD"]]
            print("PASS lost reply after one commit", route, action)


def reloads(tmp, roots):
    # #1714: compare verified compensation, a reload-only retry and a
    # competing edit that prevents compensation. Never replay a transaction.
    for action in ACTIONS:
        for staged in (False, True):
            histories = []
            for root in roots:
                tree = tmp / "reload" / action / str(staged) / root.name
                t["scenario"](tree, "rollback", action)
                if staged:
                    replace(
                        tree / "etc/init.d/firewall",
                        "[ ! -e /tmp/fail ]",
                        """echo "firewall.local.log='6'" >/tmp/.uci/firewall
exit 1""",
                    )
                reply, paths = call(root, tree, action)
                assert reply == dict(
                    ok=False,
                    changed=None if staged else False,
                    wan_zone="wide",
                    error="firewall_reload_failed",
                ), reply
                files = t["snapshot"](tree)
                assert INTENT in files and files["tmp/reloads"] == b"reload\n"
                if staged:
                    t["committed_once"](files, paths, action)
                    assert files["tmp/.uci/firewall"] == b"firewall.local.log='6'\n"
                    error, paths = call(root, tree, action)
                    assert (
                        error["error"] == "firewall_changes_pending" and error["changed"] is False
                    )
                    assert "/etc/init.d/firewall" not in paths and files == t["snapshot"](tree)
                else:
                    assert int(files[GEN]) == 2
                    assert boundary["masks"](tree, BASE) == [2 if action == "enable" else 3, 4]
                    # Request the already-restored mask. Only a reload is due.
                    retry = "disable" if action == "enable" else "enable"
                    assert call(root, tree, retry)[0] == reply
                    assert (tree / BASE).read_bytes() == files[BASE]
                    assert int((tree / GEN).read_text()) == 3 and (tree / INTENT).is_file()
                    assert (tree / "tmp/reloads").read_bytes() == b"reload\n" * 2
                    (tree / "tmp/fail").unlink()
                    assert call(root, tree, retry)[0] == dict(
                        ok=True, changed=False, wan_zone="wide"
                    )
                    assert (
                        not (tree / INTENT).exists() and (tree / BASE).read_bytes() == files[BASE]
                    )
                    assert (tree / "tmp/reloads").read_bytes() == b"reload\n" * 3
                histories.append((files, t["snapshot"](tree)))
            assert histories[0] == histories[1]
            print(
                "PASS reload failure", action, "staged edit" if staged else "compensation and retry"
            )


def overrides(tmp, roots, changed=boundary["changed"]):
    # #1718: a matching file and a dangling link must both block mutation.
    # Use only the standalone shell copied by independent_restore.
    for root in roots:
        tree = tmp / "override" / root.name
        t["initialize"](tree)
        changed(root, tree, "enable")
        marker = (tree / MARKER).read_bytes()
        override = tree / OVERRIDE
        for dangling in (False, True):
            if dangling:
                override.symlink_to("missing")
            else:
                shutil.copyfile(tree / BASE, override)
            before = t["snapshot"](tree)
            for action in ACTIONS:
                reply, paths = call(root, tree, action)
                assert reply == dict(
                    ok=False, changed=False, wan_zone=None, error="firewall_override_present"
                ), reply
                assert "/etc/init.d/firewall" not in paths and before == t["snapshot"](tree)
            proc, paths = t["run"](tmp / "bare", tree, restore=True)
            assert (
                proc.returncode != 0
                and t["UC"] not in paths
                and "/etc/init.d/firewall" not in paths
            )
            assert override.is_symlink() == dangling and before == t["snapshot"](tree)
            override.unlink()
        shutil.rmtree(tree / "var/run/fwlive")
        # A new override during reload must leave the marker for retry.
        service = tree / "etc/init.d/firewall"
        original = service.read_text()
        replace(service, "[ ! -e /tmp/fail ]", "cp /etc/config/firewall /var/run/uci/firewall")
        proc, paths = t["run"](tmp / "bare", tree, restore=True)
        assert proc.returncode != 0 and paths.count("/etc/init.d/firewall") == 1
        assert (tree / MARKER).read_bytes() == marker and boundary["masks"](tree, BASE) == [2, 4]
        assert override.read_bytes() == (tree / BASE).read_bytes()
        override.unlink()
        service.write_text(original)
        proc, paths = t["run"](tmp / "bare", tree, restore=True)
        assert proc.returncode == 0 and paths.count("/etc/init.d/firewall") == 1
        assert not (tree / MARKER).exists() and boundary["masks"](tree, BASE) == [2, 4]
        print("PASS override refusal, independent restore and retry", root.name)


def statuses(tmp, roots):
    # #1719: distinguish a completed scan from a failed or over-limit read
    # while retaining independent logger diagnostics in both layouts.
    limit = boundary["LIMIT"]
    for root in roots:
        maximum = limit if root == roots[0] else 2 * limit
        for case in ("empty", "malformed", "oversize", "pending"):
            tree = tmp / "status" / root.name / case
            if case in ("oversize", "pending"):
                boundary["padded"](tree, maximum + (case == "oversize"))
                if case == "pending":
                    (tree / "tmp/.uci/firewall").write_text("firewall.local.log='6'\n")
            else:
                t["initialize"](tree)
                (tree / BASE).write_text("# empty\n" if case == "empty" else "config zone 'bad\n")
            (tree / "proc/sys/net/netfilter/nf_log/2").write_text("NONE\n")
            before = t["snapshot"](tree)
            blocker = "no_wan_zone" if case == "empty" else "wan_status_unavailable"
            proc, paths = t["run"](root, tree, "call", "logging_status")
            assert proc.returncode == 0 and not proc.stderr and paths == [t["UC"]]
            status = json.loads(proc.stdout)
            assert status["blockers"] == [blocker, "nf_log_ipv4_missing"]
            assert status["wan_zone"] is None and status["wan_zone_candidates"] == []
            assert status["wan_log"] is False and status["ready"] is False
            assert status["nf_log_ipv4"] is False and status["nf_log_ipv6"] is True
            assert before == t["snapshot"](tree)
        tree = tmp / "status" / root.name / "expanded"
        boundary["padded"](tree, limit, 3800)
        boundary["changed"](root, tree, "enable")
        size = (tree / BASE).stat().st_size
        assert limit < size <= 2 * limit
        expected = (
            (None, False, ["wan_status_unavailable"]) if size > maximum else ("wide", True, [])
        )
        assert boundary["status"](root, tree) == expected
        boundary["changed"](root, tree, "disable")
        assert not (tree / MARKER).exists() and boundary["masks"](tree, BASE) == [2, 4]
        print("PASS status diagnostics and Disable after growth", root.name, size, expected)


def main(tmp, transform=None):
    roots = prepare(tmp, transform)
    for root in roots:
        tree = tmp / "discovery" / root.name
        t["initialize"](tree)
        t["discovery"](root, tree)
    t["cycle"](roots, tmp)
    lost_replies(tmp, roots)
    reloads(tmp, roots)
    t["independent_restore"](roots, tmp)
    overrides(tmp, roots)
    statuses(tmp, roots)


if __name__ == "__main__":
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
