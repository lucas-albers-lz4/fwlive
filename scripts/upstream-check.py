#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare a local package pair with two committed LuCI trees. Never apply changes."""

import argparse
import json
import os
import re
import stat
import subprocess
import sys
from pathlib import Path

BASELINE = Path(__file__).with_name("upstream-baseline.json")
APP = "applications/luci-app-fwlive"
PACKAGES = (APP, "libs/luci-lib-fwlive")


def git(repo, *args):
    # A hook's repository settings can override -C even for read-only commands.
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    return subprocess.check_output(["git", "--no-replace-objects", "-C", repo, *args], env=env)


def oid(value):
    if not isinstance(value, str) or not re.fullmatch("[0-9a-f]{40}", value):
        raise ValueError(f"expected a full Git object ID, got {value!r}")
    return value


def committed(repo, revision, expected=None):
    commit = git(repo, "rev-parse", "--verify", "--end-of-options", revision + "^{commit}").decode().strip()
    print(f"{'baseline' if expected else 'LuCI'} commit {oid(commit)}")
    files = {}
    for package in PACKAGES:
        tree = git(repo, "rev-parse", "--verify", f"{commit}:{package}").decode().strip()
        if expected and tree != oid(expected[package]):
            raise ValueError(f"baseline tree mismatch for {package}")
        for entry in git(repo, "ls-tree", "-rz", tree).split(b"\0"):
            if not entry:
                continue
            meta, path = entry.split(b"\t", 1)
            mode, kind, blob = meta.decode().split()
            if kind != "blob" or mode not in ("100644", "100755"):
                raise ValueError(f"unsupported Git entry in {package}: {path!r}")
            files[package + "/" + os.fsdecode(path)] = (mode, blob)
        if package + "/Makefile" not in files:
            raise ValueError(f"missing {package}/Makefile at {commit}")
    return files


def candidate(root, repo):
    marker = root / "LOCAL-ONLY"
    if marker.is_symlink() or not marker.is_file():
        raise ValueError("expected a --local-native export with LOCAL-ONLY")
    source = re.fullmatch(r"Local build fixture only\. Do not deploy or publish\. Source ([0-9a-f]{40})\n",
                          marker.read_text())
    if not source:
        raise ValueError("invalid LOCAL-ONLY source marker")
    print(f"candidate source {source[1]}")
    files = {}

    def visit(directory):
        for path in directory.iterdir():
            mode = path.lstat().st_mode
            if stat.S_ISDIR(mode):
                visit(path)
            elif stat.S_ISREG(mode):
                files[path.relative_to(root).as_posix()] = "100755" if mode & stat.S_IXUSR else "100644"
            else:
                raise ValueError(f"unsupported candidate file {path}")

    for package in PACKAGES:
        directory = root / package
        if directory.parent.is_symlink() or directory.is_symlink():
            raise ValueError(f"unexpected link for {package}")
        visit(directory)
        if package + "/Makefile" not in files:
            raise ValueError(f"missing {package}/Makefile in export")

    paths = [root / path for path in files]
    blobs = git(repo, "hash-object", "--no-filters", "--", *paths).decode().splitlines()
    return {path: (files[path], blob) for path, blob in zip(files, blobs, strict=True)}


def compare(base, upstream, local):
    blocked = False
    total = 0
    for path in sorted(base.keys() | upstream.keys() | local.keys()):
        old, theirs, ours = base.get(path), upstream.get(path), local.get(path)
        # The exporter deliberately leaves Weblate catalogs out of the pair.
        if re.fullmatch(APP + r"/po/(?!templates/)[^/]+/[^/]+\.po", path):
            if ours is not None:
                raise ValueError(f"unexpected locale in export: {path!r}")
            print(f"preserve Weblate state {path!r}")
            continue
        total += 1
        if old == ours == theirs:
            continue
        if ours == theirs:
            label = "already incorporated"
        elif old == theirs:
            label = "candidate only"
        else:
            label = "upstream only" if old == ours else "conflict"
            blocked = True
        print(f"{label}: {path!r}")
    print(f"Compared {total} paths. " + ("Reconcile before updating." if blocked else "No unresolved LuCI edits."))
    return int(blocked)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--luci-tree", type=Path, required=True, help="local LuCI Git repository")
    parser.add_argument("--luci-ref", required=True, help="reviewed commit or ref (working files are ignored)")
    parser.add_argument("--pair", type=Path, required=True, help="fresh --local-native export")
    args = parser.parse_args()
    record = json.loads(BASELINE.read_text())
    print(f"submission v{record['source_version']} from {oid(record['source_commit'])}")
    if set(record["packages"]) != set(PACKAGES):
        raise ValueError("baseline must identify both packages")
    repo = args.luci_tree.resolve(strict=True)
    base = committed(repo, oid(record["luci_commit"]), record["packages"])
    upstream = committed(repo, args.luci_ref)
    return compare(base, upstream, candidate(args.pair.resolve(strict=True), repo))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, TypeError, KeyError, subprocess.CalledProcessError) as error:
        print(f"Cannot compare packages: {error}", file=sys.stderr)
        sys.exit(2)
