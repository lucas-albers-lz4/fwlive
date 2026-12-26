#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare one extracted package's ucode files with the checked-out Git tree."""

import argparse
from pathlib import Path, PurePosixPath
import subprocess

ROOT = Path(__file__).resolve().parents[1]
APP = PurePosixPath("openwrt-feed/luci-app-fwlive")
RUNTIME = PurePosixPath("openwrt-feed/fwlive-poll-runtime/files")
C1 = PurePosixPath("experiments/ucode-rpcd/c1")
LIBEXEC = PurePosixPath("usr/libexec")
POLL = LIBEXEC / "fwlive-poll"
WAN = LIBEXEC / "fwlive-wan-native"
PRIVATE = LIBEXEC / "fwlive-poll-runtime"
APP_ROOT = ((APP / "root", PurePosixPath(".")),)
LEGACY = ((APP / "legacy", LIBEXEC),)
CELLS = {
    "23.05": APP_ROOT + LEGACY,
    "24.10": APP_ROOT + LEGACY,
    "25.12-app": APP_ROOT + (
        (APP / "current/wan", WAN),
        (APP / "current", POLL),
    ),
    "25.12-runtime": ((RUNTIME, PRIVATE),),
    # The local LuCI pair has its own dispatcher and WAN owner. Select
    # shared files explicitly so a feed module cannot mask an omitted owner.
    "native-app": (
        (PurePosixPath("native/luci-app-fwlive/root"), PurePosixPath(".")),
        (APP / "root" / LIBEXEC / "fwlive-logging-status.uc", LIBEXEC / "fwlive-logging-status.uc"),
        (APP / "current/poll-window.uc", POLL / "poll-window.uc"),
        *((APP / "current/wan" / name, WAN / name) for name in (
            "direct.uc", "installed-map.uc", "lifecycle.uc", "lock.uc", "state.uc",
        )),
        (C1 / "entry.uc", POLL / "fwlive.uc"),
        (C1 / "admission.uc", POLL / "admission.uc"),
        (C1 / "policy.uc", POLL / "policy.uc"),
    ),
    "native-runtime": ((RUNTIME, PRIVATE), (C1 / "hot.uc", PRIVATE / "hot.uc")),
}


def git(*args):
    return subprocess.check_output(["git", "-C", ROOT, *args])


def expected_modules(cell):
    expected = {}
    prefixes = CELLS[cell]
    required = {source for source, _ in prefixes if source.suffix == ".uc"}
    tree = git("ls-tree", "-rz", "HEAD", "--", *(str(source) for source, _ in prefixes))
    for row in tree.split(b"\0")[:-1]:
        fields, pathname = row.split(b"\t", 1)
        source = PurePosixPath(pathname.decode())
        if source.suffix != ".uc":
            continue
        if cell == "23.05" and source == APP / "legacy/fwlive-log-file.uc":
            continue
        mode, kind, blob = fields.decode().split()
        if kind != "blob" or mode not in ("100644", "100755"):
            raise ValueError(f"Expected an ordinary source file: {source}")
        prefix, destination = next(pair for pair in prefixes if source.is_relative_to(pair[0]))
        path = destination / source.relative_to(prefix)
        if path in expected:
            raise ValueError(f"Duplicate source projection at {path}")
        expected[path] = git("cat-file", "blob", blob)
        required.discard(source)
    if required:
        raise ValueError(f"Missing {cell} sources: {sorted(required)}")
    if not expected:
        raise ValueError(f"No committed ucode files for {cell}")
    if cell == "native-runtime":
        # Only the generated banner changes when the generator stays behind.
        spec = PRIVATE / "classify-spec.uc"
        license_line, banner, body = expected[spec].split(b"\n", 2)
        if not banner.startswith(b"// Generated from CLASSIFY_SPEC "):
            raise ValueError(f"Unexpected source banner at {spec}")
        expected[spec] = license_line + b"\n// Generated classifier snapshot.\n" + body
    return expected


def verify_payload(cell, root):
    expected = expected_modules(cell)
    actual = {path.relative_to(root): path for path in root.rglob("*.uc")}
    missing = expected.keys() - actual.keys()
    unexpected = actual.keys() - expected.keys()
    if missing or unexpected:
        raise ValueError(f"{cell} ucode paths differ (missing: {sorted(missing)}, unexpected: {sorted(unexpected)})")
    for name, blob in expected.items():
        path = actual[name]
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"{cell} payload contains a non-regular module at {name}")
        if path.read_bytes() != blob:
            raise ValueError(f"{cell} payload differs from Git at {name}")
    print(f"{cell} ucode payload matches Git ({len(expected)} modules)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cell", choices=CELLS)
    parser.add_argument("root", type=Path)
    args = parser.parse_args()
    try:
        verify_payload(args.cell, args.root)
    except ValueError as exc:
        parser.exit(1, f"{exc}\n")
