#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Specialize the private filtered helper and compare independent removal."""

import argparse
import os
from pathlib import Path
import re
import runpy
import shutil
import tempfile

scan = runpy.run_path(str(Path(__file__).with_name("test-zone-scan.py")))
native = scan["native"]
t = scan["t"]
HELPER = Path("usr/libexec/fwlive-logging.sh")


def selection_only(source):
    # No logging_status caller survives in this independent helper. Both
    # remaining selection passes always skip the zone diagnostic builder.
    assert source.count("find_wan_zone_section_state") == 3
    assert source.count("find_wan_zone_section_state selection_only") == 2
    source = source.replace(
        "find_wan_zone_section_state selection_only", "find_wan_zone_section_state"
    )
    source, n = re.subn(
        r'(?m)^(\t+)if \[ "\$\{1-\}" != selection_only \]; then\n'
        r'\1\twan_log_append_zone_diagnostic "\$_name"\n\1fi\n',
        "",
        source,
    )
    assert n == 2
    start = source.index("\t# The diagnostic list is reset")
    source = source[:start] + source[source.index("\t# uci missing", start) :]
    # Keep all validation, even where the toggle-only outputs go away.
    for key, count in (
        ("WAN_ZONE_SELECTION_FAST", 2),
        ("WAN_ZONE_LOOKUP_ERROR", 3),
        ("WAN_ZONE_FOUND_NAME", 3),
        ("WAN_LOG_ZONE_IDENTITY_CLASS_PROVED", 2),
        ("WAN_ZONE_DIAGNOSTIC_JSON", 3),
    ):
        source, n = re.subn(
            r"(?m)^\t*" + key + r"=(?:[01]|''|wan_zone_limit_exceeded|'no_wan_zone'|\"\$_name\")\n",
            "",
            source,
        )
        assert n == count, (key, n)
    # No netfilter readiness check in the standalone recovery path.
    return source[: source.index("NF_LOG_IPV4=")] + source[source.index("# Serialize the WAN") :]


def specialize(root):
    """Work only on the lab layout after removal of the shell toggle writer."""
    if not __debug__:
        raise RuntimeError("fixture transformations require assertions")
    path = root / HELPER
    source = path.read_text()
    assert "enable_wan_logging()" not in source
    assert source.count("commit_wan_log_change") == 2
    call = '''commit_wan_log_change "$zone" "$zone_json" "$baseline" \\
		"$write_zone" baseline_identity "$current"'''
    assert source.count(call) == 1
    source = source.replace(
        call, 'commit_wan_log_baseline "$zone_json" "$baseline" "$write_zone" "$current"'
    )
    start = source.index("commit_wan_log_change() {")
    gate = source.index("\t# Last-moment guard:", start)
    end = source.index("\n}", gate)
    body = source[gate:end]
    # Keep both override checks in the updated writer. Only specialize
    # top-level mode branches in the private commit function.
    pattern = re.compile(r"(?ms)^\tif [^\n]*\$verify_mode[^\n]*; then\n(.*?)^\tfi\n")
    modes = []

    def select(match):
        condition = match[0].splitlines()[0]
        if " = operation_identity ]" in condition:
            modes.append("toggle")
            return ""
        assert condition == '\tif [ "$verify_mode" = baseline_identity ]; then'
        modes.append("restore")
        return re.sub(r"(?m)^\t", "", match[1])

    body = pattern.sub(select, body)
    assert modes == ["toggle", "toggle", "restore", "toggle", "restore", "toggle", "restore"]
    assert "verify_mode" not in body and "operation_identity" not in body
    # Keep generation advancement in its subshell even though restore never
    # needs a rollback token. Its revision invalidates older concurrent writes.
    body = body.replace('\tverify_zone="$write_zone"\n', "")
    body = body.replace('\tWAN_LOG_COMMIT_GENERATION="$_generation"\n', "")
    body = body.replace(
        "_generation=$(wan_log_generation_bump)", "(wan_log_generation_bump) >/dev/null"
    )
    header = """commit_wan_log_baseline() {
	[ "$#" -eq 4 ] && [ -n "$3" ] || return 1
	zone_json="$1"
	target="$2"
	write_zone="$3"
	_gate_expected="$4"

"""
    source = source[:start] + header + body + source[end:]
    source = source.replace("WAN_LOG_COMMIT_GENERATION='unavailable'\n", "")
    assert "WAN_LOG_COMMIT_GENERATION" not in source
    path.write_text(selection_only(source))
    native["recovery"](path)
    result = path.read_text()
    assert "wan_log_operation_" not in result and "wan_log_snapshot_" not in result
    assert result.count("wan_log_firewall_override_present") == source.count(
        "wan_log_firewall_override_present"
    )


# Only the isolated helper sees this wrapper. All actual reads and writes
# use the real UCI binary in the namespace. Record the full call sequence.
HOOK = r"""
read -r fixture_case </tmp/case
uci() {
	printf '%s\n' "$*" >>/tmp/calls
	case "$fixture_case:$1" in
		set-failure:set|commit-failure:commit|delete-failure:delete) return 1 ;;
	esac
	/usr/bin/uci "$@" || return $?
	case "$fixture_case:$1" in
		foreign:set) /usr/bin/uci set firewall.local.log=6 ;;
		replacement:set) /usr/bin/uci set firewall.wide.log=7 ;;
		override:set) cp /etc/config/firewall /var/run/uci/firewall ;;
		raced:commit)
			/usr/bin/uci set firewall.wide.log=7 && /usr/bin/uci commit firewall ;;
	esac
}
"""


def compare(tmp, writer, updated=False):
    base = tmp / "original" / HELPER
    base.parent.mkdir(parents=True)
    shutil.copyfile(writer / HELPER, base)
    small = tmp / "smaller"
    shutil.copytree(tmp / "original", small)
    specialize(small)
    for root in (tmp / "original", small):
        with (root / HELPER).open("a") as out:
            out.write(HOOK)
    for case in (
        "normal",
        "unset",
        "anonymous",
        "quoted",
        "set-failure",
        "delete-failure",
        "commit-failure",
        "generation",
        "foreign",
        "replacement",
        "raced",
        "failed-reload",
        *(("override", "late-override") if updated else ()),
    ):
        initial = tmp / "seed" / case
        t["scenario"](initial, case, "enable")
        config = initial / "etc/config/firewall"
        delete = case in ("unset", "delete-failure")
        if delete:
            native["replace"](config, " option log '2'\n", "")
        reply, _ = scan["boundary"]["call"](writer, initial, "enable")
        assert reply["changed"] is True, (case, reply)
        shutil.rmtree(initial / "var/run/fwlive")
        (initial / "tmp/reloads").unlink()
        (initial / "tmp/case").write_text(case + "\n")
        gen = "var/run/fwlive/wan-log-generation"
        if case == "generation":
            (initial / gen).parent.mkdir()
            (initial / gen).write_text("2147483646\n")
        if case == "failed-reload":
            (initial / "tmp/fail").touch()
        if case == "late-override":
            with (initial / "etc/init.d/firewall").open("a") as script:
                script.write("cp /etc/config/firewall /var/run/uci/firewall\n")
        results = []
        for root in (tmp / "original", small):
            tree = tmp / "cases" / case / root.name
            shutil.copytree(initial, tree)
            marker = tree / scan["boundary"]["MARKER"]
            saved = marker.read_bytes()
            proc, paths = t["run"](root, tree, restore=True)
            assert t["UC"] not in paths
            files = t["snapshot"](tree)
            success = case in ("normal", "unset", "anonymous", "quoted")
            assert proc.returncode == (0 if success else 1), (case, proc)
            if success:
                assert not marker.exists()
            else:
                assert marker.read_bytes() == saved
            reload = success or case in ("raced", "failed-reload", "late-override")
            assert files.get("tmp/reloads", b"") == (b"reload\n" if reload else b""), case
            assert int(files[gen]) == (2147483646 if case == "generation" else 1)
            after = files["etc/config/firewall"]
            if reload:
                masks = re.findall(rb"option\s+log\s+'([0-9]+)'", after)
                expected = [] if delete else [b"7" if case == "raced" else b"2"]
                assert masks == expected + [b"4"], (case, masks)
            else:
                assert after == config.read_bytes()
            delta = files.get("tmp/.uci/firewall", b"")
            if case == "foreign":
                assert b"local.log" in delta and b"wide.log" not in delta
            elif case == "replacement":
                assert b"wide.log='7'" in delta
            elif case == "override":
                assert b"wide.log='2'" in delta
            else:
                assert not delta, (case, delta)
            results.append((files, proc.stdout, proc.stderr))
        assert results[0] == results[1], case
        print("PASS independent commit parity", case)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--study", action="store_true", help="test the pinned WAN bugfix stack")
    args = parser.parse_args()
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        if args.study:
            wave = runpy.run_path(str(Path(__file__).with_name("test-wave3.py")))
            _, writer = wave["prepare"](tmp)
            compare(tmp / "parity", writer, updated=True)
            wave["main"](tmp / "combined", specialize)
        else:
            writer = tmp / "writer"
            t["prepare"](writer, True)
            native["install"](writer)
            scan["narrow"](writer)
            scan["boundary"]["reserve_disable_capacity"](writer)
            compare(tmp / "parity", writer)
            native["main"](tmp, specialize)
