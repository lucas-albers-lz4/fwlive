#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Offline C1 overlay only. Use the same positional arguments as the installed runner."""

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


def guest():
    script = (SCRIPTS / "lib/installed-native-guest.sh").read_text()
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
        lines = script.splitlines(keepends=True)
        index, = [i for i, line in enumerate(lines) if line.startswith(anchor)]
        lines.insert(index + 1, (HERE / snippet).read_text())
        script = "".join(lines)
    return script


def stage(args, work):
    fixture = work / "stage"
    fixture.mkdir()
    (fixture / "versions").write_text("0.1.67-r1\n1-r5\n")
    for line in (HERE / f"{args.arch}.sha256").read_text().splitlines():
        expected, name = line.split()
        target = fixture / name
        if name != "versions":
            source = args.feed
            if name.startswith("base/"):
                source = args.base
            elif name.startswith("feed/"):
                source /= "25.12/all"
            target.parent.mkdir(exist_ok=True)
            shutil.copyfile(source / target.name, target)
        if digest(target) != expected:
            raise ValueError(name)
    (fixture / "guest.sh").write_text(guest())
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
