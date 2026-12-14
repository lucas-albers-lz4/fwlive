#!/usr/bin/env python3
"""Validate a staged fwlive APK index and its archive names."""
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


def index_metadata(data, profile):
    if not isinstance(data, dict) or not isinstance(data.get("packages"), list):
        raise ValueError("expected an APK index package list")
    optional = profile == "optional"
    if optional and data.get("pkgname-spec") != ARCHIVE_SPEC:
        raise ValueError("optional index must identify archives by architecture")
    if not optional and data.get("pkgname-spec") is not None:
        raise ValueError("ordinary index must use the default archive names")

    expected = {(name, "noarch") for name in {APP, *TRANSLATIONS}}
    if optional:
        expected.update((RUNTIME, arch) for arch in ARCHES)
    entries = {}
    for pkg in data["packages"]:
        name, arch, version = pkg["name"], pkg["arch"], pkg["version"]
        key = (name, arch)
        if key not in expected or key in entries:
            raise ValueError(f"unexpected package entry {key!r} for {profile}")
        if not isinstance(version, str) or not re.fullmatch(r"[0-9][a-zA-Z0-9._+~-]*", version):
            raise ValueError(f"unexpected version for {name!r}")
        deps = pkg.get("depends", [])
        if not isinstance(deps, list) or not all(isinstance(dep, str) for dep in deps):
            raise ValueError(f"invalid dependency list for {name!r}")
        if any(re.match(rf"^!?{RUNTIME}([<>=~]|$)", dep) for dep in deps):
            raise ValueError(f"unexpected hard runtime dependency in {name!r}")
        entries[key] = pkg
    if set(entries) != expected:
        raise ValueError(f"incomplete package set for {profile}")
    if optional:
        app_version = entries[(APP, "noarch")]["version"]
        runtime_versions = set()
        for arch in ARCHES:
            runtime = entries[(RUNTIME, arch)]
            triggers = runtime.get("install-if")
            if not isinstance(triggers, list) or sorted(triggers) != ["libc", f"{APP}={app_version}"]:
                raise ValueError(f"runtime install-if does not match the noarch app and libc for {arch}")
            runtime_versions.add(runtime["version"])
        if len(runtime_versions) != 1:
            raise ValueError("runtime architectures must share an APK revision")
    return entries


def validate(directory, profile):
    entries = index_metadata(json.load(sys.stdin), profile)
    optional = profile == "optional"
    expected = {
        f"{name}-{pkg['version']}{'-' + arch if optional else ''}.apk"
        for (name, arch), pkg in entries.items()
    }
    files = set()
    for path in directory.glob("*.apk"):
        if not path.is_file() or path.is_symlink():
            raise ValueError(f"expected a regular archive in {profile}")
        files.add(path.name)
    if expected != files:
        raise ValueError(f"APK filenames differ from index metadata for {profile}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("profile", choices=("ordinary", "optional"))
    args = parser.parse_args()
    try:
        validate(args.directory, args.profile)
    except (AttributeError, KeyError, OSError, TypeError, ValueError) as exc:
        sys.exit(f"feed APK profile: {exc}")


if __name__ == "__main__":
    main()
