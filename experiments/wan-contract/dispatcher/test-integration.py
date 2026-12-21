#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare shipped and split input budgets on private bounded C1 exports."""

from pathlib import Path
import argparse
import json
import os
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
prepare = runpy.run_path(str(HERE / "prepare-native-pair.py"))["prepare"]
b = runpy.run_path(str(HERE / "test-boundaries.py"))
t = b["t"]


def projected_bytes(tree):
    # Host comparison only. Ask libuci for the normalized file before a
    # write. Account for any new mask separately in the boundary cases.
    # Do not let the CLI consult host overrides or pending changes.
    command = [
        "bwrap", "--unshare-all", "--die-with-parent", "--clearenv",
        "--ro-bind", "/lib", "/lib", "--ro-bind", t["LIB"], t["LIB"],
        "--ro-bind", t["UCI"], "/bin/uci", "--ro-bind", tree / "etc", "/etc",
        "--tmpfs", "/tmp", "--dir", "/tmp/.uci", "--dir", "/var/run/uci",
    ]
    if Path("/lib64").exists():
        command.extend(["--ro-bind", "/lib64", "/lib64"])
    command.extend(["/bin/uci", "-N", "export", "firewall"])
    output = subprocess.check_output(command, timeout=10)
    header = b"package firewall\n"
    assert output.startswith(header)
    return len(output) - len(header)


def forecast(root, scratch):
    # Inject the experiment only into the host namespace copy. The probe
    # records a count, never any configuration values or identifiers.
    runpy.run_path(str(HERE / "prepare-native-pair.py"))["install_forecast"](root)
    b["experiment"]["replace"](
        root / t["WAN"][1:] / "lifecycle.uc",
        "const count = projectedSize(view, target);",
        """const count = projectedSize(view, target);
		require('fs').writefile('/tmp/forecast', '' + count);""",
    )
    owner_only = [t["UC"], "/bin/sh", t["UC"]]
    staged = scratch / "forecast-staged"
    t["initialize"](staged)
    delta = staged / "tmp/.uci/firewall"
    delta.write_text("firewall.local.log='6'\n")
    # The installed transaction normally creates its lock on first use.
    (staged / "etc/fwlive").mkdir()
    (staged / "etc/fwlive/logging.lock").touch()
    original = t["snapshot"](staged)
    reply, paths = b["call"](root, staged, "enable")
    assert reply["error"] == "firewall_changes_pending" and reply["changed"] is False
    assert paths == owner_only and not (staged / "tmp/forecast").exists()
    assert original == t["snapshot"](staged)
    print("PASS staged operator edit precedes forecast")

    for mask in ("2", "", "0002"):
        for offset in (-1, 0, 1):
            tree = scratch / f"forecast-{mask}-{offset}"
            t["initialize"](tree)
            config = tree / b["BASE"]
            raw = config.read_text()
            if mask:
                raw = raw.replace("log '2'", f"log '{mask}'")
            else:
                raw = raw.replace(" option log '2'\n", "")
            raw += "config rule\noption target DROP\n" * 800
            raw += """config rule 'sample'
list note "l'été"
list note "café"
option padding 'X'
"""
            config.write_text(raw)
            # Actual export, plus the log option if the writer adds it.
            expected = b["LIMIT"] + offset
            extra = expected - projected_bytes(tree) - (len("\toption log '1'\n") if not mask else 0)
            assert extra > 0
            config.write_text(raw.replace("'X'", "'" + "x" * (extra + 1) + "'"))
            assert config.stat().st_size < b["LIMIT"]
            initial = config.read_bytes()
            if mask == "0002":
                (tree / "tmp/fail").touch()
            reply, paths = b["call"](root, tree, "enable")
            assert (tree / "tmp/forecast").read_text() == str(expected), reply
            if offset > 0:
                assert reply == dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable")
                assert paths == owner_only and config.read_bytes() == initial
                assert not (tree / b["MARKER"]).exists()
                for name in ("wan-log-generation", "wan-log-reload-intent", "wan-writer/firewall"):
                    assert not (tree / "var/run/fwlive" / name).exists()
            elif mask == "0002":
                assert reply["error"] == "firewall_reload_failed", reply
                assert config.stat().st_size == expected and b"option log '0002'" in config.read_bytes()
                assert b["status"](root, tree)[0] == "wide"
            else:
                assert reply["ok"] and config.stat().st_size == expected
                assert b["call"](root, tree, "disable")[0]["ok"]
                assert not (tree / b["MARKER"]).exists()
            print("PASS forecast", expected, "original log", repr(mask))
    for phase, anchor in (("early", "if (!snapshotMatches(uci, view))"),
                          ("late", "saveReloadIntent(state, plan);")):
        copy = shutil.copytree(root, scratch / f"instrumented-{phase}")
        edit = r"require('fs').writefile('/etc/config/firewall', view.original + '# operator edit\n');"
        injection = edit + "\n\t\t" + anchor if phase == "early" else anchor + "\n\t" + edit
        b["experiment"]["replace"](copy / t["WAN"][1:] / "lifecycle.uc", anchor, injection)
        tree = scratch / f"race-{phase}"
        t["initialize"](tree)
        config = tree / b["BASE"]
        edited = config.read_bytes() + b"# operator edit\n"
        reply, paths = b["call"](copy, tree, "enable")
        assert reply["error"] == "firewall_commit_raced" and reply["changed"] is False, reply
        assert paths == owner_only and config.read_bytes() == edited
        marker = tree / b["MARKER"]
        intent = tree / "var/run/fwlive/wan-log-reload-intent"
        generation = tree / "var/run/fwlive/wan-log-generation"
        for record in (marker, intent, generation):
            assert record.exists() == (phase == "late"), record
        if phase == "late":
            retry, _ = b["call"](root, tree, "disable")
            assert retry["ok"] and not marker.exists() and not intent.exists(), retry
            assert config.read_bytes() == edited
        print("PASS intervening operator edit", phase)



def pending_cases(root, scratch, cases, rollback):
    instrumented = shutil.copytree(root, scratch / "interrupted-stop")
    if rollback:
        anchor = "saveReloadIntent(state, rollback);"
        fault = anchor + "\n\texit(1);"
    else:
        anchor = "const succeeded = reload() === true;"
        fault = "exit(1);\n\t\t" + anchor
    b["experiment"]["replace"](instrumented / t["WAN"][1:] / "lifecycle.uc", anchor, fault)
    tree = scratch / "pending-stop"
    t["initialize"](tree)
    assert b["call"](root, tree, "enable")[0]["changed"]
    config = tree / b["BASE"]
    with config.open("ab") as out:
        out.write(b"config rule\noption pad " + b"x" * b["LIMIT"] + b"\n")
    if rollback:
        (tree / "tmp/fail").touch()
    reply, paths = b["call"](instrumented, tree, "disable")
    assert reply["error"] == "wan_logging_outcome_unknown", reply
    assert paths.count("/etc/init.d/firewall") == int(rollback)
    (tree / "tmp/fail").unlink(missing_ok=True)
    assert b["LIMIT"] < config.stat().st_size < 2 * b["LIMIT"]
    assert b["masks"](tree, b["BASE"]) == [2, 4]
    before = t["snapshot"](tree)
    proc, _ = t["run"](root, tree, "call", "logging_status")
    result = json.loads(proc.stdout)
    assert result["blockers"] == ["wan_disable_unconfirmed", "wan_enable_size_limit"], result
    assert not result["wan_log"] and before == t["snapshot"](tree)
    cases.append(("pending-rollback" if rollback else "pending", result, "retry"))
    intent = tree / "var/run/fwlive/wan-log-reload-intent"
    generation = tree / "var/run/fwlive/wan-log-generation"
    plan = json.loads(intent.read_bytes())
    assert (plan["previous"], plan["target"]) == (("2", "3") if rollback else ("3", "2"))
    for path, edit in ((generation, b"1234\n"), (intent, b"bad\n"),
                       (config, config.read_bytes().replace(b"option name 'wan'", b"option name 'wan2'"))):
        saved = path.read_bytes()
        assert edit != saved
        path.write_bytes(edit)
        assert "wan_disable_unconfirmed" not in b["status"](root, tree)[2]
        path.write_bytes(saved)
    saved = config.read_bytes()
    reply, paths = b["call"](root, tree, "disable")
    assert reply["ok"] and not reply["changed"] and paths.count("/etc/init.d/firewall") == 1, reply
    assert not intent.exists() and not (tree / b["MARKER"]).exists() and config.read_bytes() == saved
    assert b["status"](root, tree) == ("wide", False, ["wan_enable_size_limit"])
    print("PASS interrupted oversized stop, stale evidence and explicit retry")


def compensation_growth(root, scratch):
    instrumented = shutil.copytree(root, scratch / "growth-reload")
    anchor = "const succeeded = reload() === true;"
    edit = """const fs = require('fs');
		const path = '/etc/config/firewall';
		fs.writefile(path, fs.readfile(path) + fs.readfile('/tmp/append'));
		"""
    b["experiment"]["replace"](instrumented / t["WAN"][1:] / "lifecycle.uc", anchor, edit + anchor)
    for over in (0, 1):
        tree = scratch / f"rollback-size-{over}"
        t["initialize"](tree)
        assert b["call"](root, tree, "enable")[0]["changed"]
        config = tree / b["BASE"]
        saved = config.read_bytes()
        raw = b"config rule\noption pad "
        # A compact appended section expands on normalization.
        config.write_bytes(saved + raw + b"x\n")
        fill = 2 * b["LIMIT"] + over - projected_bytes(tree) + 1
        extra = raw + b"x" * fill + b"\n"
        config.write_bytes(saved)
        (tree / "tmp/append").write_bytes(extra)
        (tree / "tmp/fail").touch()
        reply, paths = b["call"](instrumented, tree, "disable")
        assert reply["error"] == "firewall_reload_failed" and paths.count("/etc/init.d/firewall") == 1
        assert (tree / b["MARKER"]).exists()
        if over:
            assert reply["changed"] is None, reply
            assert config.read_bytes() == saved.replace(b"log '3'", b"log '2'") + extra
            assert b["status"](root, tree)[2][0] == "wan_disable_unconfirmed"
            (tree / "tmp/fail").unlink()
            retry, _ = b["call"](root, tree, "disable")
            assert retry["ok"] and not retry["changed"] and not (tree / b["MARKER"]).exists()
        else:
            assert reply["changed"] is False and b["masks"](tree, b["BASE"]) == [3, 4], reply
            assert config.stat().st_size == 2 * b["LIMIT"]
        print("PASS compensation with unrelated growth", 2 * b["LIMIT"] + over)


def size_notice(root, scratch):
    view = scratch / "size-view"
    shutil.copytree(root.parent / "htdocs", view / "openwrt-feed/luci-app-fwlive/htdocs")
    shutil.copytree(HERE.parents[2] / "tests/lib", view / "tests/lib")
    script = view / "tests/test-size-notice.js"
    shutil.copyfile(HERE / script.name, script)
    limit = b["LIMIT"]
    delta = "firewall.local.log='6'\n"
    cases = []
    for label, size, active, staged, expected in (
        ("exact", limit, False, "", "enable"),
        ("one-over", limit + 1, False, "", "size"),
        ("active", 2 * limit, True, "", "disable"),
        ("recovered", 2 * limit, False, "", "size"),
        ("unavailable", 2 * limit + 1, False, "", "unavailable"),
        ("staged-over", limit + 1 - len(delta), False, delta, "size"),
        ("staged-exact", limit - len(delta), False, delta, "enable"),
    ):
        tree = scratch / ("notice-" + label)
        b["padded"](tree, size, enabled=active)
        if staged:
            (tree / "tmp/.uci/firewall").write_text(staged)
        proc, _ = t["run"](root, tree, "call", "logging_status")
        assert proc.returncode == 0 and not proc.stderr, (proc.stderr, proc.stdout)
        result = json.loads(proc.stdout)
        blockers = {"size": ["wan_enable_size_limit"], "unavailable": ["wan_status_unavailable"]}
        assert result["blockers"] == blockers.get(expected, []), (label, result)
        assert result["wan_log"] is active
        cases.append([label, result, expected])
    # Simulate an operator staging a change after the initial stat and
    # cursor load. A changed or oversized second stamp invalidates both
    # the selected zone and the Enable size decision.
    for size in (limit, 2 * limit):
        tree = scratch / f"status-race-{size}"
        b["padded"](tree, size)
        copy = shutil.copytree(root, scratch / f"instrumented-status-{size}")
        worker = copy / "usr/libexec/fwlive-logging-status-worker.uc"
        anchor = "const result = loggingStatus(loaded ? config : null);"
        edit = f"require('fs').writefile('/tmp/.uci/firewall', {json.dumps(delta)});"
        b["experiment"]["replace"](worker, anchor, anchor + "\n" + edit)
        assert b["status"](copy, tree) == (None, False, ["wan_status_unavailable"])
        assert (tree / "tmp/.uci/firewall").read_text() == delta
        print("PASS status invalidated by staged edit", size)
    for rollback in (False, True):
        pending_cases(root, scratch / f"stop-{rollback}", cases, rollback)
    compensation_growth(root, scratch)
    subprocess.run(["node", script], input=json.dumps(cases), text=True, check=True)


def recovery_trial(source, scratch):
    pair = scratch / "recovery"
    prepare(source, pair, recovery=True)
    root = pair / "applications/luci-app-fwlive/root"
    app = root / t["APP"][1:]
    (app / "fwlive.uc").rename(app / "entry.uc")
    limit = b["LIMIT"]
    # The trial changes WAN dispatch only. Preserve the package hooks,
    # registration, ACL, method schema and reply mapper from the WAN stack.
    stock = source / "applications/luci-app-fwlive"
    for name in ("usr/libexec/rpcd/fwlive", "usr/share/rpcd/acl.d/luci-app-fwlive.json",
                 "usr/libexec/fwlive-wan-native/installed-map.uc"):
        assert (root / name).read_bytes() == (stock / "root" / name).read_bytes(), name
    expected = (stock / "Makefile").read_text().replace(" fwlive-poll/wan.sh", "")
    assert (root.parent / "Makefile").read_text() == expected
    assert not (app / "wan.sh").exists()
    discovery = scratch / "recovery-discovery"
    t["initialize"](discovery)
    t["discovery"](root, discovery)
    assert (app / "entry.uc").read_bytes() == (stock / "root" / t["APP"][1:] / "fwlive.uc").read_bytes()
    print("PASS recovery package hooks, ACL, six methods and error replies")
    module = root / "usr/libexec/fwlive-logging-status.uc"
    subprocess.run(
        ["node", HERE.parents[2] / "tests/fwlive-logging-status-package-input.test.js",
         "--recovery", t["UCODE"], "-L", os.environ["UCODE_MODULE_DIR"]],
        env={**os.environ, "FWLIVE_STATUS_PACKAGE_MODULE": str(module)}, check=True,
    )
    size_notice(root, scratch)
    unavailable = (None, False, ["wan_status_unavailable"])

    def refuse(tree, action):
        before = t["snapshot"](tree)
        reply, paths = b["call"](root, tree, action)
        assert reply == dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"), reply
        assert "/etc/init.d/firewall" not in paths and before == t["snapshot"](tree)

    # The larger allowance must never authorize the original expanding Enable.
    compact = scratch / "compact-recovery"
    b["padded"](compact, limit, 3800)
    (compact / "etc/fwlive").mkdir()
    (compact / "etc/fwlive/logging.lock").touch()
    assert projected_bytes(compact) > limit
    refuse(compact, "enable")
    print("PASS recovery mode still refuses expanding Enable")

    # Use the actual grown configuration and v2 marker from the negative
    # control, including its volatile state. No changes to the saved bytes.
    grown = scratch / "prior-install"
    assert b["status"](root, grown) == ("wide", True, [])
    reply, paths = b["call"](root, grown, "disable")
    assert reply["changed"] and paths.count("/etc/init.d/firewall") == 1
    assert b["masks"](grown, b["BASE"]) == [2, 4]
    assert not (grown / b["MARKER"]).exists()
    print("PASS explicit recovery of original normalized growth fixture")

    for size in (limit + 1, 2 * limit - 1, 2 * limit, 2 * limit + 1):
        tree = scratch / f"recover-{size}"
        t["initialize"](tree)
        assert b["call"](root, tree, "enable")[0]["changed"]
        config = tree / b["BASE"]
        raw = config.read_bytes()
        config.write_bytes(raw + b"#" + b"x" * (size - len(raw) - 2) + b"\n")
        assert config.stat().st_size == size
        refuse(tree, "enable")
        if size > 2 * limit:
            assert b["status"](root, tree) == unavailable
            refuse(tree, "disable")
        else:
            assert b["status"](root, tree) == ("wide", True, [])
            reply, paths = b["call"](root, tree, "disable")
            assert reply["changed"] and paths.count("/etc/init.d/firewall") == 1
            assert b["masks"](tree, b["BASE"]) == [2, 4] and not (tree / b["MARKER"]).exists()
        print("PASS recovery input", size)

    # Insert an operator edit after forecasting. Keep the existing baseline for retry.
    tree = scratch / "disable-race"
    t["initialize"](tree)
    assert b["call"](root, tree, "enable")[0]["changed"]
    marker = tree / b["MARKER"]
    saved = marker.read_bytes()
    config = tree / b["BASE"]
    with config.open("ab") as out:
        out.write(b"#" + b"x" * limit + b"\n")
    edited = config.read_bytes() + b"# operator edit\n"
    copy = shutil.copytree(root, scratch / "instrumented-disable")
    anchor = "if (!snapshotMatches(uci, view))"
    edit = r"require('fs').writefile('/etc/config/firewall', view.original + '# operator edit\n');"
    b["experiment"]["replace"](copy / t["WAN"][1:] / "lifecycle.uc", anchor, edit + "\n\t\t" + anchor)
    reply, paths = b["call"](copy, tree, "disable")
    assert reply["error"] == "firewall_commit_raced" and reply["changed"] is False
    assert "/etc/init.d/firewall" not in paths and config.read_bytes() == edited
    assert marker.read_bytes() == saved and not (tree / "var/run/fwlive/wan-log-reload-intent").exists()
    assert b["call"](root, tree, "disable")[0]["changed"] and not marker.exists()
    print("PASS oversized Disable preserves operator edit and baseline before retry")

    for offset in (-1, 0, 1):
        tree = scratch / f"normalize-{offset}"
        t["initialize"](tree)
        assert b["call"](root, tree, "enable")[0]["changed"]
        config = tree / b["BASE"]
        raw = config.read_text() + "config rule\noption target DROP\n" * 800 + "option pad x\n"
        config.write_text(raw)
        target = 2 * limit + offset
        config.write_text(raw[:-1] + "x" * (target - projected_bytes(tree)) + "\n")
        assert limit < config.stat().st_size < 2 * limit and projected_bytes(tree) == target
        if offset > 0:
            refuse(tree, "disable")
        else:
            assert b["call"](root, tree, "disable")[0]["changed"]
            assert config.stat().st_size == target
            assert b["status"](root, tree) == ("wide", False, ["wan_enable_size_limit"])
            refuse(tree, "enable")
        print("PASS recovery output", target)


def trial(source, scratch, integration):
    mode = "integration" if integration else "bounded"
    pair = scratch / mode
    prepare(source, pair, bounded=True, integration=integration)
    root = pair / "applications/luci-app-fwlive/root"
    # The host namespace fixture uses the source entry name.
    app = root / t["APP"][1:]
    (app / "fwlive.uc").rename(app / "entry.uc")
    for case in ("exact", "over", "growth"):
        tree = scratch / (mode + "-" + case)
        b["padded"](tree, b["LIMIT"] + (case == "over"), 3800 if case == "growth" else 0)
        config = tree / b["BASE"]
        marker = tree / b["MARKER"]
        initial = config.read_bytes()
        if case != "over":
            predicted = projected_bytes(tree)
            assert (predicted > b["LIMIT"]) == (case == "growth")
            assert config.read_bytes() == initial and not marker.exists()
        reply, paths = b["call"](root, tree, "enable")
        refused = dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable")
        if case == "over":
            assert reply == refused and "/etc/init.d/firewall" not in paths
            assert config.read_bytes() == initial and not marker.exists()
            print("PASS over-limit refusal", mode)
            continue
        assert reply == dict(ok=True, changed=True, wan_zone="wide")
        assert paths.count("/etc/init.d/firewall") == 1
        saved = config.read_bytes()
        assert len(saved) == predicted, (len(saved), predicted)
        baseline = marker.read_bytes()
        if case == "growth":
            assert b["LIMIT"] < len(saved) <= 2 * b["LIMIT"]
        status = b["status"](root, tree)
        reply, paths = b["call"](root, tree, "disable")
        if integration and case == "growth":
            # Negative control. This configuration disqualifies the uniform
            # limit from promotion even though removal can still recover.
            assert status == (None, False, ["wan_status_unavailable"])
            assert reply == refused and "/etc/init.d/firewall" not in paths
            assert config.read_bytes() == saved and marker.read_bytes() == baseline
            print("OBSERVED Disable refused after growth", len(initial), len(saved))
            shutil.copytree(tree, scratch / "prior-install")
            bare = scratch / "bare"
            helper = Path("usr/libexec/fwlive-logging.sh")
            (bare / helper.parent).mkdir(parents=True)
            shutil.copyfile(root / helper, bare / helper)
            shutil.rmtree(tree / "var/run/fwlive")
            proc, paths = t["run"](bare, tree, restore=True)
            assert proc.returncode == 0 and paths.count("/etc/init.d/firewall") == 1
        else:
            assert status == ("wide", True, [])
            assert reply == dict(ok=True, changed=True, wan_zone="wide")
            assert paths.count("/etc/init.d/firewall") == 1
        assert b["masks"](tree, b["BASE"]) == [2, 4] and not marker.exists()
        print("PASS final mask", mode, case, len(initial), len(saved))

    if integration:
        forecast(root, scratch)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="private WAN stack export")
    args = parser.parse_args()
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as directory:
        for integration in (False, True):
            trial(args.source, Path(directory), integration)
        recovery_trial(args.source, Path(directory))
