#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the complete local owner export in isolated host namespaces."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent
APP = "/usr/libexec/fwlive-poll/"
WAN = "/usr/libexec/fwlive-wan-native/"
UCODE = Path(os.environ["UCODE_BIN"]).resolve(strict=True)
UCI = Path(os.environ["FWLIVE_TEST_UCI_NATIVE"]).resolve(strict=True)
LIB = Path(os.environ["UCODE_MODULE_DIR"]).resolve(strict=True).parent
FIREWALL = """config zone 'wide'
 option name 'wan'
 list network 'wan'
 list network 'lan'
 option log '2'
config zone 'local'
 option name 'lan'
 option log '4'
"""


BASE = "etc/config/firewall"
MARKER = "etc/fwlive/wan-log-baseline-v2"
LIMIT = 256 * 1024


def call(root, tree, action):
    proc, paths = run(root, tree, "call", action + "_wan_logging")
    assert proc.returncode == 0 and not proc.stderr, (action, proc.stderr, proc.stdout)
    return json.loads(proc.stdout), paths


def initialize(tree):
    for name in (
        "etc/config",
        "etc/init.d",
        "proc/sys/net/netfilter/nf_log",
        "proc/net",
        "tmp/.uci",
        "var/run/uci",
    ):
        (tree / name).mkdir(parents=True)
    (tree / "etc/config/firewall").write_text(FIREWALL)
    (tree / "proc/sys/net/netfilter/nf_log/2").write_text("nf_log_ipv4\n")
    (tree / "proc/sys/net/netfilter/nf_log/10").write_text("nf_log_ipv6\n")
    (tree / "proc/net/if_inet6").write_text("lo\n")
    service = tree / "etc/init.d/firewall"
    service.write_text("""#!/bin/sh
[ "$#" = 1 ] && [ "$1" = reload ] || exit 90
echo reload >>/tmp/reloads
[ ! -e /tmp/fail ]
""")
    service.chmod(0o700)


def run(root, tree, *args, request=b"{}"):
    trace = tree / "exec.trace"
    # POSIX option ordering keeps --check in ARGV on glibc, as on musl.
    cmd = [
        "strace",
        "-z",
        "-f",
        "-qq",
        "-s",
        "256",
        "-e",
        "trace=execve",
        "-o",
        trace,
        "bwrap",
        "--unshare-all",
        "--die-with-parent",
        "--uid",
        "0",
        "--gid",
        "0",
        "--clearenv",
        "--setenv",
        "POSIXLY_CORRECT",
        "1",
        "--setenv",
        "PATH",
        "/usr/bin:/bin:/tools",
        "--setenv",
        "LC_ALL",
        "C",
        "--dev",
        "/dev",
        "--proc",
        "/proc",
        "--chdir",
        "/",
    ]
    for src, dest in [
        (shutil.which("awk"), "/usr/bin/awk"),
        ("/usr/bin", "/tools"),
        ("/bin/sh", "/bin/sh"),
        ("/lib", "/lib"),
        (UCODE, "/usr/bin/ucode"),
        (UCI, "/usr/bin/uci"),
        (root / "usr/libexec", "/usr/libexec"),
        (tree / "proc/sys", "/proc/sys"),
        (tree / "proc/net", "/proc/net"),
    ]:
        cmd.extend(["--ro-bind", src, dest])
    if Path("/lib64").exists():
        cmd.extend(["--ro-bind", "/lib64", "/lib64"])
    for folder in ("etc", "tmp", "var"):
        cmd.extend(["--bind", tree / folder, "/" + folder])
    # The host job builds under /tmp. Mount its compiled library path last
    # so the fixture's private /tmp does not hide libucode or its modules.
    cmd.extend(["--ro-bind", LIB, LIB])
    cmd.extend(["/usr/bin/ucode", "-S", APP + "fwlive.uc", *args])
    proc = subprocess.run(cmd, input=request, capture_output=True, timeout=20)
    launches = [line for line in trace.read_text().splitlines() if line.endswith("= 0")]
    paths = [re.search(r'execve\("([^"]+)"', line)[1] for line in launches]
    assert paths[1:2] == [UC], (paths, proc.stderr)
    return proc, paths[1:]


def growth_while_waiting(root, scratch):
    for action, limit in (("enable", LIMIT), ("disable", 2 * LIMIT)):
        for mask in ("2", "3"):
            tree = scratch / f"waiting-{action}-{mask}"
            initialize(tree)
            cfg = tree / BASE
            raw = FIREWALL.replace("log '2'", f"log '{mask}'").encode()
            cfg.write_bytes(raw)
            lock = tree / "etc/fwlive/logging.lock"
            lock.parent.mkdir()
            with ThreadPoolExecutor(max_workers=1) as pool, lock.open("w") as stream:
                fcntl.flock(stream, fcntl.LOCK_EX)
                # Snapshot before the worker can create its temporary lock probe.
                # The only expected file change is the append performed below.
                expected = snapshot(tree)
                extra = b"#" + b"x" * (limit - len(raw) - 1) + b"\n"
                expected[BASE] = raw + extra
                future = pool.submit(call, root, tree, action)
                # The private writer directory is created only after capture.
                deadline = time.monotonic() + 5
                while not (tree / "var/run/fwlive/wan-writer").exists():
                    assert time.monotonic() < deadline and not future.done(), (action, mask)
                    time.sleep(0.005)
                # Path validation can still be running before the lock attempt.
                # Append so it never sees a transient empty file. Normalization
                # drops the comment, so an output-only check would miss it.
                with cfg.open("ab") as config:
                    config.write(extra)
                assert cfg.stat().st_size == limit + 1
                fcntl.flock(stream, fcntl.LOCK_UN)
                reply, paths = future.result()
            assert reply == dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"), reply
            assert "/etc/init.d/firewall" not in paths, paths
            after = snapshot(tree)
            assert after == expected, sorted(
                name for name in after.keys() | expected.keys() if after.get(name) != expected.get(name)
            )
            print("PASS input growth after capture", action, mask)


def snapshot(tree):
    return {
        str(p.relative_to(tree)): p.read_bytes()
        for name in ("etc", "tmp", "var")
        for p in (tree / name).rglob("*")
        if p.is_file()
    }


UC = "/usr/bin/ucode"
SCHEMA = {
    "rules": {},
    "poll": {"addresses": []},
    "resolve": {"addresses": []},
    "logging_status": {},
    "enable_wan_logging": {},
    "disable_wan_logging": {},
}


def discovery(root, tree):
    initial = snapshot(tree)
    for args, status, body in [
        (["list"], 0, SCHEMA),
        (["call", "__selftest"], 1, {"error": "Method not found"}),
        (["call", "enable_wan_logging", "disable"], 1, None),
        (["call"], 1, None),
    ]:
        proc, paths = run(root, tree, *args)
        assert paths == [UC] and not proc.stderr, (args, paths, proc.stderr)
        assert proc.returncode == status, args
        assert (json.loads(proc.stdout) if proc.stdout else None) == body, args
    assert snapshot(tree) == initial


def masks(tree, path):
    return [int(x) for x in re.findall(r"option\s+log\s+'(\d+)'", (tree / path).read_text())]


def read_status(root, tree):
    proc, _ = run(root, tree, "call", "logging_status")
    assert proc.returncode == 0 and not proc.stderr
    return json.loads(proc.stdout)


def status_fields(reply):
    return reply["wan_zone"], reply["wan_log"], reply["blockers"]


def status(root, tree):
    return status_fields(read_status(root, tree))


def padded(tree, size, count=0, enabled=False):
    initialize(tree)
    config = tree / BASE
    text = FIREWALL.replace("log '2'", "log '3'") if enabled else FIREWALL
    text += "config rule\noption src wan\noption target DROP\noption proto tcp\n" * count
    config.write_text(text + "#" + "x" * (size - len(text) - 2) + "\n")
    assert config.stat().st_size == size


def projected_bytes(tree):
    # Host comparison only. Ask libuci for the normalized file before a
    # write. Account for any new mask separately in the boundary cases.
    # Do not let the CLI consult host overrides or pending changes.
    command = [
        "bwrap", "--unshare-all", "--die-with-parent", "--clearenv",
        "--ro-bind", "/lib", "/lib",
        "--ro-bind", UCI, "/bin/uci", "--ro-bind", tree / "etc", "/etc",
        "--tmpfs", "/tmp", "--dir", "/tmp/.uci", "--dir", "/var/run/uci",
        "--ro-bind", LIB, LIB,
    ]
    if Path("/lib64").exists():
        command.extend(["--ro-bind", "/lib64", "/lib64"])
    command.extend(["/bin/uci", "-N", "export", "firewall"])
    output = subprocess.check_output(command, timeout=10)
    header = b"package firewall\n"
    assert output.startswith(header)
    return len(output) - len(header)


def replace(path, anchor, replacement):
    source = path.read_text()
    assert source.count(anchor) == 1, (path, anchor)
    path.write_text(source.replace(anchor, replacement))


def before_disable_commit(root, scratch, cases):
    # A published plan can still describe an on-mask. Only a saved off-mask
    # qualifies for the unconfirmed Disable notice.
    instrumented = shutil.copytree(root, scratch / "before-commit")
    anchor = "saveReloadIntent(state, plan);"
    replace(instrumented / WAN[1:] / "lifecycle.uc", anchor, anchor + " exit(1);")
    tree = scratch / "on-mask"
    initialize(tree)
    assert call(root, tree, "enable")[0]["changed"]
    saved = (tree / BASE).read_bytes()
    reply, paths = call(instrumented, tree, "disable")
    assert reply["error"] == "wan_logging_outcome_unknown" and "/etc/init.d/firewall" not in paths
    assert (tree / BASE).read_bytes() == saved
    plan = json.loads((tree / "var/run/fwlive/wan-log-reload-intent").read_bytes())
    assert (plan["previous"], plan["target"]) == ("3", "2")
    before = snapshot(tree)
    proc, _ = run(root, tree, "call", "logging_status")
    status = json.loads(proc.stdout)
    assert status["wan_log"] is True and status["blockers"] == []
    assert before == snapshot(tree)
    cases.append(("before-disable-commit", status, "disable"))
    # A current stop needs its original V2 even while the saved mask is on.
    # After generation advances, a fresh Disable can proceed without it.
    missing = shutil.copytree(tree, scratch / "on-mask-missing-backup")
    (missing / MARKER).unlink()
    before = snapshot(missing)
    blocked = read_status(root, missing)
    assert snapshot(missing) == before
    reply, paths = call(root, missing, "disable")
    assert reply["error"] == "wan_zone_identity_changed", reply
    assert "/etc/init.d/firewall" not in paths and snapshot(missing) == before
    assert blocked["wan_log"] is True and blocked["blockers"] == ["wan_backup_review"], blocked
    generation = missing / "var/run/fwlive/wan-log-generation"
    generation.write_text(f"{plan['generation'] + 1}\n")
    before = snapshot(missing)
    assert status_fields(read_status(root, missing)) == ("wide", True, [])
    assert snapshot(missing) == before
    reply, paths = call(root, missing, "disable")
    assert reply["changed"] and paths.count("/etc/init.d/firewall") == 1, reply

    assert call(root, tree, "disable")[0]["changed"]


def pending_cases(root, scratch, cases, rollback):
    instrumented = shutil.copytree(root, scratch / "interrupted-stop")
    if rollback:
        anchor = "saveReloadIntent(state, rollback);"
        fault = anchor + "\n\texit(1);"
    else:
        anchor = "const succeeded = reload() === true;"
        fault = "exit(1);\n\t\t" + anchor
    replace(instrumented / WAN[1:] / "lifecycle.uc", anchor, fault)
    tree = scratch / "pending-stop"
    initialize(tree)
    assert call(root, tree, "enable")[0]["changed"]
    config = tree / BASE
    with config.open("ab") as out:
        out.write(b"config rule\noption pad " + b"x" * LIMIT + b"\n")
    if rollback:
        (tree / "tmp/fail").touch()
    reply, paths = call(instrumented, tree, "disable")
    assert reply["error"] == "wan_logging_outcome_unknown", reply
    assert paths.count("/etc/init.d/firewall") == int(rollback)
    (tree / "tmp/fail").unlink(missing_ok=True)
    assert LIMIT < config.stat().st_size < 2 * LIMIT
    assert masks(tree, BASE) == [2, 4]
    before = snapshot(tree)
    proc, _ = run(root, tree, "call", "logging_status")
    result = json.loads(proc.stdout)
    assert result["blockers"] == ["wan_disable_unconfirmed", "wan_enable_size_limit"], result
    assert not result["wan_log"] and before == snapshot(tree)
    cases.append(("pending-rollback" if rollback else "pending", result, "retry"))
    intent = tree / "var/run/fwlive/wan-log-reload-intent"
    generation = tree / "var/run/fwlive/wan-log-generation"
    plan = json.loads(intent.read_bytes())
    assert (plan["previous"], plan["target"]) == (("2", "3") if rollback else ("3", "2"))
    marker = tree / MARKER
    original = marker.read_bytes()
    marker.unlink()
    assert status(root, tree)[2][0] == "wan_backup_review"
    marker.write_bytes(original)
    retry = shutil.copytree(root, scratch / "interrupted-retry")
    anchor = "saveReloadIntent(state, plan);"
    replace(retry / WAN[1:] / "lifecycle.uc", anchor, "exit(1); " + anchor)
    pending = intent.read_bytes()
    reply, paths = call(retry, tree, "disable")
    assert reply["changed"] is None and "/etc/init.d/firewall" not in paths
    assert int(generation.read_bytes()) == plan["generation"] + 1 and intent.read_bytes() == pending
    before = snapshot(tree)
    assert status(root, tree)[2][0] == "wan_disable_unconfirmed"
    assert before == snapshot(tree)
    for path, edit in ((generation, b"0\n"), (intent, b"bad\n"),
                       (config, config.read_bytes().replace(b"option name 'wan'", b"option name 'wan2'"))):
        saved = path.read_bytes()
        assert edit != saved
        path.write_bytes(edit)
        assert "wan_disable_unconfirmed" not in status(root, tree)[2]
        path.write_bytes(saved)
    saved = config.read_bytes()
    reply, paths = call(root, tree, "disable")
    assert reply["ok"] and not reply["changed"] and paths.count("/etc/init.d/firewall") == 1, reply
    assert not intent.exists() and not (tree / MARKER).exists() and config.read_bytes() == saved
    assert status(root, tree) == ("wide", False, ["wan_enable_size_limit"])
    print("PASS interrupted oversized stop, stale evidence and explicit retry")


def compensation_growth(root, scratch):
    instrumented = shutil.copytree(root, scratch / "growth-reload")
    anchor = "const succeeded = reload() === true;"
    edit = """const fs = require('fs');
		const path = '/etc/config/firewall';
		fs.writefile(path, fs.readfile(path) + fs.readfile('/tmp/append'));
		"""
    replace(instrumented / WAN[1:] / "lifecycle.uc", anchor, edit + anchor)
    for over in (0, 1):
        tree = scratch / f"rollback-size-{over}"
        initialize(tree)
        assert call(root, tree, "enable")[0]["changed"]
        config = tree / BASE
        saved = config.read_bytes()
        raw = b"config rule\noption pad "
        # A compact appended section expands on normalization.
        config.write_bytes(saved + raw + b"x\n")
        fill = 2 * LIMIT + over - projected_bytes(tree) + 1
        extra = raw + b"x" * fill + b"\n"
        config.write_bytes(saved)
        (tree / "tmp/append").write_bytes(extra)
        (tree / "tmp/fail").touch()
        reply, paths = call(instrumented, tree, "disable")
        assert reply["error"] == "firewall_reload_failed" and paths.count("/etc/init.d/firewall") == 1
        assert (tree / MARKER).exists()
        if over:
            assert reply["changed"] is None, reply
            assert config.read_bytes() == saved.replace(b"log '3'", b"log '2'") + extra
            assert status(root, tree)[2][0] == "wan_disable_unconfirmed"
            (tree / "tmp/fail").unlink()
            retry, _ = call(root, tree, "disable")
            assert retry["ok"] and not retry["changed"] and not (tree / MARKER).exists()
        else:
            assert reply["changed"] is False and masks(tree, BASE) == [3, 4], reply
            assert config.stat().st_size == 2 * LIMIT
        print("PASS compensation with unrelated growth", 2 * LIMIT + over)


def run_view_test(root, scratch, name, data):
    view = scratch / Path(name).stem
    shutil.copytree(root.parent / "htdocs", view / "openwrt-feed/luci-app-fwlive/htdocs")
    shutil.copytree(HERE.parents[2] / "tests/lib", view / "tests/lib")
    script = view / "tests" / name
    shutil.copyfile(HERE / script.name, script)
    subprocess.run(["node", script], input=json.dumps(data), text=True, check=True)


def size_notice(root, scratch):
    limit = LIMIT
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
        padded(tree, size, enabled=active)
        if staged:
            (tree / "tmp/.uci/firewall").write_text(staged)
        proc, _ = run(root, tree, "call", "logging_status")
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
        padded(tree, size)
        copy = shutil.copytree(root, scratch / f"instrumented-status-{size}")
        worker = copy / "usr/libexec/fwlive-logging-status-worker.uc"
        anchor = r"let reply = sprintf('%J\n', result);"
        edit = f"require('fs').writefile('/tmp/.uci/firewall', {json.dumps(delta)});"
        replace(worker, anchor, anchor + "\n" + edit)
        assert status(copy, tree) == (None, False, ["wan_status_unavailable"])
        assert (tree / "tmp/.uci/firewall").read_text() == delta
        print("PASS status invalidated by staged edit", size)
    before_disable_commit(root, scratch, cases)
    for rollback in (False, True):
        pending_cases(root, scratch / f"stop-{rollback}", cases, rollback)
    growth_while_waiting(root, scratch)
    compensation_growth(root, scratch)
    run_view_test(root, scratch, "test-size-notice.js", cases)


def dispatcher_replies(root, scratch):
    # Replace only the child. Exercise the actual pipe validator and RPC
    # mapping, including a missing module before launch and missing output after.
    copy = shutil.copytree(root, scratch / "reply-root")
    tree = scratch / "replies"
    initialize(tree)
    child = copy / WAN[1:] / "reload-owner.uc"
    child.unlink()
    refused = dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable")
    unknown = dict(ok=False, changed=None, wan_zone=None, error="wan_logging_outcome_unknown")
    success = dict(ok=True, changed=True, wan_zone="wide")
    mismatch = dict(ok=False, changed=False, wan_zone="wide", error="baseline_identity_mismatch")
    result, paths = call(copy, tree, "enable")
    assert result == refused and paths == [UC]
    for frame, expected in (
        ({"kind": "reply", "body": success}, success),
        ({"kind": "reply", "body": mismatch}, mismatch),
        ({"kind": "delegate", "reason": "preflight"}, refused),
        ({"kind": "delegate", "reason": "binding"}, {**refused, "error": "wan_zone_identity_changed"}),
        ({"kind": "failure", "phase": "request"}, refused),
        ({"kind": "failure", "phase": "capture"}, refused),
        ({"kind": "failure", "phase": "transaction", "zone": "wide"}, {**unknown, "wan_zone": "wide"}),
        ({"kind": "reply", "body": {"ok": True}}, unknown),
        ({"kind": "other"}, unknown),
        (None, unknown),
    ):
        child.write_text("exit(0);" if frame is None else "printf('%J\\t', " + json.dumps(frame) + ");")
        for action in ("enable", "disable"):
            result, paths = call(copy, tree, action)
            want = unknown if expected == mismatch and action == "disable" else expected
            assert result == want and paths.count(UC) == 2, (frame, result, paths)
    print("PASS dispatcher reply mapping and single worker launch")


def archived_binding(root, scratch, source, before_publish, before_reload):
    # A's marker survived an interrupted stop on B. Select C, then archive A.
    tree = shutil.copytree(source, scratch / "archived")
    config, marker = tree / BASE, tree / MARKER
    archive_path = "etc/archived-original"
    intent_path = "var/run/fwlive/wan-log-reload-intent"
    archive, intent = tree / archive_path, tree / intent_path
    generation = tree / "var/run/fwlive/wan-log-generation"
    saved, pending = marker.read_bytes(), intent.read_bytes()
    second = FIREWALL.replace("list network 'lan'", "").replace("log '2'", "log '7'")
    current = second.replace("list network 'wan'", "list network 'wan'\n list network 'wan6'")
    config.write_text(current)

    def refused(changed=False):
        before = snapshot(tree)
        reply, paths = call(root, tree, "disable")
        assert not reply["ok"] and reply["changed"] is changed, reply
        assert "/etc/init.d/firewall" not in paths and snapshot(tree) == before

    refused()
    marker.rename(archive)
    assert status(root, tree) == ("wide", True, [])
    # An index change or an unrelated option does not prove a new binding.
    for edit in (second.replace("log '7'", "log '9'"),
                 "config rule\n" + second, second.replace("name 'wan'", "name 'wan'\n option input 'DROP'"),
                 current.replace("log '7'", "log '6'")):
        config.write_text(edit)
        refused()
    config.write_text(current)
    for name, changed in (("tmp/.uci/firewall", False), ("var/run/fwlive/wan-writer/firewall", None)):
        delta = tree / name
        delta.write_text("firewall.wide.log='6'\n")
        refused(changed)
        delta.unlink()
    start = generation.read_bytes()
    generation.write_text(f"{int(start) - 1}\n")
    refused()
    generation.write_bytes(start)
    intent.write_bytes(pending.replace(b'"baseline": null', b'"baseline": "6"'))
    assert json.loads(intent.read_bytes())["baseline"] == "6"
    refused()
    # A manually reformatted identity cannot establish a different binding.
    edited = pending.replace(b'"identity": "{ ', b'"identity": "{  ')
    old_zone, edited_zone = (json.loads(plan)["identity"] for plan in (pending, edited))
    assert edited_zone != old_zone and json.loads(edited_zone) == json.loads(old_zone)
    intent.write_bytes(edited)
    refused()
    intent.write_bytes(pending)

    race = shutil.copytree(root, scratch / "archive-race")
    anchor = "const result = transact(action, capture.expected);"
    edit = current.replace("name 'wan'", "name 'wan'\n option input 'DROP'")
    inject = "require('fs').writefile('/etc/config/firewall', " + json.dumps(edit) + ");"
    replace(race / WAN[1:] / "native-owner.uc", anchor, inject + anchor)
    before = snapshot(tree)
    reply, paths = call(race, tree, "disable")
    assert reply["error"] == "wan_zone_identity_changed" and "/etc/init.d/firewall" not in paths, reply
    assert snapshot(tree) == {**before, BASE: edit.encode()}
    config.write_text(current)

    fresh = shutil.copytree(tree, scratch / "archived-success")
    reply, paths = call(root, fresh, "disable")
    assert reply == dict(ok=True, changed=True, wan_zone="wide"), reply
    assert paths.count("/etc/init.d/firewall") == 1 and masks(fresh, BASE) == [6, 4]
    assert not (fresh / intent_path).exists() and not (fresh / MARKER).exists()
    assert (fresh / archive_path).read_bytes() == saved

    # Failure compensates only C, and an explicit retry can then stop C.
    failed = shutil.copytree(tree, scratch / "archived-failure")
    (failed / "tmp/fail").touch()
    reply, paths = call(root, failed, "disable")
    assert reply["error"] == "firewall_reload_failed" and reply["changed"] is False, reply
    assert paths.count("/etc/init.d/firewall") == 1 and masks(failed, BASE) == [7, 4]
    (failed / "tmp/fail").unlink()
    reply, paths = call(root, failed, "disable")
    assert reply["ok"] and reply["changed"] and paths.count("/etc/init.d/firewall") == 1
    assert masks(failed, BASE) == [6, 4] and (failed / archive_path).read_bytes() == saved
    assert not (failed / intent_path).exists() and not (failed / MARKER).exists()

    # A fresh stop publishes over B atomically, even after a generation gap.
    for _ in range(2):
        start = int(generation.read_bytes())
        reply, paths = call(before_publish, tree, "disable")
        assert reply["changed"] is None and "/etc/init.d/firewall" not in paths, reply
        assert int(generation.read_bytes()) == start + 1 and intent.read_bytes() == pending
        assert config.read_text() == current and archive.read_bytes() == saved
    config.write_text(current.replace("log '7'", "log '6'"))
    refused()
    config.write_text(current)
    trace = {"enabled": read_status(root, tree)}
    assert status_fields(trace["enabled"]) == ("wide", True, [])
    reply, paths = call(before_reload, tree, "disable")
    trace["interrupted"] = reply
    assert reply["error"] == "wan_logging_outcome_unknown", reply
    assert reply["changed"] is None and "/etc/init.d/firewall" not in paths, reply
    assert masks(tree, BASE) == [6, 4]
    stopped = config.read_bytes()
    trace["pending"] = read_status(root, tree)
    assert status_fields(trace["pending"]) == ("wide", False, ["wan_disable_unconfirmed"])
    # C's stop now owns the intent. Even without a V2 file, an interrupted
    # reload-only retry must leave Retry Disable visible for this exact WAN.
    third = intent.read_bytes()
    assert third != pending and json.loads(third)["baseline"] is None
    for _ in range(2):
        start = int(generation.read_bytes())
        reply, paths = call(before_publish, tree, "disable")
        assert reply["changed"] is None and "/etc/init.d/firewall" not in paths, reply
        assert int(generation.read_bytes()) == start + 1 and intent.read_bytes() == third
        before = snapshot(tree)
        actual = status(root, tree)
        assert actual == ("wide", False, ["wan_disable_unconfirmed"]), actual
        assert snapshot(tree) == before
    legacy = tree / "etc/fwlive/wan-log-baseline"
    legacy.write_text("2\n")
    assert "wan_disable_unconfirmed" not in status(root, tree)[2]
    legacy.unlink()
    saved_generation = generation.read_bytes()
    generation.write_text(f"{json.loads(third)['generation'] - 1}\n")
    assert "wan_disable_unconfirmed" not in status(root, tree)[2]
    generation.write_bytes(saved_generation)
    assert status(root, tree) == ("wide", False, ["wan_disable_unconfirmed"])
    reply, paths = call(root, tree, "disable")
    assert reply == dict(ok=True, changed=False, wan_zone="wide") and paths.count("/etc/init.d/firewall") == 1
    assert config.read_bytes() == stopped
    assert not intent.exists() and not marker.exists() and archive.read_bytes() == saved
    trace.update(retry=reply, confirmed=read_status(root, tree))
    assert status_fields(trace["confirmed"]) == ("wide", False, [])
    run_view_test(root, scratch, "test-disable-recovery.js", trace)
    print("PASS fresh Disable on a new WAN after archiving, interruption and rollback")


def changed_binding(root, scratch):
    # Use the real writer to create the original V2 marker. A replacement
    # starts with a different mask so copying the saved value is observable.
    for label, old, new in (
        ("network", "list network 'lan'", ""),
        ("device", "option name 'wan'", "option name 'wan'\n option device 'eth9'"),
        ("name", "option name 'wan'", "option name 'uplink'"),
        ("section", "config zone 'wide'", "config zone 'uplink'"),
        ("unrelated", "option name 'lan'", "option name 'guest'"),
        ("other-field", "option name 'wan'", "option name 'wan'\n option input 'DROP'"),
    ):
        tree = scratch / f"binding-{label}"
        initialize(tree)
        assert call(root, tree, "enable")[0]["changed"]
        config, marker = tree / BASE, tree / MARKER
        original, saved = config.read_bytes(), marker.read_bytes()
        assert original.count(old.encode()) == 1
        config.write_text(FIREWALL.replace(old, new).replace("log '2'", "log '7'"))
        zone = "uplink" if label == "section" else "wide"
        assert status(root, tree) == (zone, True, [])
        result, paths = call(root, tree, "disable")
        assert result == dict(ok=True, changed=True, wan_zone=zone), (label, result)
        assert paths.count("/etc/init.d/firewall") == 1 and masks(tree, BASE) == [6, 4]
        assert status(root, tree) == (zone, False, [])
        if label in ("unrelated", "other-field"):
            assert not marker.exists()
            continue
        assert marker.read_bytes() == saved
        before = snapshot(tree)
        result, paths = call(root, tree, "enable")
        assert result == dict(ok=False, changed=False, wan_zone=zone, error="baseline_identity_mismatch"), result
        assert "/etc/init.d/firewall" not in paths and snapshot(tree) == before
        # Only the original binding may retire the marker.
        config.write_bytes(original)
        assert call(root, tree, "disable")[0]["changed"] and not marker.exists()
        assert masks(tree, BASE) == [2, 4]
    print("PASS changed WAN binding, explicit stop, Enable refusal and matching cleanup")

    tree = scratch / "retained-retry"
    initialize(tree)
    assert call(root, tree, "enable")[0]["changed"]
    config, marker = tree / BASE, tree / MARKER
    saved = marker.read_bytes()
    config.write_text(FIREWALL.replace("list network 'lan'", "").replace("log '2'", "log '7'"))
    result, paths = call(root, tree, "enable")
    assert result == dict(ok=True, changed=False, wan_zone="wide"), result
    assert "/etc/init.d/firewall" not in paths and marker.read_bytes() == saved
    fail = tree / "tmp/fail"
    fail.touch()
    result, paths = call(root, tree, "disable")
    assert result["error"] == "firewall_reload_failed" and result["changed"] is False, result
    assert masks(tree, BASE) == [7, 4] and marker.read_bytes() == saved
    fail.unlink()
    # An already-on Enable must not advance past the compensated Disable's
    # pending reload. The next explicit Disable still needs to match it.
    before = snapshot(tree)
    result, paths = call(root, tree, "enable")
    assert result == dict(ok=False, changed=False, wan_zone="wide", error="rollback_tracking_failed"), result
    assert "/etc/init.d/firewall" not in paths and snapshot(tree) == before
    result, paths = call(root, tree, "disable")
    assert result["changed"] and paths.count("/etc/init.d/firewall") == 1
    assert masks(tree, BASE) == [6, 4] and marker.read_bytes() == saved
    print("PASS changed WAN binding rollback and explicit retry")

    # Stop after UCI commit and before reload. A retry for another binding
    # must leave the old intent alone. Only a matching retry may reload it.
    interrupted = shutil.copytree(root, scratch / "retained-interrupted")
    anchor = "const succeeded = reload() === true;"
    replace(interrupted / WAN[1:] / "lifecycle.uc", anchor, "exit(1); " + anchor)
    config.write_text(FIREWALL.replace("list network 'lan'", "").replace("log '2'", "log '7'"))
    result, paths = call(interrupted, tree, "disable")
    assert result["changed"] is None and "/etc/init.d/firewall" not in paths
    assert status(root, tree) == ("wide", False, ["wan_disable_unconfirmed"])
    # Kill two explicit retries after generation advances but before the new
    # intent is published. The old intent still describes an unconfirmed stop.
    retry = shutil.copytree(root, scratch / "retained-retry-interrupted")
    anchor = "saveReloadIntent(state, plan);"
    replace(retry / WAN[1:] / "lifecycle.uc", anchor, "exit(1); " + anchor)
    archived_binding(root, scratch, tree, retry, interrupted)
    intent = tree / "var/run/fwlive/wan-log-reload-intent"
    generation = tree / "var/run/fwlive/wan-log-generation"
    pending = intent.read_bytes()
    for _ in range(2):
        start = int(generation.read_bytes())
        result, paths = call(retry, tree, "disable")
        assert result["changed"] is None and "/etc/init.d/firewall" not in paths, result
        assert int(generation.read_bytes()) == start + 1 and intent.read_bytes() == pending
        before = snapshot(tree)
        assert status(root, tree) == ("wide", False, ["wan_disable_unconfirmed"])
        assert snapshot(tree) == before and marker.read_bytes() == saved
    # Even a delta that looks like the old write is no longer owned.
    staging = tree / "var/run/fwlive/wan-writer/firewall"
    staging.write_text("firewall.wide.log='6'\n")
    before = snapshot(tree)
    result, paths = call(root, tree, "disable")
    assert not result["ok"] and "/etc/init.d/firewall" not in paths and snapshot(tree) == before
    staging.unlink()
    previous = config.read_text()
    for edit in (previous.replace("name 'wan'", "name 'other'"), previous.replace("log '6'", "log '2'")):
        assert edit != previous
        config.write_text(edit)
        before = snapshot(tree)
        assert "wan_disable_unconfirmed" not in status(root, tree)[2]
        result, paths = call(root, tree, "disable")
        assert not result["ok"] and "/etc/init.d/firewall" not in paths and snapshot(tree) == before
        config.write_text(previous)
    result, paths = call(root, tree, "disable")
    assert result == dict(ok=True, changed=False, wan_zone="wide") and paths.count("/etc/init.d/firewall") == 1
    assert not intent.exists() and config.read_text() == previous
    assert marker.read_bytes() == saved and status(root, tree) == ("wide", False, [])

    # Replace the marker with identical bytes between capture and the lock.
    race = shutil.copytree(root, scratch / "retained-race")
    anchor = "const result = transact(action, capture.expected);"
    edit = """const fs = require('fs'), path = '/etc/fwlive/wan-log-baseline-v2';
		fs.writefile(path + '.new', fs.readfile(path));
		fs.rename(path + '.new', path);"""
    replace(race / WAN[1:] / "native-owner.uc", anchor, edit + anchor)
    config.write_text(FIREWALL.replace("list network 'lan'", "").replace("log '2'", "log '7'"))
    before = snapshot(tree)
    result, paths = call(race, tree, "disable")
    assert result["error"] == "rollback_tracking_failed" and result["changed"] is False, result
    assert "/etc/init.d/firewall" not in paths and snapshot(tree) == before
    print("PASS interrupted stop, changed selection and replacement marker")

    for label in ("malformed", "unreadable", "ambiguous", "staged"):
        tree = scratch / f"binding-{label}"
        initialize(tree)
        assert call(root, tree, "enable")[0]["changed"]
        config, marker = tree / BASE, tree / MARKER
        config.write_text(FIREWALL.replace("list network 'lan'", "").replace("log '2'", "log '3'"))
        if label == "malformed":
            marker.write_bytes(marker.read_bytes()[:-2] + b"bad\n")
        elif label == "unreadable":
            marker.chmod(0o644)
        elif label == "ambiguous":
            config.write_text(config.read_text().replace("name 'lan'", "name 'wan'"))
        else:
            (tree / "tmp/.uci/firewall").write_text("firewall.local.log='6'\n")
        for action in ("enable", "disable"):
            before = snapshot(tree)
            result, paths = call(root, tree, action)
            assert not result["ok"] and result["changed"] is False, (label, result)
            assert result["error"] != "baseline_identity_mismatch"
            assert "/etc/init.d/firewall" not in paths and snapshot(tree) == before
    print("PASS malformed or inaccessible marker, ambiguous WAN and pending edits")


def recovery_trial(scratch, exported):
    pair = scratch / "owner"
    # Fault injection is confined to temporary copies.
    assert (exported / "LOCAL-ONLY").read_text().startswith("Local build fixture only.")
    assert not any(path.is_symlink() for path in exported.rglob("*"))
    package = Path("applications/luci-app-fwlive")
    module_root = package / "root/usr/libexec"
    owned = HERE.parents[2] / "native" / package.name / "root/usr/libexec"
    for path in owned.rglob("*"):
        if path.is_file():
            target = exported / module_root / path.relative_to(owned)
            assert target.read_bytes() == path.read_bytes(), target
    for name in ("preflight-entry.uc", "preflight.uc"):
        assert not (exported / module_root / "fwlive-wan-native" / name).exists()
    subprocess.run(["node", HERE / "test-wait-notice.cjs", exported], check=True)
    shutil.copytree(exported, pair)
    print("PASS package sources match exported WAN modules")
    root = pair / "applications/luci-app-fwlive/root"
    limit = LIMIT
    discovery_tree = scratch / "discovery"
    initialize(discovery_tree)
    discovery(root, discovery_tree)
    dispatcher_replies(root, scratch)
    changed_binding(root, scratch)
    tree = scratch / "legacy-stop"
    initialize(tree)
    (tree / BASE).write_text(FIREWALL.replace("log '2'", "log '3'"))
    legacy = tree / "etc/fwlive/wan-log-baseline"
    legacy.parent.mkdir()
    legacy.write_text("002\n")
    (tree / "tmp/fail").touch()
    assert call(root, tree, "disable")[0]["error"] == "firewall_reload_failed"
    (tree / "tmp/fail").unlink()
    before = snapshot(tree)
    assert status(root, tree) == ("wide", True, ["wan_legacy_recovery"])
    reply, paths = call(root, tree, "disable")
    assert not reply["ok"] and "/etc/init.d/firewall" not in paths
    assert snapshot(tree) == before and legacy.read_text() == "002\n"
    legacy.write_text("bad\n")
    before = snapshot(tree)
    assert status(root, tree) == ("wide", True, ["wan_backup_review"])
    assert snapshot(tree) == before
    print("PASS six methods and error replies")
    module = root / "usr/libexec/fwlive-logging-status.uc"
    subprocess.run(
        ["node", HERE.parents[2] / "tests/fwlive-logging-status-package-input.test.js",
         "--owner", UCODE, "-L", os.environ["UCODE_MODULE_DIR"]],
        env={**os.environ, "FWLIVE_STATUS_PACKAGE_MODULE": str(module)}, check=True,
    )
    size_notice(root, scratch)
    unavailable = (None, False, ["wan_status_unavailable"])

    def refuse(tree, action, package_root=root):
        before = snapshot(tree)
        reply, paths = call(package_root, tree, action)
        assert reply == dict(ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"), reply
        assert "/etc/init.d/firewall" not in paths and before == snapshot(tree)

    # A stale feed policy must not turn off the owner forecast.
    mixed = shutil.copytree(root, scratch / "wrong-policy")
    policy = "wan-policy.uc"
    shutil.copyfile(HERE.parents[2] / "openwrt-feed/luci-app-fwlive/current/wan" / policy,
                    mixed / WAN[1:] / policy)
    tree = scratch / "mixed-policy"
    initialize(tree)
    refuse(tree, "enable", mixed)
    assert call(root, tree, "enable")[0]["changed"]
    refuse(tree, "disable", mixed)
    print("PASS mixed policy refuses both actions before any write or reload")

    # The larger allowance must never authorize the original expanding Enable.
    compact = scratch / "compact-recovery"
    padded(compact, limit, 3800)
    (compact / "etc/fwlive").mkdir()
    (compact / "etc/fwlive/logging.lock").touch()
    assert projected_bytes(compact) > limit
    refuse(compact, "enable")
    print("PASS recovery mode still refuses expanding Enable")

    # The public launcher can grow a compact configuration on commit.
    # Seed the real marker with Enable, then retain an oversized rule set.
    grown = scratch / "prior-install"
    initialize(grown)
    assert call(root, grown, "enable")[0]["changed"]
    with (grown / BASE).open("ab") as config:
        config.write(b"config rule\noption pad " + b"x" * limit + b"\n")
    assert status(root, grown) == ("wide", True, [])
    reply, paths = call(root, grown, "disable")
    assert reply["changed"] and paths.count("/etc/init.d/firewall") == 1
    assert masks(grown, BASE) == [2, 4]
    assert not (grown / MARKER).exists()
    print("PASS explicit recovery after growth")

    for size in (limit + 1, 2 * limit - 1, 2 * limit, 2 * limit + 1):
        tree = scratch / f"recover-{size}"
        initialize(tree)
        assert call(root, tree, "enable")[0]["changed"]
        config = tree / BASE
        raw = config.read_bytes()
        config.write_bytes(raw + b"#" + b"x" * (size - len(raw) - 2) + b"\n")
        assert config.stat().st_size == size
        refuse(tree, "enable")
        if size > 2 * limit:
            assert status(root, tree) == unavailable
            refuse(tree, "disable")
        else:
            assert status(root, tree) == ("wide", True, [])
            reply, paths = call(root, tree, "disable")
            assert reply["changed"] and paths.count("/etc/init.d/firewall") == 1
            assert masks(tree, BASE) == [2, 4] and not (tree / MARKER).exists()
        print("PASS recovery input", size)

    # Insert an operator edit after forecasting. Keep the existing baseline for retry.
    tree = scratch / "disable-race"
    initialize(tree)
    assert call(root, tree, "enable")[0]["changed"]
    marker = tree / MARKER
    saved = marker.read_bytes()
    config = tree / BASE
    with config.open("ab") as out:
        out.write(b"#" + b"x" * limit + b"\n")
    edited = config.read_bytes() + b"# operator edit\n"
    copy = shutil.copytree(root, scratch / "instrumented-disable")
    anchor = "if (!snapshotMatches(uci, view))"
    edit = r"require('fs').writefile('/etc/config/firewall', view.original + '# operator edit\n');"
    replace(copy / WAN[1:] / "lifecycle.uc", anchor, edit + "\n\t\t" + anchor)
    reply, paths = call(copy, tree, "disable")
    assert reply["error"] == "firewall_commit_raced" and reply["changed"] is False
    assert "/etc/init.d/firewall" not in paths and config.read_bytes() == edited
    assert marker.read_bytes() == saved and not (tree / "var/run/fwlive/wan-log-reload-intent").exists()
    assert call(root, tree, "disable")[0]["changed"] and not marker.exists()
    print("PASS oversized Disable preserves operator edit and baseline before retry")

    for offset in (-1, 0, 1):
        tree = scratch / f"normalize-{offset}"
        initialize(tree)
        assert call(root, tree, "enable")[0]["changed"]
        config = tree / BASE
        raw = config.read_text() + "config rule\noption target DROP\n" * 800 + "option pad x\n"
        config.write_text(raw)
        target = 2 * limit + offset
        config.write_text(raw[:-1] + "x" * (target - projected_bytes(tree)) + "\n")
        assert limit < config.stat().st_size < 2 * limit and projected_bytes(tree) == target
        if offset > 0:
            refuse(tree, "disable")
        else:
            assert call(root, tree, "disable")[0]["changed"]
            assert config.stat().st_size == target
            assert status(root, tree) == ("wide", False, ["wan_enable_size_limit"])
            refuse(tree, "enable")
        print("PASS recovery output", target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path, help="local --wan-owner export")
    args = parser.parse_args()
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as directory:
        recovery_trial(Path(directory), args.export.resolve(strict=True))
