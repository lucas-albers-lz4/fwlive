#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Replay public -> private -> public on a disposable 25.12.5 guest."""

import argparse
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
RUNNER = HERE.parents[2] / "scripts/qemu-installed-native-smoke.py"
runner = runpy.run_path(str(RUNNER))
digest = runner["digest"]
PUBLIC = {
    "packages.adb": "dfa220869fcc752f39c7d392ac83789ec9ecb1f9f302c3fbc80118f9edaaabe4",
    "luci-app-fwlive-0.1.67-r1-noarch.apk": "c67c70a9f63b94194987d0de9becd915f342ac99f37dbaf85e9ee71a76ec4b18",
    "fwlive-poll-runtime-1-r5-x86_64.apk": "64b6caf1c9efcd715273487e184da7dcee29521c362786b06169bb8d81f8f37d",
    "fwlive-poll-runtime-1-r5-aarch64_generic.apk": "412d6eadc26f96175d303267e4a48710de9b5c497ddc154d23e4f2a312465b66",
}
C1_PRIVATE = {
    "packages.adb": "b3d9c5ace78e6fd1ffa380bea69d7450af92e0449cbb3397fe3daebcec55a0a8",
    "fwlive-feed.rsa.pub": "7638147f9a4a3a8633958c4c6d3f0ac987c1d79e025e4ad6f2dba965eb00bbb6",
    "luci-app-fwlive-0.1.67-r1-noarch.apk": "5bc15e16c6d0f84257126fd98b3f3dcfefedb3594b437f3009ad063cc8fcc062",
    "luci-lib-fwlive-1-r6-x86_64.apk": "2c5a7e9e569cac050da31157c3e16c769da0f7ae831c7d45b8686d7c35d470da",
    "luci-lib-fwlive-1-r6-aarch64_generic.apk": "2f19673bfc9c003f1c37b99783cfbce5640607654e43a7fe503a037ecdd8ad8c",
    "versions": "61fb03302b1579dca1c5a6ba7d5c93e9c1c8588ef379957a91679529052260bf",
}


def pinned(source, target, expected):
    target.parent.mkdir(exist_ok=True)
    shutil.copyfile(source, target)
    if digest(target) != expected:
        raise ValueError(f"unexpected digest for {source}")


def stage(args, work):
    pinned(args.image, work / "base.img", runner["IMAGES"][args.arch])
    fixture = work / "stage"
    fixture.mkdir()
    # Both private pairs use the same base archive. Load the installed packages only.
    sources = {fixture: args.private, fixture / "base": args.base, fixture / "feed": args.private / "25.12/all"}
    runtime = "1-r6" if args.c1 or args.rebuilt else "1-r5"
    pins = HERE / f"{args.arch}.sha256"
    if args.rebuilt:
        arch = {"x86_64": "x86", "aarch64_generic": "arm"}[args.arch]
        pins = HERE.parents[2] / "docs/evidence/issue-1667" / f"rebuilt-{arch}.sha256"
    for line in pins.read_text().splitlines():
        expected, name = line.split()
        if args.c1 and not name.startswith("base/"):
            name = name.replace("1-r5", runtime)
            expected = C1_PRIVATE[Path(name).name]
        target = fixture / name
        if name == "versions":
            target.write_text(f"0.1.67-r1\n{runtime}\n")
            if digest(target) != expected:
                raise ValueError("unexpected versions")
        else:
            pinned(sources[target.parent] / target.name, target, expected)
    key = "fwlive-feed.rsa.pub"
    pinned(args.public / key, fixture / "public" / key, runner["FEED_KEY"])
    for name in ["packages.adb", "luci-app-fwlive-0.1.67-r1-noarch.apk",
                 f"fwlive-poll-runtime-1-r5-{args.arch}.apk"]:
        pinned(args.public / "25.12/all" / name, fixture / "public" / name, PUBLIC[name])
    shutil.copyfile(HERE / "migration-guest.sh", fixture / "guest.sh")
    manifest = "".join(f"{digest(f)}  {f.relative_to(fixture)}\n"
                       for f in sorted(fixture.rglob("*")) if f.is_file())
    (fixture / "SHA256SUMS").write_text(manifest)
    (args.results / "SHA256SUMS").write_text(manifest)
    subprocess.run(["mkfs.ext4", "-q", "-d", "stage", "fixture.ext4", "16M"], cwd=work, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=runner["IMAGES"])
    parser.add_argument("image", type=Path, help="uncompressed ext4 combined image")
    parser.add_argument("base", type=Path, help="OpenWrt base APK index and resolver directory")
    parser.add_argument("public", type=Path, help="archived v0.1.67 feed root")
    parser.add_argument("private", type=Path, help="archived private feed root")
    parser.add_argument("results", type=Path, help="new private results directory")
    profile = parser.add_mutually_exclusive_group()
    profile.add_argument("--rebuilt", action="store_true", help="use the #1685 rebuild and reboot before removal")
    profile.add_argument("--c1", action="store_true", help="use the installed 1-r6 pair and reboot before removal")
    parser.add_argument("--kvm", action="store_true", help="use KVM for the x86 guest")
    args = parser.parse_args()
    if args.kvm and args.arch != "x86_64":
        parser.error("--kvm requires x86_64")
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory(prefix="fwlive-migration-") as tmp:
        work = Path(tmp)
        stage(args, work)
        (args.results / "inputs.txt").write_text(
            f"OpenWrt 25.12.5 {args.arch} {runner['IMAGES'][args.arch]}\n"
            f"driver {digest(Path(__file__))}\nrunner {digest(RUNNER)}\n")
        if args.c1 or args.rebuilt:
            runner["boot"](args.arch, "migration-prepare", work, args.results, tcg=not args.kvm, reboot=True)
            runner["boot"](args.arch, "migration-resume", work, args.results, tcg=not args.kvm, reuse_overlay=True)
        else:
            runner["boot"](args.arch, "migration", work, args.results, tcg=not args.kvm)


if __name__ == "__main__":
    main()
