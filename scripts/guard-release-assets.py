#!/usr/bin/env python3
"""Check published GitHub Release package assets before feed publication."""

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

NAME = re.compile(r"[A-Za-z0-9._-]+\.(?:ipk|apk)\Z")
DIGEST = re.compile(r"sha256:[0-9a-f]{64}\Z")


def api(endpoint, *, paginate=False, allow_missing=False):
    cmd = ["gh", "api", "--include"]
    if paginate:
        cmd = ["gh", "api", "--paginate", "--slurp"]
    result = subprocess.run(cmd + [endpoint], capture_output=True, text=True)
    if paginate:
        if result.returncode:
            raise ValueError("GitHub release assets API failed")
        return json.loads(result.stdout)
    header, sep, body = result.stdout.partition("\r\n\r\n")
    if not sep:
        header, sep, body = result.stdout.partition("\n\n")
    match = re.match(r"HTTP/\S+ (\d{3})(?:\s|$)", header)
    if not sep or not match:
        raise ValueError("missing GitHub API status")
    status = int(match.group(1))
    if allow_missing and status == 404 and result.returncode:
        return None
    if result.returncode or status != 200:
        raise ValueError(f"GitHub API failed with status {status}")
    return json.loads(body)


def local_assets(directory):
    files = list(Path(directory).iterdir())
    if not files:
        raise ValueError("no staged package assets")
    assets = {}
    for path in files:
        if not NAME.fullmatch(path.name) or path.is_symlink() or not path.is_file():
            raise ValueError(f"invalid staged asset: {path.name}")
        with path.open("rb") as package:
            assets[path.name] = "sha256:" + hashlib.file_digest(package, "sha256").hexdigest()
    return assets


def check(tag, directory):
    repo = os.environ["GITHUB_REPOSITORY"]
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo):
        raise ValueError("invalid GitHub repository")
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError("invalid release tag")
    expected = local_assets(directory)
    release = api(f"repos/{repo}/releases/tags/{tag}", allow_missing=True)
    if release is None:
        # Do not mistake an inaccessible repository for an absent release.
        api(f"repos/{repo}")
        return "missing"
    if not isinstance(release, dict) or release.get("tag_name") != tag:
        raise ValueError("invalid release response")
    immutable, draft = release.get("immutable"), release.get("draft")
    if type(immutable) is not bool or type(draft) is not bool:
        raise ValueError("missing release state")
    release_id = release.get("id")
    if type(release_id) is not int or release_id <= 0:
        raise ValueError("invalid release ID")
    pages = api(f"repos/{repo}/releases/{release_id}/assets?per_page=100", paginate=True)
    if not isinstance(pages, list) or not pages or any(not isinstance(page, list) for page in pages):
        raise ValueError("invalid release asset listing")
    actual = {}
    for page in pages:
        for asset in page:
            if not isinstance(asset, dict) or not isinstance(asset.get("name"), str):
                raise ValueError("invalid release asset")
            name = asset["name"]
            if not name.endswith((".ipk", ".apk")):
                continue
            if not NAME.fullmatch(name) or name in actual:
                raise ValueError(f"invalid release package name: {name}")
            if draft:
                if name not in expected:
                    raise ValueError(f"draft contains an extra package: {name}")
                actual[name] = None
                continue
            digest = asset.get("digest")
            if (asset.get("state") != "uploaded" or not isinstance(digest, str)
                    or not DIGEST.fullmatch(digest)):
                raise ValueError(f"incomplete release asset evidence: {name}")
            actual[name] = digest
    if draft:
        return "draft"
    if actual != expected:
        raise ValueError("published release package names or digests differ from staged packages")
    return "published"


def main():
    try:
        if len(sys.argv) != 3:
            raise ValueError("usage: guard-release-assets.py TAG STAGING")
        print(check(sys.argv[1], sys.argv[2]))
    except (OSError, KeyError, ValueError, json.JSONDecodeError) as exc:
        print(f"release asset guard: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
