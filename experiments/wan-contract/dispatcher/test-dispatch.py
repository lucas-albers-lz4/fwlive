#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare two C1 layouts in separate Linux user, mount and network namespaces."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from candidate import install_candidate

HERE = Path(__file__).resolve().parent
C1 = HERE.parents[1] / "ucode-rpcd/c1"
PKG = HERE.parents[2] / "openwrt-feed/luci-app-fwlive"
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


def check_sources():
    def outside_toggle(path):
        before, rest = path.read_text().split("function toggle(action) {")
        return before, rest.split("\n}", 1)[1]

    assert outside_toggle(C1 / "dispatcher.uc") == outside_toggle(HERE / "dispatcher.uc")
    # The only preflight difference allowed is the in-process size decision.
    stock = (PKG / "current/wan/preflight.uc").read_text()
    direct = (HERE.parent / "direct-preflight.uc").read_text()
    assert (
        direct.replace("import { fitsDirect } from './owner-binding.uc';\n", "").replace(
            "!fitsDirect(identity, expected)", "length(sprintf('%J', identity)) >= 16384"
        )
        == stock
    )
    original = (PKG / "current/wan/toggle.sh").read_text()
    compat = (HERE / "wan-compat.sh").read_text()
    start = original.index("\twan_log_capture_toggle ")
    assert original[start : original.index("\tif ! selection=", start)] in compat
    end = original.index("\tif ! firewall_reply=", start)
    assert original[end : original.index("\n\tif reply=", end)] in compat


def prepare(root, candidate):
    shutil.copytree(PKG / "root", root)
    subprocess.run(["sh", "current/prepare.sh", root], cwd=PKG, check=True)
    app = root / APP[1:]
    for name in ("entry.uc", "policy.uc", "admission.uc"):
        shutil.copyfile(C1 / name, app / name)
    for name in ("dispatcher.uc", "wan.sh"):
        shutil.copyfile(C1 / name, app / name)
    (app / "wan.sh").chmod(0o700)
    if candidate:
        install_candidate(root)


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


def run(root, tree, *args, request=b"{}", restore=False, trace_name="exec.trace"):
    trace = tree / trace_name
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
        (LIB, LIB),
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
    if restore:
        cmd.extend(["/bin/sh", "-c", ". /usr/libexec/fwlive-logging.sh; restore_wan_log_baseline"])
    else:
        cmd.extend(["/usr/bin/ucode", "-S", APP + "entry.uc", *args])
    proc = subprocess.run(cmd, input=request, capture_output=True, timeout=20)
    launches = [line for line in trace.read_text().splitlines() if line.endswith("= 0")]
    paths = [re.search(r'execve\("([^"]+)"', line)[1] for line in launches]
    assert paths[1:2] == ["/bin/sh" if restore else UC], (paths, proc.stderr)
    return proc, paths[1:]


def scenario(tree, case, action):
    initialize(tree)
    config = tree / "etc/config/firewall"
    text = FIREWALL
    if action == "disable":
        text = text.replace("log '2'", "log '3'")
    if case in ("anonymous", "anon-quoted"):
        text = text.replace("zone 'wide'", "zone")
    elif case == "noop":
        text = text.replace("log '2'", "log '3'") if action == "enable" else FIREWALL
    if case in ("quoted", "anon-quoted", "quoted-empty"):
        text = text.replace("list network 'wan'", "list network 'wan lan'")
    if case in ("empty", "quoted-empty"):
        text = text.replace("list network 'lan'", "list network ''")
    elif case == "missing":
        (tree / "proc/sys/net/netfilter/nf_log/2").write_text("NONE\n")
    elif case == "rollback":
        (tree / "tmp/fail").touch()
    elif case == "pending":
        (tree / "tmp/.uci/firewall").write_text("firewall.local.log='6'\n")
    elif case == "legacy":
        (tree / "etc/fwlive").mkdir()
        (tree / "etc/fwlive/wan-log-baseline").write_text("2\n")
    elif case == "no-zone":
        text = text.replace("wan", "other")
    if case in ("other", "mixed"):
        text += " list device 'eth0 eth1'\n"
        if case == "mixed":
            text = text.replace("list network 'lan'", "list network ''")
    if case in ("large", "large-empty"):
        text = text.replace(
            " option name 'wan'", " option name 'wan'\n option custom '" + "x" * 17000 + "'"
        )
        if case == "large-empty":
            text = text.replace(" list network 'lan'", " list network 'lan'\n list device ''")
    config.write_text(text)


def snapshot(tree):
    return {
        str(p.relative_to(tree)): p.read_bytes()
        for name in ("etc", "tmp", "var")
        for p in (tree / name).rglob("*")
        if p.is_file()
    }


UC = "/usr/bin/ucode"
RELOAD = ["/bin/sh", "/etc/init.d/firewall"]
COMPAT = ("quoted", "anon-quoted", "other", "mixed", "quoted-empty", "large", "large-empty")
REFUSED = ("empty", "mixed", "quoted-empty", "large-empty")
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


def compare(roots, tmp, action, case):
    outputs = []
    for candidate, root in enumerate(roots):
        tree = tmp / action / case / root.name
        scenario(tree, case, action)
        initial = snapshot(tree)
        proc, paths = run(
            root,
            tree,
            "call",
            action + "_wan_logging",
            request=b'{"action":"restore","path":"/tmp/ignored"}',
        )
        assert not proc.stderr and proc.returncode == 0, (case, proc.stderr, proc.stdout)
        reply = json.loads(proc.stdout)
        files = snapshot(tree)
        if case == "large":
            # Each UCI writer leaves its own empty delta file behind.
            delta = "var/run/fwlive/wan-writer/firewall" if candidate else "tmp/.uci/firewall"
            assert files.pop(delta) == b""
        outputs.append((reply, files, paths))
        if case in COMPAT and not (candidate and case in ("large", "large-empty")):
            adapter = APP + ("wan-compat.sh" if candidate else "wan.sh")
            assert paths[1] == adapter and paths.count(adapter) == 1
            if candidate:
                assert APP + "wan.sh" not in paths
                assert "preflight-entry.uc" not in (tree / "exec.trace").read_text()
        else:
            prefix = [UC] if candidate else [UC, APP + "wan.sh", UC]
            assert paths == prefix + (RELOAD if "tmp/reloads" in files else []), paths

        if candidate and case in REFUSED:
            assert reply == dict(
                ok=False,
                changed=False,
                wan_zone=None if case in ("empty", "large-empty") else "wide",
                error="wan_zone_identity_changed",
            ), (case, reply)
            files.pop("etc/fwlive/logging.lock", None)
            assert files == initial, case
            continue

        errors = {
            "pending": "firewall_changes_pending",
            "rollback": "firewall_reload_failed",
            "no-zone": "no_wan_zone",
        }
        if action == "enable":
            errors.update(legacy="legacy_baseline_present", missing="nf_log_missing")
        changed = case not in errors and case != "noop"
        assert reply["ok"] is (case not in errors) and reply["changed"] is changed, (case, reply)
        assert reply.get("error") == errors.get(case), (case, reply)
        assert files.get("tmp/reloads", b"") == (
            b"reload\n" if changed or case == "rollback" else b""
        )
        config = files["etc/config/firewall"].decode()
        masks = re.findall(r"option\s+log\s+'([0-9]+)'", config)
        on = (action == "enable") == (changed or case == "noop")
        assert masks == ["3" if on else "2", "4"], (case, masks)
        if case == "pending":
            assert files["tmp/.uci/firewall"] == initial["tmp/.uci/firewall"]

    control, candidate = outputs
    if case not in REFUSED:
        assert control[:2] == candidate[:2], (action, case, control[0], candidate[0])
    print("PASS", action, case, "execve", len(control[2]), "->", len(candidate[2]))


def cycle(roots, tmp):
    # Preserve the same installed files across separate dispatcher invocations.
    histories = []
    for root in roots:
        tree = tmp / "cycle" / root.name
        initialize(tree)
        history = []
        for generation, (action, changed) in enumerate(
            [("enable", True), ("enable", False), ("disable", True), ("disable", False)], 1
        ):
            proc, paths = run(root, tree, "call", action + "_wan_logging")
            assert not proc.stderr and proc.returncode == 0
            assert json.loads(proc.stdout) == dict(ok=True, changed=changed, wan_zone="wide")
            files = snapshot(tree)
            assert int(files["var/run/fwlive/wan-log-generation"]) == generation
            assert "var/run/fwlive/wan-log-reload-intent" not in files
            marker = files.get("etc/fwlive/wan-log-baseline-v2")
            assert marker == (
                b"FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan lan\n\nwide\n2\n"
                if action == "enable"
                else None
            )
            assert files["tmp/reloads"] == b"reload\n" * (1 if action == "enable" else 2)
            if root == roots[1]:
                assert paths == [UC] + (RELOAD if changed else [])
            history.append(files)
        histories.append(history)
    assert histories[0] == histories[1]
    print("PASS persistent four-call cycle")


def identity_budget(root, tmp):
    """Exercise the real serializer, compensation and an explicit retry."""

    def fixture(name, value, field="custom"):
        tree = tmp / "budget" / name
        initialize(tree)
        config = tree / "etc/config/firewall"
        config.write_text(
            FIREWALL.replace(" option name 'wan'", f" option name 'wan'\n option {field} '{value}'")
        )
        return tree

    def failed_reload(tree):
        (tree / "tmp/fail").touch()
        proc, paths = run(root, tree, "call", "enable_wan_logging")
        assert not proc.stderr and proc.returncode == 0 and paths == [UC, *RELOAD], paths
        assert json.loads(proc.stdout)["error"] == "firewall_reload_failed"
        files = snapshot(tree)
        data = files["var/run/fwlive/wan-log-reload-intent"]
        intent = json.loads(data)
        assert len(data) <= 32768 and intent["generation"] == 2
        assert intent["previous"] == "3" and intent["target"] == "2"
        assert files["tmp/reloads"] == b"reload\n"
        assert b"option log '2'" in files["etc/config/firewall"]
        return intent["identity"]

    # Calibrate the fixed JSON overhead from an actual saved identity.
    identity = failed_reload(fixture("small", "x"))
    overhead = len(json.dumps(identity)) - 1
    payload = "x" * (32512 - overhead)
    edge = fixture("edge", payload)
    saved = failed_reload(edge)
    assert len(json.dumps(saved)) == 32512 and json.loads(saved)["custom"] == payload
    # A pending operator edit must block a retry without consuming evidence.
    delta = edge / "tmp/.uci/firewall"
    delta.write_text("firewall.local.log='6'\n")
    before = snapshot(edge)
    proc, paths = run(root, edge, "call", "enable_wan_logging")
    assert not proc.stderr and proc.returncode == 0 and paths == [UC]
    assert json.loads(proc.stdout)["error"] == "firewall_changes_pending"
    assert snapshot(edge) == before
    delta.unlink()
    (edge / "tmp/fail").unlink()
    for action in ("enable", "disable"):
        proc, paths = run(root, edge, "call", action + "_wan_logging")
        assert not proc.stderr and proc.returncode == 0 and paths == [UC, *RELOAD]
        assert json.loads(proc.stdout) == dict(ok=True, changed=True, wan_zone="wide")
        assert not (edge / "var/run/fwlive/wan-log-reload-intent").exists()
        assert payload in (edge / "etc/config/firewall").read_text()
    assert not (edge / "etc/fwlive/wan-log-baseline-v2").exists()
    print("PASS maximum direct identity, failed reload, explicit retry and Disable")

    # Stop precisely at delegation. Neither writer may run in these fixtures.
    adapter = root / APP[1:] / "wan-compat.sh"
    original = adapter.read_bytes()
    try:
        adapter.write_text("#!/bin/sh\necho delegate\n")
        for name, value, field in [
            ("over", payload + "x", "custom"),
            ("escaped", '"' * 9000, "custom"),
            ("long-binding", "x" * 17000, "device"),
        ]:
            tree = fixture(name, value, field)
            initial = snapshot(tree)
            for action in ("enable", "disable"):
                proc, paths = run(root, tree, "call", action + "_wan_logging")
                assert proc.returncode == 0 and not proc.stderr and proc.stdout == b"delegate\n"
                assert paths == [UC, APP + "wan-compat.sh"]
                files = snapshot(tree)
                files.pop("etc/fwlive/logging.lock", None)
                assert files == initial
            print("PASS pre-write delegation", name)
    finally:
        adapter.write_bytes(original)


def committed_once(files, paths, action):
    assert files["tmp/reloads"] == b"reload\n"
    assert files["var/run/fwlive/wan-log-generation"].strip() == b"1"
    masks = re.findall(rb"option\s+log\s+'([0-9]+)'", files["etc/config/firewall"])
    assert masks == [b"3" if action == "enable" else b"2", b"4"], masks
    assert paths.count("/etc/init.d/firewall") == 1


def independent_restore(roots, tmp):
    # No WAN worker, adapter or volatile state survives into the removal test.
    bare = tmp / "bare"
    lib = Path("usr/libexec")
    (bare / lib).mkdir(parents=True)
    helper = lib / "fwlive-logging.sh"
    shutil.copyfile(roots[1] / helper, bare / helper)
    for writer in roots:
        for case in ("valid", "legacy", "conflict", "binding", "mask", "staged", "failed"):
            tree = tmp / "restore" / writer.name / case
            scenario(tree, "normal", "enable")
            proc, _ = run(writer, tree, "call", "enable_wan_logging")
            assert proc.returncode == 0 and json.loads(proc.stdout)["changed"] is True
            shutil.rmtree(tree / "var/run/fwlive")
            (tree / "tmp/reloads").unlink()
            config = tree / "etc/config/firewall"
            marker = tree / "etc/fwlive/wan-log-baseline-v2"
            saved = marker.read_bytes()
            assert saved.startswith(b"FWLIVE_WAN_LOG_BASELINE_V2\n")
            if case in ("legacy", "conflict"):
                marker.with_name("wan-log-baseline").write_text("2\n")
                if case == "legacy":
                    marker.unlink()
            if case == "binding":
                config.write_text(config.read_text().replace("'wan'", "'other'"))
            if case == "mask":
                config.write_text(config.read_text().replace("'3'", "'7'"))
            if case == "staged":
                (tree / "tmp/.uci/firewall").write_text("firewall.local.log='6'\n")
            if case == "failed":
                (tree / "tmp/fail").touch()
            before = snapshot(tree)
            proc, paths = run(bare, tree, restore=True)
            assert UC not in paths and WAN + "installed-entry.uc" not in paths
            if case == "failed":
                assert proc.returncode != 0 and marker.read_bytes() == saved
                assert (tree / "tmp/reloads").read_bytes() == b"reload\n"
                (tree / "tmp/fail").unlink()
                proc, paths = run(bare, tree, restore=True)
                assert UC not in paths
            if case in ("valid", "failed"):
                assert proc.returncode == 0 and not marker.exists(), proc.stderr
                assert re.findall(rb"option\s+log\s+'([0-9]+)'", config.read_bytes()) == [
                    b"2",
                    b"4",
                ]
                assert paths.count("/etc/init.d/firewall") == 1
            else:
                assert proc.returncode != 0 and snapshot(tree) == before, case
            print("PASS independent v2 restore", writer.name, case)


def failed_reload_races(roots, tmp):
    # Change staging while the reload runs outside the lock. The committed
    # mask must not be compensated over an operator's edit, or replayed.
    for route in ("normal", "other"):
        for action in ("enable", "disable"):
            snapshots = []
            for candidate, root in enumerate(roots):
                tree = tmp / "reload-race" / route / action / str(candidate)
                scenario(tree, route, action)
                delta = b"firewall.local.log='6'\n"
                service = tree / "etc/init.d/firewall"
                service.write_text(
                    service.read_text().replace(
                        "[ ! -e /tmp/fail ]",
                        """
echo "firewall.local.log='6'" >/tmp/.uci/firewall
exit 1""",
                    )
                )
                proc, paths = run(root, tree, "call", action + "_wan_logging")
                assert proc.returncode == 0 and not proc.stderr, proc.stderr
                files = snapshot(tree)
                committed_once(files, paths, action)
                assert files["tmp/.uci/firewall"] == delta
                assert "var/run/fwlive/wan-log-reload-intent" in files
                reply = json.loads(proc.stdout)
                assert reply == dict(
                    ok=False,
                    changed=None if candidate else False,
                    wan_zone="wide",
                    error="firewall_reload_failed",
                ), reply
                # A subsequent explicit request must respect the pending edit.
                proc, paths = run(root, tree, "call", action + "_wan_logging")
                assert proc.returncode == 0 and not proc.stderr, proc.stderr
                assert json.loads(proc.stdout)["error"] == "firewall_changes_pending"
                assert "/etc/init.d/firewall" not in paths
                assert snapshot(tree) == files
                snapshots.append(files)
            assert snapshots[0] == snapshots[1]
            print("PASS failed reload with staged edit", route, action)


def failures(root, tmp):
    # A missing lazy dependency must not affect discovery. Also discard a real
    # committed result inside a private wrapper and verify no writer replay.
    module = root / WAN[1:] / "dispatch-toggle.uc"
    module.rename(module.with_name("original.uc"))
    replies = []
    for mode in ("missing", "capture", "unmapped", "lost"):
        if mode == "capture":
            module.write_text(
                "return function() { return { kind: 'failure', phase: 'capture' }; };"
            )
        if mode == "unmapped":
            module.write_text("""return function(action) {
    return { kind: 'failure', phase: 'transaction', zone: 'wide' };
};
""")
        if mode == "lost":
            module.write_text("""const run = loadfile('/usr/libexec/fwlive-wan-native/original.uc',
    { raw_mode: true })();
return function(action) {
    run(action);
    die('discard committed result');
};
""")
        for action in ("enable", "disable"):
            tree = tmp / mode / action
            scenario(tree, "normal", action)
            discovery(root, tree)
            initial = snapshot(tree)
            proc, paths = run(root, tree, "call", action + "_wan_logging")
            assert proc.returncode == 0 and not proc.stderr, proc.stderr
            refused = mode in ("missing", "capture")
            reply = json.loads(proc.stdout)
            assert reply == dict(
                ok=False,
                changed=False if refused else None,
                wan_zone="wide" if mode == "unmapped" else None,
                error="wan_logging_unavailable" if refused else "wan_logging_outcome_unknown",
            ), reply
            replies.append([action, mode, reply])
            files = snapshot(tree)
            if mode != "lost":
                assert paths == [UC] and files == initial
            else:
                assert paths == [UC, *RELOAD]
                committed_once(files, paths, action)
            print("PASS", action, mode, "terminal failure")
    module.unlink()
    module.with_name("original.uc").rename(module)

    # Force a real native compatibility handoff, then discard the result
    # after its commit. Cover empty, failed, truncated and malformed replies.
    entry = module.with_name("installed-entry.uc")
    original = entry.read_text()
    assert original.count("if (reply.body)") == 1
    # Preserve the installed mapper's complete error, even after a change.
    entry.write_text(
        original.replace(
            "if (reply.body)",
            """printf('%J', {
    ok: false, changed: true, wan_zone: zone, error: 'rollback_tracking_failed'
});
exit(0);
if (reply.body)""",
        )
    )
    for action in ("enable", "disable"):
        tree = tmp / "compat-known" / action
        scenario(tree, "other", action)
        proc, paths = run(root, tree, "call", action + "_wan_logging")
        assert proc.returncode == 0 and not proc.stderr, proc.stderr
        reply = json.loads(proc.stdout)
        assert reply == dict(
            ok=False, changed=True, wan_zone="wide", error="rollback_tracking_failed"
        ), reply
        committed_once(snapshot(tree), paths, action)
        replies.append([action, "lost", reply])
        print("PASS", action, "compat known error")

    for mode, fault in (
        ("empty", "exit(0);"),
        ("failed", "exit(1);"),
        ("partial", """print('{"ok":'); exit(0);"""),
        ("incomplete", """printf('%J', { ok: true }); exit(0);"""),
        ("noncanonical", """printf(' %J', reply.body); exit(0);"""),
        ("extra", """printf('%J', { ...reply.body, extra: true }); exit(0);"""),
        ("missing-error", """printf('%J', { ...reply.body, ok: false }); exit(0);"""),
        ("bad-error", """printf('%J', { ...reply.body, ok: false, error: 1 }); exit(0);"""),
        ("wrong-zone", """printf('%J', { ...reply.body, wan_zone: 'elsewhere' }); exit(0);"""),
        ("trailing", """printf('%Jx', reply.body); exit(0);"""),
    ):
        entry.write_text(original.replace("if (reply.body)", f"{fault}\nif (reply.body)"))
        for action in ("enable", "disable"):
            tree = tmp / f"compat-lost-{mode}" / action
            scenario(tree, "other", action)
            proc, paths = run(root, tree, "call", action + "_wan_logging")
            assert proc.returncode == 0 and not proc.stderr, proc.stderr
            reply = json.loads(proc.stdout)
            assert reply == dict(
                ok=False, changed=None, wan_zone="wide", error="wan_logging_outcome_unknown"
            ), reply
            assert paths.count(APP + "wan-compat.sh") == 1 and APP + "wan.sh" not in paths
            committed_once(snapshot(tree), paths, action)
            replies.append([action, "lost", reply])
            print("PASS", action, "compat lost reply", mode)
    return replies


def check_notices(tmp, replies):
    # Apply the candidate strings only to a private copy of the real LuCI modules.
    view = tmp / "view"
    resources = Path("htdocs/luci-static/resources")
    target = view / "openwrt-feed" / PKG.name / resources
    shutil.copytree(PKG / resources, target)
    shutil.copytree(HERE.parents[2] / "tests/lib", view / "tests/lib")
    script = view / "tests/test-notice.js"
    shutil.copyfile(HERE / script.name, script)
    subprocess.run(
        ["patch", "--batch", "--fuzz=0", "-p1", "-i", HERE / "logging-notice.patch"],
        cwd=target / "fwlive",
        check=True,
    )
    subprocess.run(["node", script], input=json.dumps(replies), text=True, check=True)


def main(tmp):
    roots = [tmp / "control", tmp / "candidate"]
    for i, root in enumerate(roots):
        prepare(root, i)
        tree = tmp / "discovery" / root.name
        initialize(tree)
        discovery(root, tree)
    for action in ("enable", "disable"):
        for case in (
            "normal",
            "anonymous",
            "noop",
            "empty",
            "missing",
            "rollback",
            "pending",
            "legacy",
            "no-zone",
            *COMPAT,
        ):
            compare(roots, tmp, action, case)
    cycle(roots, tmp)
    identity_budget(roots[1], tmp)
    failed_reload_races(roots, tmp)
    independent_restore(roots, tmp)
    check_notices(tmp, failures(roots[1], tmp))


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    check_sources()
    with tempfile.TemporaryDirectory() as tmp:
        main(Path(tmp))
