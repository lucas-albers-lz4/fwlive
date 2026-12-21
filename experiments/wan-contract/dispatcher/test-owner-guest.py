#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Install a private revision-2 owner pair on a disposable OpenWrt 25.12.5 guest."""

import argparse
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
ARCHES = ("x86_64", "aarch64_generic")


def guest(both_timeout, reorder_recovery=False, lists=False, upgrade=False):
    # Share the board, read-only mount, package plan and nft assertions
    # with the archived upgrade lab, without touching its inputs or tests.
    source = (HERE.parent / "c1-apk-guest.sh").read_text()
    setup, boundary, _ = source.partition("\ninstall_pair older Installing\n")
    if not boundary:
        raise ValueError("C1 guest setup changed")
    for old, new in (
        ("for feed in older newer;", "for feed in older newer;" if upgrade else "for feed in newer;"),
        ("newer) version=0.1.68-r1; revision=1-r7", "newer) version=0.1.69-r2; revision=1-r9"),
    ):
        if setup.count(old) != 1:
            raise ValueError(f"unexpected guest setup for {old}")
        setup = setup.replace(old, new)
    if lists:
        setup += "\ndense_lists=1"
    if reorder_recovery:
        setup += "\nreorder_recovery=1"
    return setup + f"\nboth_timeout={int(both_timeout)}\n. ./owner-cases.sh\n"


def stage(args, work, runner):
    digest = runner["digest"]
    image = work / "base.img"
    shutil.copyfile(args.image, image)
    if digest(image) != runner["IMAGES"][args.arch]:
        raise ValueError("unexpected raw OpenWrt image")
    fixture = work / "stage"
    fixture.mkdir()
    pins = ROOT / "docs/evidence/issue-1664" / f"{args.arch}.sha256"
    records = pins.read_text().splitlines()
    for name in ("packages.adb", "ucode-mod-resolv-2026.07.09~b885dd0f-r5.apk"):
        target = fixture / "base" / name
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(args.base / name, target)
        if f"{digest(target)}  base/{name}" not in records:
            raise ValueError(f"unrecognized base file {name}")
    if args.upgrade_from:
        older = fixture / "older"
        older.mkdir()
        for name in ("fwlive-feed.rsa.pub", "packages.adb", "luci-app-fwlive-0.1.67-r1-noarch.apk",
                     f"luci-lib-fwlive-1-r6-{args.arch}.apk"):
            target = older / name
            source = args.upgrade_from if name.endswith(".pub") else args.upgrade_from / "25.12/all"
            shutil.copyfile(source / name, target)
            if f"{digest(target)}  older/{name}" not in records:
                raise ValueError(f"unexpected upgrade input {name}")
    if args.public_from:
        public = fixture / "public"
        public.mkdir()
        hashes = (HERE / "public-0.1.69.sha256").read_text().splitlines()
        for name in ("fwlive-feed.rsa.pub", "packages.adb", "luci-app-fwlive-0.1.69-r1-noarch.apk",
                     f"fwlive-poll-runtime-1-r7-{args.arch}.apk"):
            source = args.public_from if name.endswith(".pub") else args.public_from / "25.12/all"
            shutil.copyfile(source / name, public / name)
            if f"{digest(public / name)}  {name}" not in hashes:
                raise ValueError(f"unexpected public package input {name}")
    # Same package versions can leave the old app installed on a feed switch.
    # Exercise an actual upgrade with a private revision of the candidate.
    app = "luci-app-fwlive-0.1.69-r2-noarch.apk"
    index = fixture / "newer"
    index.mkdir()
    for name in (
        "fwlive-feed.rsa.pub",
        "packages.adb",
        app,
        f"luci-lib-fwlive-1-r9-{args.arch}.apk",
    ):
        shutil.copyfile(args.feed / name, index / name)
    if digest(index / "fwlive-feed.rsa.pub") != args.key_sha256:
        raise ValueError("public signing key fingerprint mismatch")
    if digest(index / app) != args.app_sha256:
        raise ValueError("unexpected private application")
    if digest(index / f"luci-lib-fwlive-1-r9-{args.arch}.apk") != args.lib_sha256:
        raise ValueError("unexpected private runtime")
    (fixture / "guest.sh").write_text(
        guest(args.both_timeout, args.reorder_recovery, args.budget == "lists", bool(args.upgrade_from))
    )
    case = "owner-reorder.sh" if args.reorder or args.reorder_recovery else "owner-cases.sh"
    if args.upgrade_from:
        case = "owner-upgrade.sh"
    if args.public_from:
        case = "owner-public.sh"
        if args.pin_runtime:
            (fixture / "pin-runtime").touch()
    if args.budget:
        case = "owner-budget.sh"
        script = "owner-recovery.sh" if args.budget == "recovery" else "owner-dense.sh"
        shutil.copyfile(HERE / script, fixture / script)
    shutil.copyfile(HERE / case, fixture / "owner-cases.sh")
    if args.reorder or args.reorder_recovery:
        for script in ("observe-intent.uc", "guest-observe.uc", "test-observe-intent.uc"):
            shutil.copyfile(HERE / script, fixture / script)
    manifest = "".join(
        f"{digest(path)}  {path.relative_to(fixture)}\n"
        for path in sorted(fixture.rglob("*"))
        if path.is_file()
    )
    (fixture / "SHA256SUMS").write_text(manifest)
    (args.results / "SHA256SUMS").write_text(manifest)
    subprocess.run(["mkfs.ext4", "-q", "-d", "stage", "fixture.ext4", "16M"], cwd=work, check=True)


def verify_budget(results, mode):
    log = (results / "wan-transitions.log").read_bytes().splitlines()
    expected = [b"PASS independent removal after oversized refusal"]
    if mode in ("dense", "lists"):
        expected = [f"PASS {mode} recovery and applied rule counts".encode()]
    elif mode == "recovery":
        expected.extend([b"PASS 512 KiB recovery, staged limit, compensation and retry",
                         b"PASS explicit retry after interrupted 512 KiB disable",
                         b"PASS explicit retry after interrupted 512 KiB rollback",
                         b"PASS rollback growth refused and operator import preserved"])
    for line in expected:
        if line not in log:
            raise ValueError(f"missing {mode} evidence: {line!r}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=ARCHES)
    parser.add_argument("image", type=Path)
    parser.add_argument("base", type=Path, help="archived OpenWrt base index and resolver APK")
    parser.add_argument("feed", type=Path, help="private signed index, public key and APKs")
    parser.add_argument("results", type=Path)
    parser.add_argument("--key-sha256", required=True)
    parser.add_argument("--app-sha256", required=True)
    parser.add_argument("--lib-sha256", required=True)
    modes = parser.add_mutually_exclusive_group()
    parser.add_argument("--pin-runtime", action="store_true",
                        help="exercise a manual runtime pin before the public feed transition")
    modes.add_argument("--public-from", type=Path, help="signed public 0.1.69 feed root")
    modes.add_argument("--upgrade-from", type=Path, help="pinned 0.1.67 C1 feed root")
    modes.add_argument("--budget", choices=("recovery", "dense", "lists"),
                       help="check normalization limits and independent recovery on a private pair")
    modes.add_argument("--reorder-recovery", action="store_true",
                       help="interrupt Disable starting from a 512 KiB input before reversing reloads")
    modes.add_argument("--reorder", action="store_true",
                       help="interrupt two owners before service locking and release in reverse order")
    modes.add_argument(
        "--both-timeout",
        action="store_true",
        help="also let the second call time out and restart rpcd before releasing fw4",
    )
    parser.add_argument("--kvm", action="store_true")
    args = parser.parse_args()
    if args.pin_runtime and not args.public_from:
        parser.error("--pin-runtime requires --public-from")
    if args.kvm and args.arch != "x86_64":
        parser.error("--kvm requires x86_64")
    runner = runpy.run_path(str(ROOT / "scripts/qemu-installed-native-smoke.py"))
    os.umask(0o077)
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory(prefix="fwlive-owner-") as directory:
        work = Path(directory)
        stage(args, work, runner)
        # Extend only the host observation window. Leave rpcd and the
        # caller deadlines intact during long, emulated service reloads.
        timeout = 1200 if args.budget in ("dense", "lists") else 300
        runner["boot"](args.arch, "wan-transitions", work, args.results, tcg=not args.kvm,
                       script_timeout=timeout)
        if args.budget:
            verify_budget(args.results, args.budget)
        if args.reorder_recovery:
            log = (args.results / "wan-transitions.log").read_bytes().splitlines()
            if b"PASS interrupted Disable committed from 512 KiB" not in log:
                raise ValueError("missing interrupted recovery evidence")


if __name__ == "__main__":
    main()
