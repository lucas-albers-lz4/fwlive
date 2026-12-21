#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Run the forecast against stock libuci in pinned disposable x86-64 guests."""

import argparse
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
runner = runpy.run_path(str(HERE.parents[2] / "scripts/qemu-installed-native-smoke.py"))
IMAGES = {
    "23.05.5": "7630d6562dbf09dda0953692577f73a22c6783281934f5b04324dc8a383af6ef",
    "24.10.8": "57cc805b03b3f2474e74e9042b3c291f45f11f9f0c11c0802c4acf22d6148f86",
    "25.12.5": runner["IMAGES"]["x86_64"],
}

GUEST = """#!/bin/sh
set -eu
[ "$1" = --disposable-qemu ] && [ "$2" = x86_64 ] && [ "$3" = serializer ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
. /etc/openwrt_release
[ "$DISTRIB_RELEASE" = '@VERSION@' ]
mkdir /tmp/size-trial /tmp/size-trial/delta
ucode -S ./test-serializer.uc
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", choices=IMAGES)
    parser.add_argument("image", type=Path)
    parser.add_argument("results", type=Path)
    parser.add_argument("--tcg", action="store_true")
    args = parser.parse_args()
    args.results.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        image = work / "base.img"
        shutil.copyfile(args.image, image)
        if runner["digest"](image) != IMAGES[args.version]:
            raise ValueError("unexpected guest image")
        stage = work / "stage"
        stage.mkdir()
        for name in ("test-serializer.uc", "projected-size.uc"):
            shutil.copyfile(HERE / name, stage / name)
        (stage / "guest.sh").write_text(GUEST.replace("@VERSION@", args.version))
        subprocess.run(["mkfs.ext4", "-q", "-d", "stage", "fixture.ext4", "16M"], cwd=work, check=True)
        runner["boot"]("x86_64", "serializer", work, args.results, tcg=args.tcg)


if __name__ == "__main__":
    main()
