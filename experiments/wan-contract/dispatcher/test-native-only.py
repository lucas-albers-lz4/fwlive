#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Host-only removal experiment. Never transform package or exporter sources."""

import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile

t = runpy.run_path(str(Path(__file__).with_name("test-dispatch.py")))


def replace(path, old, new):
    source = path.read_text()
    assert source.count(old) == 1, (path, old)
    path.write_text(source.replace(old, new))


def recovery(path):
    # Retain whole functions including dormant branches and all global setup.
    source = path.read_text()
    pattern = re.compile(r"(?ms)^(?:#[^\n]*\n)*^(\w+)\(\) \{\n.*?^\}\n")
    functions = {m[1]: m[0] for m in pattern.finditer(source)}
    assert len(functions) == len(re.findall(r"(?m)^\}$", source))
    assert len(functions) == len(re.findall(r"(?m)^\w+\(\) \{", source))
    keep = {"restore_wan_log_baseline"}
    while True:
        words = set(re.findall(r"\w+", "\n".join(functions[k] for k in keep)))
        extra = words.intersection(functions) - keep
        if not extra:
            break
        keep |= extra
    result = pattern.sub(lambda m: m[0] if m[1] in keep else "", source)
    assert "enable_wan_logging" not in keep and "disable_wan_logging" not in keep
    print(len(functions), len(keep), len(source.splitlines()), len(result.splitlines()))
    path.write_text(result)
    for shell in (["dash"], ["busybox", "ash"]):
        subprocess.run([*shell, "-n", path], check=True)


def install(root):
    app = root / t["APP"][1:]
    wan = root / t["WAN"][1:]
    (app / "wan-compat.sh").unlink()
    (wan / "compat-check.uc").unlink()
    toggle = wan / "toggle.sh"
    source = toggle.read_text()
    toggle.write_text(
        source[: source.index("native_wan_stock_toggle()")]
        + source[source.index("native_wan_restore()") :]
    )
    recovery(wan.parent / "fwlive-logging.sh")
    print("remaining adapter lines", len(toggle.read_text().splitlines()))
    replace(
        app / "dispatcher.uc",
        "exit(system([app + 'wan-compat.sh', action]) === 0 ? 0 : 1);",
        "result = { kind: 'failure', phase: 'capture' };",
    )
    status = wan.parent / "fwlive-logging-status.uc"
    replace(status, "function legacyValue(value)", "export function legacyValue(value)")
    replace(status, "\n}\n\n// libuci prefers", "\n};\n\n// libuci prefers")
    pre = wan / "direct-preflight.uc"
    replace(pre, "wanSelection, loggerReadiness", "wanSelection, loggerReadiness, legacyValue")
    replace(pre, "wanSelection(ctx, true)", "wanSelection(ctx, false)")
    replace(pre, "join(' ', v)", "legacyValue(v)")
    direct = wan / "direct.uc"
    replace(
        direct,
        "'use strict';",
        """'use strict';
import { legacyValue } from '../fwlive-logging-status.uc';""",
    )
    replace(direct, "join(' ', value)", "legacyValue(value)")
    replace(wan / "owner-binding.uc", r"match(part, /[ \t\r\n]/)", r"match(part, /[\t\r\n]/)")


def scenario(tree, case, action):
    t["scenario"](tree, case, action)
    if case == "device":
        config = tree / "etc/config/firewall"
        replace(config, " option name 'wan'", " option name 'wan'\n list device 'wan lan'")


def main(tmp, transform=None):
    roots = [tmp / "control", tmp / "native"]
    for i, root in enumerate(roots):
        t["prepare"](root, i)
    install(roots[1])
    if transform:
        transform(roots[1])
    for action in ("enable", "disable"):
        for case in (
            "normal",
            "device",
            "anonymous",
            "noop",
            "empty",
            "missing",
            "rollback",
            "pending",
            "legacy",
            "no-zone",
            *t["COMPAT"],
        ):
            results = []
            for root in roots:
                tree = tmp / action / case / root.name
                scenario(tree, case, action)
                initial = t["snapshot"](tree)
                proc, paths = t["run"](root, tree, "call", action + "_wan_logging")
                assert not proc.stderr and proc.returncode == 0, (case, proc.stderr, proc.stdout)
                files = t["snapshot"](tree)
                for name in ("var/run/fwlive/wan-writer/firewall", "tmp/.uci/firewall"):
                    if files.get(name) == b"":
                        del files[name]
                results.append((json.loads(proc.stdout), files))
            a, b = results
            assert paths == [t["UC"]] + (t["RELOAD"] if "tmp/reloads" in files else []), paths
            if case in t["REFUSED"]:
                assert a[0]["changed"] is True
                assert b[0] == dict(
                    ok=False, changed=False, wan_zone=None, error="wan_zone_identity_changed"
                ), b[0]
                files.pop("etc/fwlive/logging.lock", None)
                assert files == initial, files.keys() ^ initial.keys()
            else:
                assert a == b, (action, case, a[0], b[0])
            print("PASS", action, case)
    t["failed_reload_races"](roots, tmp)
    t["independent_restore"](roots, tmp)
    for case in ("quoted", "anon-quoted", "device"):
        for edit in ("", "rename", "split"):
            tree = tmp / "quoted" / case / (edit or "unchanged")
            scenario(tree, case, "enable")
            config = tree / "etc/config/firewall"
            proc, _ = t["run"](roots[1], tree, "call", "enable_wan_logging")
            assert proc.returncode == 0 and json.loads(proc.stdout)["changed"] is True
            marker = tree / "etc/fwlive/wan-log-baseline-v2"
            assert b"'wan lan'" in marker.read_bytes()
            shutil.rmtree(tree / "var/run/fwlive")
            (tree / "tmp/reloads").unlink()
            if edit:
                key = "device" if case == "device" else "network"
                value = "'wan other'" if edit == "rename" else f"'wan'\n list {key} 'lan'"
                replace(config, "'wan lan'", value)
            before = t["snapshot"](tree)
            proc, paths = t["run"](tmp / "bare", tree, restore=True)
            assert t["UC"] not in paths
            if edit:
                assert proc.returncode != 0 and t["snapshot"](tree) == before
            else:
                assert proc.returncode == 0 and not marker.exists(), proc.stderr
                assert re.findall(r"option\s+log\s+'([0-9]+)'", config.read_text()) == ["2", "4"]
                assert paths.count("/etc/init.d/firewall") == 1
            print("PASS shell recovery", case, edit)
    for case in ("override", "oversize"):
        tree = tmp / case
        t["scenario"](tree, "normal", "enable")
        if case == "override":
            (tree / "var/run/uci/firewall").write_text(t["FIREWALL"])
        else:
            with (tree / "etc/config/firewall").open("a") as config:
                config.write("# padding\n" * 27000)
        before = t["snapshot"](tree)
        proc, paths = t["run"](roots[1], tree, "call", "enable_wan_logging")
        assert proc.returncode == 0 and paths == [t["UC"]]
        assert json.loads(proc.stdout) == dict(
            ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"
        ), proc.stdout
        assert t["snapshot"](tree) == before
        print("PASS refusal", case)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as d:
        main(Path(d))
