#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Offline signed 25.12.5 smoke. Run each mode in a separate networkless overlay."""

import argparse
import hashlib
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

import pexpect


ROOT = Path(__file__).resolve().parents[1]
IMAGES = {
    "x86_64": "c1b1fd769b8c73562b5a12f14bde1593189035c72ace1a8d949eb155a59c2416",
    "aarch64_generic": "1ff8d521a6b72a547d5bb1f2ca47c125500f55aa969ed99f514e2b0435489bb8",
}
FEED_KEY = "e614c10edf92a9ae48810e0f90b9735673c8410b751e403756ddf3f2561f95a6"

PAIR_KEY = "faae2fd34f90fcab07fd0b40e7647e34d8d805ebf24689783be989bc4d5bffd5"
SAMPLER = "450c2159ae10ed0b7bc97ff4e1310940ef17ac0d7ea1ca29a4977999508b7948"
CELLS = {"short-128": ("128", "1"), "short-512": ("512", "2"), "long-128": ("128", "1")}


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def stage(args, work):
    # The submitted pair is immutable. Its manifest also pins the versions file.
    if args.issue_1662:
        versions = "0.1.67-r1\n1-r5\n"
    else:
        versions = subprocess.check_output(["bash", "-c", """
            source scripts/lib/feed-publish.sh
            [[ "$(feed_publish_apk_recipe_profile "$PWD")" == optional-install-if-v1 ]] || exit 1
            feed_publish_apk_recipe_version openwrt-feed/luci-app-fwlive/Makefile
            feed_publish_apk_recipe_version openwrt-feed/fwlive-poll-runtime/Makefile
        """], cwd=ROOT, text=True)
    app, runtime = versions.splitlines()
    fixture = work / "stage"
    fixture.mkdir()
    (fixture / "versions").write_text(versions)
    shutil.copyfile(ROOT / "scripts/lib/installed-native-guest.sh", fixture / "guest.sh")
    key = fixture / "fwlive-feed.rsa.pub"
    shutil.copyfile(args.feed / key.name, key)
    if digest(key) != (PAIR_KEY if args.issue_1662 else FEED_KEY):
        raise ValueError("unexpected fwlive feed key")
    for directory, source, packages in (
        ("base", args.base, [next_resolver(args.base)]),
        ("feed", args.feed / "25.12/all", [f"luci-app-fwlive-{app}-noarch.apk",
                                         f"fwlive-poll-runtime-{runtime}-{args.arch}.apk"]),
    ):
        (fixture / directory).mkdir()
        for name in ["packages.adb", *packages]:
            shutil.copyfile(source / name, fixture / directory / name)
    manifest = "".join(f"{digest(f)}  {f.relative_to(fixture)}\n"
                       for f in sorted(fixture.rglob("*")) if f.is_file())
    reference = ROOT / "docs/evidence/issue-1623" / f"{args.arch}.sha256"
    if args.issue_1662:
        target = {"x86_64": "x86", "aarch64_generic": "arm"}[args.arch]
        reference = ROOT / "docs/evidence/issue-1662" / f"smoke-{target}.sha256"
    if manifest != reference.read_text():
        raise ValueError(f"fixture differs from {reference}")
    if args.poll_cell:
        guest = ROOT / "experiments/ucode-rpcd-poll/guest"
        for src, name in [(args.sampler, "sampler"), (guest / "reply-memory.sh", "reply-memory.sh"),
                          (guest / "baseline-1662.sh", "poll.sh")]:
            shutil.copyfile(src, fixture / name)
            manifest += f"{digest(fixture / name)}  {name}\n"
        if digest(fixture / "sampler") != SAMPLER:
            raise ValueError("unexpected x86 sampler")
        (fixture / "sampler").chmod(0o755)
    (fixture / "SHA256SUMS").write_text(manifest)
    shutil.copyfile(fixture / "SHA256SUMS", args.results / "SHA256SUMS")
    subprocess.run(["mkfs.ext4", "-q", "-d", "stage", "fixture.ext4", "16M"], cwd=work, check=True)


def next_resolver(base):
    resolver, = base.glob("ucode-mod-resolv-*.apk")
    return resolver.name


def boot(arch, mode, work, results, *, tcg=False, reuse_overlay=False, reboot=False,
         script_timeout=300):
    if reuse_overlay:
        if not (work / "guest.qcow2").is_file():
            raise ValueError("no guest overlay to reboot")
    else:
        subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", "-F", "raw",
                        "-b", "base.img", "guest.qcow2"], cwd=work, check=True)
    ram, cpus = CELLS.get(mode, ("128", "1"))
    script = "poll.sh" if mode in CELLS else "guest.sh"
    if arch == "x86_64":
        machine, cpu = ("q35,accel=tcg", "max") if tcg else ("q35,accel=kvm", "host")
        command = ["qemu-system-x86_64", "-machine", machine, "-cpu", cpu, "-m", ram,
                   "-drive", "file=guest.qcow2,if=virtio,format=qcow2",
                   "-drive", "file=fixture.ext4,if=virtio,format=raw,readonly=on"]
    else:
        command = ["qemu-system-aarch64", "-machine", "virt", "-cpu", "cortex-a57", "-m", "512",
                   "-bios", "/usr/share/qemu-efi-aarch64/QEMU_EFI.fd",
                   "-drive", "if=none,id=os,file=guest.qcow2,format=qcow2",
                   "-device", "virtio-blk-device,drive=os",
                   "-drive", "if=none,id=fixture,file=fixture.ext4,format=raw,readonly=on",
                   "-device", "virtio-blk-device,drive=fixture"]
    command += ["-smp", cpus, "-display", "none", "-serial", "stdio", "-monitor", "none",
                "-nic", "none", "-no-reboot"]
    (results / "command.txt").write_text(shlex.join(command) + "\n")
    with (results / f"{mode}.log").open("w") as log, pexpect.spawn(
            command[0], command[1:], cwd=str(work), encoding="utf-8",
            codec_errors="replace", timeout=150) as guest:
        guest.logfile_read = log
        guest.expect_exact("Please press Enter to activate this console")
        guest.sendline("")
        guest.expect(r"root@[^\r\n]+:[^#\r\n]*# ")
        shutdown = 'if [ "$value" = 0 ]; then reboot; else poweroff; fi' if reboot else 'poweroff'
        guest.sendline(
            'for dev in vda vdb; do [ "$(cat /sys/block/$dev/ro)" = 1 ] && break; done; '
            '[ "$(cat /sys/block/$dev/ro)" = 1 ] && mkdir -p /mnt/fixture && '
            'mount -o ro "/dev/$dev" /mnt/fixture && '
            f"cd /mnt/fixture && sh ./{script} --disposable-qemu {arch} {mode}; "
            f'value=$?; printf "\\nSIX_RPC:%s\\n" "$value"; {shutdown}'
        )
        guest.expect(r"\r*\nSIX_RPC:(\d+)\r*\n", timeout=script_timeout)
        status = int(guest.match.group(1))
        guest.expect_exact("reboot: Restarting system" if reboot and status == 0 else "reboot: Power down")
        guest.expect(pexpect.EOF)
        guest.close()
        if status != 0 or guest.exitstatus != 0:
            raise SystemExit(f"{mode} failed; inspect {log.name}")
    print(f"PASS {arch} {mode}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arch", choices=IMAGES)
    parser.add_argument("image", type=Path, help="official uncompressed ext4 combined image")
    parser.add_argument("base", type=Path, help="OpenWrt base APK index and ucode-mod-resolv")
    parser.add_argument("feed", type=Path, help="signed feed root containing 25.12/all and public key")
    parser.add_argument("results", type=Path, help="new evidence directory")
    parser.add_argument("--issue-1662", action="store_true", help="pinned submitted mandatory pair")
    parser.add_argument("--poll-cell", choices=CELLS, help="measure three trials instead of smoke")
    parser.add_argument("--sampler", type=Path, help="pinned x86 poll sampler")
    args = parser.parse_args()
    if args.poll_cell or args.sampler:
        if not (args.issue_1662 and args.arch == "x86_64" and args.poll_cell and args.sampler):
            parser.error("poll requires --issue-1662 x86_64, --poll-cell and --sampler")
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory(prefix="fwlive-installed-") as tmp:
        work = Path(tmp)
        image = work / "base.img"
        shutil.copyfile(args.image, image)
        if digest(image) != IMAGES[args.arch]:
            raise ValueError("unexpected raw OpenWrt image")
        stage(args, work)
        (args.results / "inputs.txt").write_text(
            f"OpenWrt 25.12.5 {args.arch} {digest(image)}\nrunner {digest(Path(__file__))}\n")
        modes = ("optional",) if args.issue_1662 else ("standalone", "optional")
        for mode in ((args.poll_cell,) if args.poll_cell else modes):
            boot(args.arch, mode, work, args.results)
            (work / "guest.qcow2").unlink()


if __name__ == "__main__":
    main()
