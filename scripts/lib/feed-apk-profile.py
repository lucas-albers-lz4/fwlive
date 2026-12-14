#!/usr/bin/env python3
"""Check that each optional APK archive matches its signed index record."""
import argparse
import json
from pathlib import Path
import re
import sys

APP = "luci-app-fwlive"
RUNTIME = "fwlive-poll-runtime"
TRANSLATIONS = {f"luci-i18n-fwlive-{locale}" for locale in ("de", "ru", "zh-cn")}
ARCHES = ("x86_64", "aarch64_generic")
ARCHIVE_SPEC = "${name}-${version}-${arch}.apk"


def index_metadata(data, app_version, runtime_version):
    if not isinstance(data, dict) or not isinstance(data.get("packages"), list):
        raise ValueError("expected an APK index package list")
    if data.get("pkgname-spec") != ARCHIVE_SPEC:
        raise ValueError("optional index must identify archives by architecture")

    expected = {(name, "noarch") for name in {APP, *TRANSLATIONS}}
    expected.update((RUNTIME, arch) for arch in ARCHES)
    entries = {}
    for pkg in data["packages"]:
        name, arch, version = pkg["name"], pkg["arch"], pkg["version"]
        key = (name, arch)
        if key not in expected or key in entries:
            raise ValueError(f"unexpected package entry {key!r}")
        if not isinstance(version, str) or not re.fullmatch(r"[0-9][a-zA-Z0-9._+~-]*", version):
            raise ValueError(f"unexpected version for {name!r}")
        deps = pkg.get("depends", [])
        if not isinstance(deps, list) or not all(isinstance(dep, str) for dep in deps):
            raise ValueError(f"invalid dependency list for {name!r}")
        if any(re.match(rf"^!?{RUNTIME}([<>=~]|$)", dep) for dep in deps):
            raise ValueError(f"unexpected hard runtime dependency in {name!r}")
        entries[key] = pkg
    if set(entries) != expected:
        raise ValueError("incomplete optional package set")
    indexed_app = entries[(APP, "noarch")]["version"]
    if indexed_app != app_version:
        raise ValueError(f"app revision {indexed_app} does not match expected {app_version}")
    for arch in ARCHES:
        runtime = entries[(RUNTIME, arch)]
        if runtime["version"] != runtime_version:
            raise ValueError(
                f"runtime revision {runtime['version']} does not match expected {runtime_version} for {arch}"
            )
        triggers = runtime.get("install-if")
        if not isinstance(triggers, list) or sorted(triggers) != ["libc", f"{APP}={app_version}"]:
            raise ValueError(f"runtime install-if does not match the noarch app and libc for {arch}")
    return entries


def validate(directory, metadata, app_version, runtime_version):
    entries = index_metadata(json.load(sys.stdin), app_version, runtime_version)
    expected = {
        f"{name}-{pkg['version']}-{arch}.apk": pkg
        for (name, arch), pkg in entries.items()
    }
    files = set()
    for path in directory.glob("*.apk"):
        if not path.is_file() or path.is_symlink():
            raise ValueError(f"expected a regular archive at {path.name}")
        files.add(path.name)
    if set(expected) != files:
        raise ValueError("APK filenames differ from index metadata")
    for name, indexed in expected.items():
        with (metadata / f"{name}.json").open(encoding="utf-8") as file:
            records = json.load(file)["packages"]
        if not isinstance(records, list) or len(records) != 1:
            raise ValueError(f"expected one index record for archive {name}")
        archive = records[0]
        if not isinstance(indexed.get("hashes"), str) or not indexed["hashes"]:
            raise ValueError(f"APK index record has no archive digest for {name}")
        if any(archive.get(field) != indexed[field] for field in ("name", "version", "arch", "hashes")):
            raise ValueError(f"APK archive does not match its signed index record for {name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("metadata", type=Path)
    parser.add_argument("app_version")
    parser.add_argument("runtime_version")
    args = parser.parse_args()
    try:
        validate(args.directory, args.metadata, args.app_version, args.runtime_version)
    except (AttributeError, KeyError, OSError, TypeError, ValueError) as exc:
        sys.exit(f"feed APK profile: {exc}")


if __name__ == "__main__":
    main()
