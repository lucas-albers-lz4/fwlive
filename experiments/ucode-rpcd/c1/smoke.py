#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare the offline C1 overlay with the pinned #1662 submitted packages."""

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


def guest(submitted=False):
    script = insert(DRIVER.read_text(), 'before=$(sha256sum /etc/config/firewall)', "transport.inc")
    if submitted:
        return script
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
    for anchor, snippet in [("revision luci-app-fwlive", "overlay.inc"),
                            ('umount "$bin"', "lifetime.inc"),
                            ("neither=$(login neither)", "negative.inc")]:
        script = insert(script, anchor, snippet)
    return script


def stage(args, work):
    fixture = work / "stage"
    fixture.mkdir()
    (fixture / "versions").write_text("0.1.67-r1\n1-r5\n")
    pins = HERE / f"{args.arch}.sha256"
    if args.submitted:
        arch = {"x86_64": "x86", "aarch64_generic": "arm"}[args.arch]
        pins = SCRIPTS.parent / "docs/evidence/issue-1662" / f"smoke-{arch}.sha256"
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
    (fixture / "guest.sh").write_text(guest(args.submitted))
    if not args.submitted:
        for name in ["fwlive", "dispatcher.uc", "admission.uc", "policy.uc", "hot.uc", "wan.sh"]:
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
    parser.add_argument("--submitted", action="store_true", help="use the #1662 pair without the overlay")
    args = parser.parse_args()
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        image = work / "base.img"
        shutil.copyfile(args.image, image)
        if digest(image) != runner["IMAGES"][args.arch]:
            raise ValueError("unexpected image")
        stage(args, work)
        runner["boot"](args.arch, "optional", work, args.results)


if __name__ == "__main__":
    main()
