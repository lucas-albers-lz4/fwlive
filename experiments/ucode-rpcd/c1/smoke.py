#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Exercise the C1 overlay, installed C1 pair or submitted #1662 pair offline."""

import argparse
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
SCRIPTS = HERE.parents[2] / "scripts"
runner = runpy.run_path(str(SCRIPTS / "qemu-installed-native-smoke.py"))
digest = runner["digest"]
DRIVER = SCRIPTS / "lib/installed-native-guest.sh"


def insert(script, anchor, snippet):
    lines = script.splitlines(keepends=True)
    index, = [i for i, line in enumerate(lines) if line.startswith(anchor)]
    lines.insert(index + 1, (HERE / snippet).read_text())
    return "".join(lines)


def guest(submitted=False, *, installed=False, rebuilt=False, services=False):
    if sum((submitted, installed, rebuilt)) > 1:
        raise ValueError("select only one package profile")
    installed = installed or rebuilt
    if services and not installed:
        raise ValueError("service checks require the installed C1 pair")
    script = insert(DRIVER.read_text(), 'before=$(sha256sum /etc/config/firewall)', "transport.inc")
    # Keep the archived driver byte-identical. Gate all generated profiles
    # on session alone, since some probes require fwlive to be absent.
    script = insert(script, "login() {", "session.inc")
    backoff = '\t\tsleep "$attempt"'
    if script.count(backoff) != 1:
        raise ValueError("expected one login backoff")
    script = script.replace(backoff, '\t\tlogin_failure "$attempt"\n' + backoff)
    if submitted:
        return script
    # Inserts at the same anchor run in reverse order. Keep probes after
    # registration has restored the guard and obtained a fresh reader.
    if not installed:
        script = insert(script, 'sha256sum -c "$work/installed"', "discovery.inc")
    if services:
        script = insert(script, 'sha256sum -c "$work/installed"', "services.inc")
    script = insert(script, 'sha256sum -c "$work/installed"', "registration.inc")

    # Change APK identity only. The libexec directory is unchanged.
    for old, new in [
        ("absent fwlive-poll-runtime", "absent luci-lib-fwlive"),
        ("revision fwlive-poll-runtime", "revision luci-lib-fwlive"),
        ("poll-owner.uc:50)", "poll-filter-worker.uc:50)"),
        ('[ "$(cat "$work/calls")" = "$expected" ]',
         'if [ "$expected" = logging_status ]; then return 0; fi\n\t[ "$(cat "$work/calls")" = "$expected" ]'),
    ]:
        if old not in script:
            raise ValueError(old)
        script = script.replace(old, new)
    for anchor, snippet in [("revision luci-app-fwlive", "installed.inc" if installed else "overlay.inc"),
                            ('umount "$bin"', "lifetime.inc"),
                            ("neither=$(login neither)", "negative.inc")]:
        script = insert(script, anchor, snippet)
    if rebuilt:
        script = insert(script, "echo 'PASS installed C1 paths and modes'", "rebuilt.inc")
    return script


def stage(args, work):
    fixture = work / "stage"
    fixture.mkdir()
    installed = args.installed or args.rebuilt
    version = "1-r6" if installed else "1-r5"
    (fixture / "versions").write_text(f"0.1.67-r1\n{version}\n")
    pins = HERE / f"{args.arch}.sha256"
    if args.submitted or installed:
        arch = {"x86_64": "x86", "aarch64_generic": "arm"}[args.arch]
        evidence = SCRIPTS.parent / "docs/evidence"
        if args.rebuilt:
            pins = evidence / "issue-1667" / f"rebuilt-{arch}.sha256"
        elif args.installed:
            pins = evidence / "issue-1667" / f"pair-{arch}.sha256"
        else:
            pins = evidence / "issue-1662" / f"smoke-{arch}.sha256"
    for line in pins.read_text().splitlines():
        expected, name = line.split()
        target = fixture / name
        if name == "guest.sh":
            # Check the original reference driver before adding the common probes.
            target = DRIVER
        elif name != "versions":
            source = args.feed
            if name.startswith("base/"):
                source = args.base
            elif name.startswith("feed/"):
                source /= "25.12/all"
            target.parent.mkdir(exist_ok=True)
            shutil.copyfile(source / target.name, target)
        if digest(target) != expected:
            raise ValueError(name)
    (fixture / "guest.sh").write_text(guest(
        args.submitted, installed=args.installed, rebuilt=args.rebuilt, services=args.services))
    if not (args.submitted or installed):
        for name in ["fwlive", "entry.uc", "dispatcher.uc", "admission.uc", "policy.uc", "hot.uc", "wan.sh"]:
            shutil.copyfile(HERE / name, fixture / name)
    manifest = "".join(f"{digest(f)}  {f.relative_to(fixture)}\n"
                       for f in sorted(fixture.rglob("*")) if f.is_file())
    (fixture / "SHA256SUMS").write_text(manifest)
    (args.results / "SHA256SUMS").write_text(manifest)
    subprocess.run(["mkfs.ext4", "-q", "-d", "stage", "fixture.ext4", "16M"], cwd=work, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=runner["IMAGES"])
    for name in ["image", "base", "feed", "results"]:
        parser.add_argument(name, type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--installed", action="store_true", help="use the #1667 C1 pair without the overlay")
    mode.add_argument("--rebuilt", action="store_true", help="use the #1685 corrected C1 pair without an overlay")
    mode.add_argument("--submitted", action="store_true", help="use the #1662 pair without the overlay")
    parser.add_argument("--tcg", action="store_true", help="software emulation for x86 functional checks")
    parser.add_argument("--services", action="store_true", help="test service recovery with --installed or --rebuilt")
    args = parser.parse_args()
    if args.services and not (args.installed or args.rebuilt):
        parser.error("--services requires --installed or --rebuilt")
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        image = work / "base.img"
        shutil.copyfile(args.image, image)
        if digest(image) != runner["IMAGES"][args.arch]:
            raise ValueError("unexpected image")
        stage(args, work)
        runner["boot"](args.arch, "optional", work, args.results, tcg=args.tcg)


if __name__ == "__main__":
    main()
