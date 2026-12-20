#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Exercise pinned C1 WAN transitions in a disposable offline 25.12.5 guest."""

import argparse
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RUNNER = ROOT / "scripts/qemu-installed-native-smoke.py"
runner = runpy.run_path(str(RUNNER))
digest = runner["digest"]


def inputs(args):
    paths = {}
    for name in ("packages.adb", "ucode-mod-resolv-2026.07.09~b885dd0f-r5.apk"):
        paths[f"base/{name}"] = args.base / name
    key = "fwlive-feed.rsa.pub"
    for label, source, version, revision in (
        ("older", args.older, "0.1.67-r1", "1-r6"),
        ("newer", args.newer, "0.1.68-r1", "1-r7"),
    ):
        paths[f"{label}/{key}"] = source / key
        for name in ("packages.adb", f"luci-app-fwlive-{version}-noarch.apk",
                     f"luci-lib-fwlive-{revision}-{args.arch}.apk"):
            paths[f"{label}/{name}"] = source / "25.12/all" / name
    return paths


def stage(args, work):
    image = work / "base.img"
    shutil.copyfile(args.image, image)
    image_hash = digest(image)
    if image_hash != runner["IMAGES"][args.arch]:
        raise ValueError("unexpected raw OpenWrt image")
    fixture = work / "stage"
    manifest = ""
    for name, source in sorted(inputs(args).items()):
        target = fixture / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        manifest += f"{digest(target)}  {name}\n"
    pins = ROOT / "docs/evidence/issue-1664" / f"{args.arch}.sha256"
    if manifest != pins.read_text():
        raise ValueError(f"fixture differs from {pins}")
    guest = fixture / "guest.sh"
    shutil.copyfile(HERE / "c1-apk-guest.sh", guest)
    manifest += f"{digest(guest)}  guest.sh\n"
    (fixture / "SHA256SUMS").write_text(manifest)
    (args.results / "SHA256SUMS").write_text(manifest)
    (args.results / "inputs.txt").write_text(
        f"OpenWrt 25.12.5 {args.arch} {image_hash}\n"
        f"driver {digest(Path(__file__))}\nrunner {digest(RUNNER)}\n")
    subprocess.run(["mkfs.ext4", "-q", "-d", "stage", "fixture.ext4", "16M"], cwd=work, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=runner["IMAGES"])
    parser.add_argument("image", type=Path, help="official uncompressed ext4 combined image")
    parser.add_argument("base", type=Path, help="OpenWrt base APK index and resolver directory")
    parser.add_argument("older", type=Path, help="archived private 0.1.67-r1 C1 feed root")
    parser.add_argument("newer", type=Path, help="archived private 0.1.68-r1 C1 feed root")
    parser.add_argument("results", type=Path, help="new private results directory")
    parser.add_argument("--kvm", action="store_true", help="use KVM for the x86 guest")
    args = parser.parse_args()
    if args.kvm and args.arch != "x86_64":
        parser.error("--kvm requires x86_64")
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory(prefix="fwlive-wan-") as tmp:
        work = Path(tmp)
        stage(args, work)
        runner["boot"](args.arch, "wan-transitions", work, args.results, tcg=not args.kvm)


if __name__ == "__main__":
    main()
