#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise the locally exported app and host-installed LuCI library together."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

RUNTIME = Path("/usr/libexec/fwlive-poll-runtime")


def install(pair, work):
    root = work / "root"
    shutil.copytree(pair / "applications/luci-app-fwlive/root", root)
    (work / "build").mkdir()
    (work / "rules.mk").touch()
    shutil.copyfile(Path(__file__).parent / "fixtures/fwlive-package.mk", work / "package.mk")
    subprocess.run([
        "make", "-s", "-C", pair / "libs/luci-lib-fwlive", f"TOPDIR={work}",
        f"INCLUDE_DIR={work}", f"PKG_BUILD_DIR={work}/build", f"DESTDIR={root}",
        "CONFIG_USE_APK=y", "expected_extra=!fwlive-poll-runtime (>=0)", "check",
    ], check=True)
    return root


def script(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("#!/bin/sh\nset -eu\n" + body + "\n")
    path.chmod(0o755)


def sandbox(root):
    cmd = [
        "bwrap", "--unshare-all", "--die-with-parent", "--uid", "0", "--gid", "0",
        "--clearenv", "--ro-bind", root / "usr/libexec", "/usr/libexec",
        "--ro-bind", root / "bin/ubus", "/bin/ubus", "--ro-bind", "/bin/sh", "/bin/sh",
        "--ro-bind", "/lib", "/lib", "--proc", "/proc", "--dev", "/dev",
        "--tmpfs", "/var", "--dir", "/var/run", "--chdir", "/",
    ]
    if Path("/lib64").exists():
        cmd.extend(["--ro-bind", "/lib64", "/lib64"])
    return cmd


def guard_boundary(root):
    # Only the fixture's ubus exists in this namespace. Observe the request
    # itself so a missing executable cannot count as successful validation.
    script(root / "bin/ubus", """
[ "$#" = 6 ] && [ "$1 $2 $3 $4 $5" = "-t 5 call log read" ] || exit 90
printf '%s' "$6"
""")
    for lines, status in [(2000, 0), (2001, 125)]:
        # Keep the shell alive as the guard's direct parent.
        cmd = sandbox(root) + [
            "/bin/sh", "-c", '"$0" source "$$" "$1"; exit $?', RUNTIME / "guard", str(lines),
        ]
        p = subprocess.run(cmd, capture_output=True, timeout=10)
        assert p.returncode == status and not p.stderr, (lines, p.returncode, p.stdout, p.stderr)
        if lines == 2000:
            assert json.loads(p.stdout) == {"lines": 2000, "stream": False}, p.stdout
        else:
            assert not p.stdout, p.stdout
    print("PASS installed guard forwards 2000 lines and refuses 2001 before ubus")


def marker_handoffs(root):
    runtime = root / RUNTIME.relative_to("/")
    ucode = Path(os.environ["UCODE_BIN"]).resolve(strict=True)
    lib = Path(os.environ["UCODE_MODULE_DIR"]).resolve(strict=True).parent

    # The real guard requires rpcd as its parent. Substitute that handoff and
    # the worker endpoints only in the private installation. Keep both marker
    # readers, the policy, admission and the installed markers intact.
    for worker in ("guard", "reader-rules", "poll-owner.uc"):
        assert (runtime / worker).is_file(), worker
    script(runtime / "guard", 'exec /usr/bin/ucode -L /modules -S /usr/libexec/fwlive-poll/fwlive.uc "$@"')
    script(runtime / "reader-rules", "echo rules-worker")
    (runtime / "poll-owner.uc").write_text("print('poll-worker ', ARGV[0]);\n")
    (root / "modules").mkdir()
    (root / "modules/ubus.uc").write_text("""
return { connect: () => ({ call: () => ({ access: true }) }) };
""")
    cmd = sandbox(root) + [
        "--ro-bind", ucode, "/usr/bin/ucode", "--ro-bind", lib, lib,
        "--ro-bind", root / "modules", "/modules", "/usr/libexec/rpcd/fwlive", "call",
    ]
    request = json.dumps({"ubus_rpc_session": "a" * 32, "addresses": ["2001"]}).encode()

    def call(method, status):
        p = subprocess.run([*cmd, method], input=request if method == "poll" else b"{}",
                           capture_output=True, timeout=10)
        assert p.returncode == status and not p.stderr, (method, p.returncode, p.stdout, p.stderr)
        return p.stdout

    reply = call("rules", 0)
    assert reply == b"rules-worker\n", reply
    reply = call("poll", 0)
    assert reply == b"poll-worker 2000", reply
    print("PASS exported launcher and dispatcher reach rules and poll workers with installed markers")

    # Each missing marker must also stop its own handoff.
    for marker, method, status in [
        ("abi-1", "rules", 125),
        ("peers-1", "rules", 124),
        ("poll-native-1", "poll", 0),
    ]:
        saved = (runtime / marker).rename(runtime / "saved")
        reply = call(method, status)
        if method == "poll":
            assert json.loads(reply) == {"log": [], "error": "poll_runtime_mismatch"}, reply
        else:
            assert not reply, (marker, reply)
        saved.rename(runtime / marker)
    print("PASS missing ABI, peer and poll markers prevent the corresponding handoff")


def main():
    if not __debug__:
        sys.exit("Native pair tests require Python assertions")
    pair = Path(sys.argv[1]).resolve(strict=True)
    assert (pair / "LOCAL-ONLY").read_text().startswith("Local build fixture only.")
    with tempfile.TemporaryDirectory(prefix="fwlive-pair-") as tmp:
        root = install(pair, Path(tmp))
        guard_boundary(root)
        marker_handoffs(root)


if __name__ == "__main__":
    main()
