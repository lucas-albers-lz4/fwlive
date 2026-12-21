#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Assemble the filtered WAN layout in a new, private copy of a C1 lab pair."""

import argparse
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

from candidate import install_candidate

HERE = Path(__file__).resolve().parent
SOURCE = "4d10c09529a51e6971467d1fcbb2e3dafeafda27"


def prepare(source, destination):
    if not __debug__:
        raise RuntimeError("fixture transformations require assertions")
    source = source.resolve(strict=True)
    if (source / "LOCAL-ONLY").read_text().strip() != (
        "Local build fixture only. Do not deploy or publish. Source " + SOURCE
    ):
        raise ValueError("expected the private simplified C1 export")
    if destination.exists() or destination.is_symlink():
        raise FileExistsError(destination)
    if destination.resolve().is_relative_to(source):
        raise ValueError("destination must be outside the source")
    if any(p.is_symlink() for p in source.rglob("*")):
        raise ValueError("use an unpacked tree without symlinks")
    scan = runpy.run_path(str(HERE / "test-zone-scan.py"))
    native = scan["native"]
    # Keep a failed assembly out of the requested output directory.
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        pair = Path(tmp) / "pair"
        shutil.copytree(source, pair)
        app = pair / "applications/luci-app-fwlive"
        root = app / "root"
        install_candidate(root)
        native["install"](root)
        scan["narrow"](root)
        scan["boundary"]["reserve_disable_capacity"](root)
        native["replace"](app / "Makefile", " fwlive-poll/wan.sh", "")
        subprocess.run(
            ["patch", "--batch", "--fuzz=0", "-p1", "-i", HERE / "logging-notice.patch"],
            cwd=app / "htdocs/luci-static/resources/fwlive",
            check=True,
        )
        shutil.copytree(pair, destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    prepare(args.source, args.destination)
