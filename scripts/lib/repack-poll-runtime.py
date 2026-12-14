#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Add fixed app-version install-if metadata to a trusted SDK runtime APK.

All commands use argument arrays. Inputs are unsigned SDK outputs in a private
build workspace; no signing key or arbitrary hook executable is accepted.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

VERSION = re.compile(r"[0-9]+(?:\.[0-9]+)*-r[0-9]+\Z")
ARCHES = {"x86_64", "aarch64_generic"}
PHASES = {"pre-install", "post-install", "pre-upgrade", "post-upgrade", "pre-deinstall", "post-deinstall"}


def fail(message):
    raise ValueError(message)


def regular(path):
    if path.is_symlink() or not path.is_file():
        fail(f"not a regular input: {path}")


def main():
    if len(sys.argv) != 6:
        fail("usage: repack-poll-runtime.py APK_TOOL APP_APK RUNTIME_APK ARCH NEW_OUTPUT")
    apk, app, source, arch, output = sys.argv[1:]
    apk, app, source, output = map(Path, (apk, app, source, output))
    for path in (apk, app, source):
        regular(path)
    if arch not in ARCHES or output.exists() or output.is_symlink() or not output.parent.is_dir():
        fail("unsupported architecture or output already exists")

    def invoke(*args, env=None):
        return subprocess.check_output([str(apk), "--allow-untrusted", *map(str, args)], env=env)

    def dump(path):
        value = json.loads(invoke("adbdump", "--format", "json", path))
        if not isinstance(value, dict) or not isinstance(value.get("info"), dict):
            fail("unexpected ADB metadata")
        return value

    app_data = dump(app)
    old = dump(source)
    app_info, info = app_data["info"], old["info"]
    app_version = app_info.get("version")
    if (app_info.get("name") != "luci-app-fwlive" or app_info.get("arch") != "noarch"
            or not isinstance(app_version, str) or not VERSION.fullmatch(app_version)):
        fail("unexpected app identity")
    if (info.get("name") != "fwlive-poll-runtime" or info.get("arch") != arch
            or not isinstance(info.get("version"), str) or not VERSION.fullmatch(info["version"])
            or "install-if" in info):
        fail("unexpected runtime identity or pre-existing install-if")
    depends = app_info.get("depends", [])
    if not isinstance(depends, list) or not all(isinstance(item, str) for item in depends):
        fail("unexpected app dependencies")
    if any(re.match(r"fwlive-poll-runtime(?:-any)?(?:[<>=~]|$)", item) for item in depends):
        fail("app must not have a hard runtime dependency")
    scripts = old.get("scripts", {})
    if not isinstance(scripts, dict) or not set(scripts) <= PHASES or not all(isinstance(x, str) for x in scripts.values()):
        fail("unexpected runtime scripts")
    paths = old.get("paths")
    if not isinstance(paths, list):
        fail("runtime manifest is absent")
    if not all(isinstance(directory, dict) and isinstance(directory.get("files", []), list)
               and all(isinstance(item, dict) for item in directory.get("files", [])) for directory in paths):
        fail("unexpected runtime manifest")
    timestamps = {item.get("mtime") for directory in paths for item in directory.get("files", [])}
    if len(timestamps) != 1 or not all(isinstance(t, int) and not isinstance(t, bool) and t > 0 for t in timestamps):
        fail("runtime manifest must have one positive file timestamp")
    env = os.environ.copy()
    env["SOURCE_DATE_EPOCH"] = str(next(iter(timestamps)))
    condition = [f"luci-app-fwlive={app_version}", "libc"]

    # The temporary directory is a sibling of the output, and only its newly
    # created files are used. mkpkg gets a literal argv list, not shell text.
    with tempfile.TemporaryDirectory(prefix=".poll-metadata-", dir=output.parent) as tmp:
        work = Path(tmp)
        payload = work / "payload"
        payload.mkdir()
        invoke("extract", "--destination", payload, source)
        args = []
        for key, value in info.items():
            if key in {"hashes", "installed-size", "file-size"}:
                continue
            if not isinstance(key, str) or not re.fullmatch(r"[a-z][a-z0-9-]*", key):
                fail("unexpected metadata key")
            if isinstance(value, list) and all(isinstance(item, str) for item in value):
                value = " ".join(value)
            elif not isinstance(value, (str, int)) or isinstance(value, bool):
                fail(f"unexpected metadata value: {key}")
            args += ["--info", f"{key}:{value}"]
        args += ["--info", "install-if:" + " ".join(condition)]
        for phase, script in scripts.items():
            sidecar = work / phase
            sidecar.write_text(script, encoding="utf-8")
            sidecar.chmod(0o700)
            args += ["--script", f"{phase}:{sidecar}"]
        candidate, repeat = work / "candidate.apk", work / "repeat.apk"
        invoke("mkpkg", *args, "--files", payload, "--output", candidate, env=env)
        new = dump(candidate)
        actual_condition = new["info"].get("install-if")
        if not isinstance(actual_condition, list) or not all(isinstance(item, str) for item in actual_condition):
            fail("unexpected install-if metadata")
        if sorted(actual_condition) != sorted(condition):
            fail("install-if mismatch")
        for key in info.keys() | new["info"].keys():
            if key not in {"hashes", "install-if", "file-size"} and info.get(key) != new["info"].get(key):
                fail(f"runtime metadata changed: {key}")
        for key in old.keys() | new.keys():
            if key != "info" and old.get(key) != new.get(key):
                fail(f"runtime manifest or scripts changed: {key}")
        invoke("mkpkg", *args, "--files", payload, "--output", repeat, env=env)
        blob = candidate.read_bytes()
        if blob != repeat.read_bytes():
            fail("runtime repack is not deterministic")
        # Hard-link creation fails if any file or symlink appeared at output.
        os.link(candidate, output)
        print(f"{hashlib.sha256(blob).hexdigest()}  {output}")
        print("PASS runtime manifest, ownership, timestamps and hooks preserved; install-if pinned to", app_version)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError, json.JSONDecodeError) as exc:
        print(f"repack-poll-runtime: {exc}", file=sys.stderr)
        sys.exit(1)
