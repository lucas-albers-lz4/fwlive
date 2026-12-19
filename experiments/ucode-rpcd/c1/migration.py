#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Replay public v0.1.67 -> private #1665 -> public on one disposable 25.12.5 guest."""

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


def pinned(source, target, expected):
    target.parent.mkdir(exist_ok=True)
    shutil.copyfile(source, target)
    if digest(target) != expected:
        raise ValueError(f"unexpected digest for {source}")


def stage(args, work):
    pinned(args.image, work / "base.img", runner["IMAGES"][args.arch])
    fixture = work / "stage"
    fixture.mkdir()
    # Reuse the C1 base and renamed package pins, without any dispatcher overlay.
    sources = {fixture: args.private, fixture / "base": args.base, fixture / "feed": args.private / "25.12/all"}
    for line in (HERE / f"{args.arch}.sha256").read_text().splitlines():
        expected, name = line.split()
        target = fixture / name
        if name == "versions":
            target.write_text("0.1.67-r1\n1-r5\n")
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
    parser.add_argument("private", type=Path, help="archived #1665 feed root")
    parser.add_argument("results", type=Path, help="new private results directory")
    args = parser.parse_args()
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory(prefix="fwlive-migration-") as tmp:
        work = Path(tmp)
        stage(args, work)
        (args.results / "inputs.txt").write_text(
            f"OpenWrt 25.12.5 {args.arch} {runner['IMAGES'][args.arch]}\n"
            f"driver {digest(Path(__file__))}\nrunner {digest(RUNNER)}\n")
        runner["boot"](args.arch, "migration", work, args.results, tcg=True)


if __name__ == "__main__":
    main()
