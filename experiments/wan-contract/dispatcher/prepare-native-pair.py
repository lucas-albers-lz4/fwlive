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


def install_study(app):
    """Apply the reviewed fixes to this private copy before specializing recovery."""
    wave = runpy.run_path(str(HERE / "test-wave3.py"))
    recovery = runpy.run_path(str(HERE / "test-recovery.py"))
    root = app / "root"
    wave["overlay"](root)
    wave["install"](root, recovery["specialize"])
    for path in (
        "htdocs/luci-static/resources/fwlive/logging.js",
        "po/templates/luci-app-fwlive.pot",
    ):
        target = app / path
        blob = wave["SOURCE"] + ":openwrt-feed/luci-app-fwlive/" + path
        target.write_bytes(subprocess.check_output(["git", "cat-file", "blob", blob], cwd=HERE))
    # Retain the experiment-only notice for a failure before dispatch.
    wave["replace"](
        app / "htdocs/luci-static/resources/fwlive/logging.js",
        "case 'wan_logging_outcome_unknown':",
        """case 'wan_logging_unavailable':
			return _('The router could not start the WAN logging change.');
		case 'wan_logging_outcome_unknown':""",
    )


def prepare(source, destination, study=False, owner=False, stop=False):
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
        native["replace"](app / "Makefile", " fwlive-poll/wan.sh", "")
        if study or owner or stop:
            install_study(app)
            if owner or stop:
                worker = runpy.run_path(str(HERE / "test-owner-pipe.py"))
                worker["install"](root)
                if stop:
                    worker["allow_explicit_stop"](root)
        else:
            install_candidate(root)
            native["install"](root)
            scan["narrow"](root)
            scan["boundary"]["reserve_disable_capacity"](root)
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
    parser.add_argument(
        "--study", action="store_true", help="include WAN fixes and baseline-only commit"
    )
    parser.add_argument(
        "--owner", action="store_true", help="run study toggles in a separate ucode worker"
    )
    parser.add_argument(
        "--stop",
        action="store_true",
        help="also test explicit Disable for empty binding entries on the owner layout",
    )
    args = parser.parse_args()
    prepare(args.source, args.destination, args.study, args.owner, args.stop)
