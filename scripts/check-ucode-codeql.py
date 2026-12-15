#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Analyze the shipped fwlive ucode source projection with the released suite."""

import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
CONSUMER = "eca71bc73ba155e3dde5ebc141014cb09f7a2335"
SOURCE_SCHEMA = "fwlive-ucode-source-manifest-v1"
APP = PurePosixPath("openwrt-feed/luci-app-fwlive")
LIBEXEC = PurePosixPath("usr/libexec")
DESTINATIONS = (
    (APP / "root" / LIBEXEC, LIBEXEC),
    (APP / "current/wan", LIBEXEC / "fwlive-wan-native"),
    (APP / "current", LIBEXEC / "fwlive-poll"),
    (APP / "legacy", LIBEXEC),
    (PurePosixPath("openwrt-feed/fwlive-poll-runtime/files"), LIBEXEC / "fwlive-poll-runtime"),
)


def installed_path(source):
    for prefix, destination in DESTINATIONS:
        if source.is_relative_to(prefix):
            return destination / source.relative_to(prefix)
    raise ValueError(f"No installed path has been reviewed for {source}")


def source_manifest(git, commit):
    files = []
    tree = git("ls-tree", "-r", "-z", commit, "--", "openwrt-feed")
    for entry in tree.split(b"\0"):
        if not entry:
            continue
        info, name = entry.split(b"\t", 1)
        source = PurePosixPath(name.decode())
        if source.suffix != ".uc":
            continue
        mode, kind, blob = info.decode().split()
        if kind != "blob" or mode not in {"100644", "100755"}:
            raise ValueError(f"Expected a tracked regular ucode file: {source}")
        data = git("cat-file", "blob", blob)
        first_line = data.split(b"\n", 1)[0]
        if first_line.startswith(b"#!") and first_line.split()[0] != b"#!/usr/bin/ucode":
            raise ValueError(f"Unreviewed ucode interpreter: {source}")
        reason = "ucode_shebang" if first_line.startswith(b"#!") else "ucode_extension"
        files.append({
            "repo": "fwlive",
            "source_commit": commit,
            "source_path": source.as_posix(),
            "git_mode": mode,
            "git_blob": blob,
            "source_sha256": hashlib.sha256(data).hexdigest(),
            "proposed_installed_path": installed_path(source).as_posix(),
            "expected_route": {"classification": "plain", "reason": reason},
        })
    if not files:
        raise ValueError("No shipped ucode files found")
    return {
        "schema": SOURCE_SCHEMA,
        "source": {"commit": commit, "tree": git("rev-parse", f"{commit}^{{tree}}").decode().strip()},
        "configuration_assumptions": [
            "Union of shipped 25.12 app and runtime sources and legacy 23.05/24.10 sources.",
            "Installed path projection from Git blobs. Shell-embedded ucode and built packages are outside this scan.",
        ],
        "selected": files,
        "excluded": [],
    }


def check_wan_reload_commands(run, codeql, producer_root):
    # Reuse the verified bundle and the dependency cache built by its runner.
    # This check has its own contract and does not change the producer suite.
    producer_bundle = producer_root / "bundle"
    codeql_dir = ROOT / "tests/codeql-ucode"
    fixture_db = run.root / "db/fwlive-wan-fixtures"
    fixtures = codeql_dir / "fixtures"
    database_cache = producer_root / "cache/database"
    run.call("wan-fixtures-init", [
        codeql, "database", "init", fixture_db, "--language=ucode",
        f"--search-path={producer_bundle / 'extractor-pack'}",
        f"--common-caches={database_cache}", f"--source-root={fixtures}",
    ])
    run.call("wan-fixtures-index", [
        codeql, "database", "index-files", "--language=ucode", "--include=**/*.uc",
        f"--working-dir={fixtures}", f"--common-caches={database_cache}", fixture_db,
    ])
    run.call("wan-fixtures-finalize", [
        codeql, "database", "finalize", fixture_db, f"--common-caches={database_cache}",
    ])

    # Keep CodeQL's optional Git metadata lookup out of worktree checkouts.
    # Run the locked pack outside the checkout with the consumer's warning gate.
    pack = run.root / "wan-queries"
    pack.mkdir()
    for name in ("qlpack.yml", "codeql-pack.lock.yml", "WanReloadCommand.ql", "WanFixtureCalls.ql"):
        (pack / name).write_bytes((codeql_dir / name).read_bytes())

    def query(cell, database, name):
        bqrs = run.root / f"out/wan-reload-{cell}.bqrs"
        run.call(f"wan-{cell}-query", [
            codeql, "query", "run", pack / name,
            f"--database={database}", f"--additional-packs={producer_bundle / 'ql/lib'}",
            f"--common-caches={producer_root / 'cache/queries'}",
            f"--compilation-cache={producer_root / 'cache/compile'}",
            "--no-default-compilation-cache", "--threads=1", "--ram=2048", f"--output={bqrs}",
        ])
        decoded = run.call(f"wan-{cell}-decode", [codeql, "bqrs", "decode", "--format=json", bqrs])
        return json.loads(decoded)["#select"]["tuples"]

    def check(cell, actual, expected):
        if actual != expected:
            raise ValueError(f"WAN reload {cell}: missing {expected - actual}, unexpected {actual - expected}")
        print(f"WAN reload source contract passed ({cell}, {sum(actual.values())} call sites)")

    wan = "usr/libexec/fwlive-wan-native/"
    preflight = wan + "preflight-entry.uc"
    installed = wan + "installed-entry.uc"
    # Keep each fixture tied to its line so opposite classification errors cannot cancel.
    controls = [
        (preflight, 3, "fixed-firewall-reload"),
        (preflight, 4, "other-direct-system"),
        (preflight, 6, "other-direct-system"),
        (preflight, 7, "other-direct-system"),
        (installed, 4, "fixed-firewall-reload"),
    ]
    extracted = query("extraction", fixture_db, "WanFixtureCalls.ql")
    expected = Counter((path, line) for path, line, _ in controls)
    expected[(wan + "adjacent.uc", 3)] += 1
    check("extraction", Counter(map(tuple, extracted)), expected)
    fixture_rows = query("fixtures", fixture_db, "WanReloadCommand.ql")
    check("fixtures", Counter((path, line, shape) for path, shape, line, _ in fixture_rows), Counter(controls))
    shipped = query("shipped", producer_root / "database", "WanReloadCommand.ql")
    check("shipped", Counter((path, shape) for path, shape, _, _ in shipped), Counter({
        (preflight, "fixed-firewall-reload"): 1,
        (installed, "fixed-firewall-reload"): 1,
    }))


def scan(consumer, output, run_id):
    # These variables can override the repository selected by git -C.
    local_vars = subprocess.check_output(
        ["git", "rev-parse", "--local-env-vars"], text=True
    ).splitlines()
    git_env = {name: value for name, value in os.environ.items() if name not in local_vars}

    def git(repository, *args):
        return subprocess.check_output(["git", "-C", repository, *args], env=git_env)

    actual = git(consumer, "rev-parse", "HEAD").decode().strip()
    if actual != CONSUMER:
        raise ValueError(f"Expected codeql-openwrt {CONSUMER}, got {actual}")
    if git(consumer, "status", "--porcelain"):
        raise ValueError("codeql-openwrt checkout must be clean")
    sys.path.insert(0, str(consumer))
    from tools.base_openwrt_linux import SourceProfile, finish, stage_profile
    from tools.r25_package_handoff import clean_environment
    from tools.r3_linux_handoff import Run, bootstrap_verified_release, digest, write_json

    env = clean_environment()
    for name in local_vars:
        env.pop(name, None)
    git_env = env
    commit = git(ROOT, "rev-parse", "HEAD").decode().strip()
    manifest = source_manifest(lambda *args: git(ROOT, *args), commit)
    run = Run(output, run_id)
    for key in os.environ.keys() - env.keys():
        run.env.pop(key, None)
    lock_path = consumer / "docs/r3-release-lock.json"
    lock = json.loads(lock_path.read_text())
    manifest_path = run.root / "source-manifest.json"
    write_json(manifest_path, manifest)
    spec = SourceProfile(
        "fwlive", "https://github.com/lucas-albers-lz4/fwlive.git",
        commit, manifest["source"]["tree"], digest(manifest_path),
        SOURCE_SCHEMA, len(manifest["selected"]), 0,
    )
    repo = git(ROOT, "rev-parse", "--absolute-git-dir").decode().strip()
    files = stage_profile(manifest, repo, run.root / "stage", env, spec)
    oracle = run.root / "stage-oracle.json"
    write_json(oracle, {"schema": "ucode-installed-stage-v1", "files": files})
    write_json(run.root / "provenance.json", {
        "fwlive_commit": commit, "fwlive_tree": spec.tree, "codeql_openwrt_commit": actual,
        "release_lock_sha256": digest(lock_path), "source_manifest_sha256": spec.digest,
    })
    bootstrap = bootstrap_verified_release(run, lock, release_env=clean_environment(include_gh=True))
    producer_root = run.root / "producer-run"
    run.call("fwlive-producer", [
        sys.executable, "-B", bootstrap["bundle"] / "runner/run-installed-stage.py",
        "--bundle", bootstrap["bundle"], "--bundle-sha256", lock["release"]["manifest_sha256"],
        "--codeql", bootstrap["codeql"], "--codeql-archive", bootstrap["codeql_archive"],
        "--stage", run.root / "stage", "--oracle", oracle, "--output", producer_root,
    ])
    finish(run, manifest, files, producer_root, bootstrap, lock, spec)
    check_wan_reload_commands(run, bootstrap["codeql"], producer_root)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--consumer", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--run-id", required=True)
    args = parser.parse_args()
    # The bundle verifier requires archive directories to extract as 0755.
    os.umask(0o022)
    scan(args.consumer.resolve(strict=True), args.output.resolve(), args.run_id)
