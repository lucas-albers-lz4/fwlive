#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare a separate transaction owner with the in-process study candidate."""

import os
from pathlib import Path
import runpy
import shutil
import tempfile

HERE = Path(__file__).resolve().parent
study = runpy.run_path(str(HERE / "test-recovery.py"))
wave = runpy.run_path(str(HERE / "test-wave3.py"))
t = wave["t"]
wan = wave["WAN"]
worker = wan / "reload-owner.uc"
framed = r"printf('%J\t', result);"


def install(root):
    if not __debug__ or root.resolve() == Path("/"):
        raise ValueError("expected a private fixture")
    dispatcher = root / t["APP"][1:] / "dispatcher.uc"
    wave["replace"](dispatcher, "/dispatch-toggle.uc", "/owner-pipe.uc")
    # Bound the required selector before any write, including on a future
    # change to the identity limit. No truncation and no retry.
    wave["replace"](
        root / wan / "direct-preflight.uc",
        "if (!validZoneSelector(zone))",
        "if (!validZoneSelector(zone) || length(zone) >= 16384)",
    )
    for path in (worker, wan / "owner-pipe.uc"):
        with (root / path).open("xb") as out:
            out.write((HERE / path.name).read_bytes())


def allow_explicit_stop(root):
    # Empty list elements are never a reason to create a new v2 baseline.
    # For an explicit stop retain the typed identity through the transaction.
    binding = root / wan / "owner-binding.uc"
    wave["replace"](
        binding,
        "function bindingKind(identity, direct)",
        "function bindingKind(identity, direct, stop)",
    )
    wave["replace"](binding, "!length(part) ||", "(!stop && !length(part)) ||")
    wave["replace"](
        root / wan / "native-owner.uc",
        "bindingKind(capture.expected?.identity, true)",
        "bindingKind(capture.expected?.identity, true, action === 'disable')",
    )


def long_refusal(tmp, direct, owner):
    for action in wave["ACTIONS"]:
        tree = tmp / "no-wan" / action
        t["initialize"](tree)
        (tree / wave["BASE"]).write_text(
            "".join(
                f"config zone 'inside{i}'\n option name 'inside_network_{i}'\n" for i in range(250)
            )
        )
        before = t["snapshot"](tree)
        reference, _ = wave["call"](direct, tree, action)
        assert reference["error"] == "no_wan_zone" and reference["changed"] is False
        assert len(reference.pop("wan_zone_candidates")) == 250
        reply, paths = wave["call"](owner, tree, action)
        assert reply == reference, reply
        assert paths == [t["UC"], "/bin/sh", t["UC"]] and before == t["snapshot"](tree)
        print("PASS bounded no-zone reply", action)


def long_selector(tmp, direct, owner):
    # Cover selectors larger than the original frame and a complete
    # transaction close to the identity limit. Beyond it, refuse before write.
    for size in (4096, 8192, 16240, 16384):
        section = "z" * size
        for root in (direct, owner):
            tree = tmp / "long-selector" / str(size) / root.name
            t["scenario"](tree, "normal", "enable")
            (tree / "etc/fwlive").mkdir(exist_ok=True)
            (tree / "etc/fwlive/logging.lock").touch()
            wave["replace"](tree / wave["BASE"], "zone 'wide'", f"zone '{section}'")
            for action in wave["ACTIONS"]:
                before = t["snapshot"](tree)
                reply, paths = wave["call"](root, tree, action)
                if size >= 16384:
                    assert reply == dict(
                        ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"
                    )
                    assert "/etc/init.d/firewall" not in paths and t["snapshot"](tree) == before
                    continue
                assert reply == dict(ok=True, changed=True, wan_zone=section)
                assert paths.count("/etc/init.d/firewall") == 1
                assert (tree / wave["MARKER"]).exists() == (action == "enable")
                want = 3 if action == "enable" else 2
                assert wave["boundary"]["masks"](tree, wave["BASE"]) == [want, 4]
        print("PASS selector boundary", size)


def selector_before_identity(tmp, owner):
    # Isolate preflight from the independent fitsDirect() size check.
    # If preflight misses this selector, fail before entering the real writer.
    copy = tmp / "selector-probe"
    shutil.copytree(owner, copy)
    wave["replace"](
        copy / wan / "direct-preflight.uc",
        "const id = section['.name'];",
        """assert(require('fs').writefile('/tmp/identity-probe', 'seen') === 4);
	const id = exit(77);""",
    )
    for action in wave["ACTIONS"]:
        for size in (16383, 16384):
            tree = tmp / "preflight" / action / str(size)
            t["scenario"](tree, "normal", action)
            section = "z" * size
            wave["replace"](tree / wave["BASE"], "zone 'wide'", f"zone '{section}'")
            before = t["snapshot"](tree)
            reply, paths = wave["call"](copy, tree, action)
            probe = tree / "tmp/identity-probe"
            if size == 16383:
                assert probe.read_bytes() == b"seen"
                probe.unlink()
                # Probe reached. Nonzero worker exit is deliberately inconclusive.
                assert reply == dict(
                    ok=False, changed=None, wan_zone=None, error="wan_logging_outcome_unknown"
                )
            else:
                assert not probe.exists()
                assert reply == dict(
                    ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"
                )
            assert paths == [t["UC"], "/bin/sh", t["UC"]] and before == t["snapshot"](tree)
            print("PASS selector before identity", action, size)


def transport(tmp, owner):
    for name in ("reload-owner.uc", "dispatch-toggle.uc", "owner-pipe.uc"):
        copy = tmp / "missing" / name
        shutil.copytree(owner, copy)
        (copy / wan / name).unlink()
        for action in wave["ACTIONS"]:
            tree = tmp / "refused" / name / action
            t["scenario"](tree, "normal", action)
            before = t["snapshot"](tree)
            reply, paths = wave["call"](copy, tree, action)
            assert reply == dict(
                ok=False, changed=False, wan_zone=None, error="wan_logging_unavailable"
            )
            assert "/etc/init.d/firewall" not in paths and t["snapshot"](tree) == before
            print("PASS unavailable before invocation", name, action)

    for name, output in {
        "lost": "exit(0);",
        "truncated": "printf('%J', result);",
        "nonzero": framed + " exit(1);",
        "two": framed + framed,
        "malformed": r"print('{\t');",
        "partial": r"printf('%J\t', {kind:'reply',body:{ok:true}});",
        "null-success": r"printf('%J\t', {...result,body:{...result.body,changed:null}});",
        "invalid-selector": r"printf('%J\t', {...result,body:{...result.body,wan_zone:'..'}});",
        "extra-field": r"printf('%J\t', {...result,body:{...result.body,error:'unexpected'}});",
        "contradiction": r"printf('%J\t', {...result,kind:'failure',phase:'capture'});",
        "unknown": r"printf('%J\t', {kind:'delegate',reason:'other'});",
        "duplicate-key": r"""printf('{"kind":"other","kind":"reply","body":%J}\t',result.body);""",
        "trailing": r"printf('%J{}\t', result);",
        "unknown-code": r"printf('%J\t', {kind:'reply',body:{ok:false,changed:false,wan_zone:'wide',error:'other'}});",
        "changed-without-zone": r"printf('%J\t', {kind:'reply',body:{ok:false,changed:true,wan_zone:null,error:'no_wan_zone'}});",
        "reload-without-zone": r"printf('%J\t', {kind:'reply',body:{ok:false,changed:false,wan_zone:null,error:'firewall_reload_failed'}});",
        "oversized": r"printf('%J\t', { ...result, pad: sprintf('%016641d', 0) });",
    }.items():
        copy = tmp / "bad" / name
        shutil.copytree(owner, copy)
        wave["replace"](copy / worker, framed, output)
        for action in wave["ACTIONS"]:
            tree = tmp / "lost" / name / action
            t["scenario"](tree, "normal", action)
            reply, paths = wave["call"](copy, tree, action)
            assert reply == dict(
                ok=False, changed=None, wan_zone=None, error="wan_logging_outcome_unknown"
            ), (name, reply)
            assert paths == [t["UC"], "/bin/sh", t["UC"], *t["RELOAD"]]
            t["committed_once"](t["snapshot"](tree), paths, action)
            print("PASS one transaction despite bad reply", name, action)


def explicit_stop(tmp, control, owner):
    candidate = tmp / "stop"
    shutil.copytree(owner, candidate)
    allow_explicit_stop(candidate)

    def refused(root, tree, action, error):
        before = t["snapshot"](tree)
        reply, paths = wave["call"](root, tree, action)
        zone = "wide" if error == "firewall_changes_pending" else None
        assert reply == dict(ok=False, changed=False, wan_zone=zone, error=error), reply
        assert "/etc/init.d/firewall" not in paths and before == t["snapshot"](tree)

    for case in (*t["REFUSED"], "device", "anonymous"):
        tree = tmp / "active" / case
        t["scenario"](tree, case if case in t["REFUSED"] else "empty", "enable")
        config = tree / wave["BASE"]
        if case == "device":
            wave["replace"](config, " list network ''", " list device ''")
        elif case == "anonymous":
            wave["replace"](config, "zone 'wide'", "zone")
        reply, _ = wave["call"](control, tree, "enable")
        assert reply["ok"] and reply["changed"]
        assert (tree / wave["MARKER"]).read_bytes().startswith(b"FWLIVE_WAN_LOG_BASELINE_V2\n")
        refused(owner, tree, "disable", "wan_zone_identity_changed")
        refused(candidate, tree, "enable", "wan_zone_identity_changed")
        if case == "empty":
            for name, error in (
                ("tmp/.uci/firewall", "firewall_changes_pending"),
                (wave["OVERRIDE"], "firewall_override_present"),
            ):
                copy = tmp / "guard" / name
                shutil.copytree(tree, copy)
                (copy / name).write_text("firewall.local.log='6'\n")
                refused(candidate, copy, "disable", error)
            copy = tmp / "mismatch"
            shutil.copytree(tree, copy)
            wave["replace"](copy / wave["BASE"], "list network 'wan'", "list network 'other'")
            refused(candidate, copy, "disable", "wan_logging_unavailable")
        for saved in (True, False):
            copy = tmp / "off" / case / str(saved)
            shutil.copytree(tree, copy)
            marker = copy / wave["MARKER"]
            if not saved:
                marker.unlink()
            wave["replace"](copy / wave["BASE"], "log '3'", "log '7'")
            reply, paths = wave["call"](candidate, copy, "disable")
            assert reply["ok"] and reply["changed"], (case, saved, reply)
            assert paths.count("/etc/init.d/firewall") == 1
            assert wave["boundary"]["masks"](copy, wave["BASE"]) == [6, 4]
            assert not marker.exists() and not (copy / wave["INTENT"]).exists()
            refused(candidate, copy, "enable", "wan_zone_identity_changed")
            print("PASS explicit stop", case, saved)


def main(tmp):
    control, direct = wave["prepare"](tmp, study["specialize"])
    owner = tmp / "worker"
    shutil.copytree(direct, owner)
    install(owner)
    discovery = tmp / "discovery"
    t["initialize"](discovery)
    t["discovery"](owner, discovery)
    roots = [owner, direct]
    t["cycle"](roots, tmp)
    wave["reloads"](tmp, roots)
    t["independent_restore"](roots, tmp)

    def changed(root, tree, action):
        reply, paths = wave["call"](root, tree, action)
        assert reply == dict(ok=True, changed=True, wan_zone="wide")
        prefix = [t["UC"], "/bin/sh", t["UC"]] if root == owner else [t["UC"]]
        assert paths == prefix + t["RELOAD"]

    wave["overrides"](tmp, roots, changed)
    for action in wave["ACTIONS"]:
        for case in ("normal", "anonymous", "quoted", "anon-quoted", "empty", "pending", "no-zone"):
            results = []
            for root in roots:
                tree = tmp / "fixture" / action / case / root.name
                t["scenario"](tree, case, action)
                reply, paths = wave["call"](root, tree, action)
                assert paths.count(t["UC"]) == (2 if root == owner else 1)
                results.append((reply, t["snapshot"](tree)))
            assert results[0] == results[1], (case, action)
            print("PASS transaction parity", action, case)
    long_refusal(tmp, direct, owner)
    long_selector(tmp, direct, owner)
    selector_before_identity(tmp, owner)
    transport(tmp, owner)
    explicit_stop(tmp, control, owner)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as d:
        main(Path(d))
