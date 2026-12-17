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


def check_source_contracts(run, codeql, producer_root):
    # Reuse the verified bundle and the dependency cache built by its runner.
    # This check has its own contract and does not change the producer suite.
    producer_bundle = producer_root / "bundle"
    codeql_dir = ROOT / "tests/codeql-ucode"
    fixture_db = run.root / "db/fwlive-fixtures"
    fixtures = codeql_dir / "fixtures"
    database_cache = producer_root / "cache/database"
    run.call("contract-fixtures-init", [
        codeql, "database", "init", fixture_db, "--language=ucode",
        f"--search-path={producer_bundle / 'extractor-pack'}",
        f"--common-caches={database_cache}", f"--source-root={fixtures}",
    ])
    run.call("contract-fixtures-index", [
        codeql, "database", "index-files", "--language=ucode", "--include=**/*.uc",
        f"--working-dir={fixtures}", f"--common-caches={database_cache}", fixture_db,
    ])
    run.call("contract-fixtures-finalize", [
        codeql, "database", "finalize", fixture_db, f"--common-caches={database_cache}",
    ])

    # Keep CodeQL's optional Git metadata lookup out of worktree checkouts.
    # Run the locked pack outside the checkout with the consumer's warning gate.
    pack = run.root / "contract-queries"
    pack.mkdir()
    for path in sorted(codeql_dir.iterdir()):
        if path.suffix in {".ql", ".qll"} or path.name in {"qlpack.yml", "codeql-pack.lock.yml"}:
            (pack / path.name).write_bytes(path.read_bytes())

    def query(cell, database, name):
        bqrs = run.root / f"out/{cell}.bqrs"
        run.call(f"{cell}-query", [
            codeql, "query", "run", pack / name,
            f"--database={database}", f"--additional-packs={producer_bundle / 'ql/lib'}",
            f"--common-caches={producer_root / 'cache/queries'}",
            f"--compilation-cache={producer_root / 'cache/compile'}",
            "--no-default-compilation-cache", "--threads=1", "--ram=2048", f"--output={bqrs}",
        ])
        decoded = run.call(f"{cell}-decode", [codeql, "bqrs", "decode", "--format=json", bqrs])
        return json.loads(decoded)["#select"]["tuples"]

    shipped_db = producer_root / "database"
    check_wan_reload_commands(query, fixture_db, shipped_db)
    check_rule_commands(query, fixture_db, shipped_db)
    check_state_opens(query, fixture_db, shipped_db)
    check_wan_uci_arguments(query, fixture_db, shipped_db)
    check_native_rpc_boundaries(query, fixture_db, shipped_db)
    check_poll_worker_arguments(query, fixture_db, shipped_db)


def check_rows(label, actual, expected):
    if actual != expected:
        # CI records missing and unexpected source shapes without dumping call arguments.
        raise ValueError(f"{label}: missing {expected - actual}, unexpected {actual - expected}")
    print(f"{label} passed ({sum(actual.values())} call sites)")


def check_wan_reload_commands(query, fixture_db, shipped_db):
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
    extracted = query("wan-extraction", fixture_db, "WanFixtureCalls.ql")
    expected = Counter((path, line) for path, line, _ in controls)
    expected[(wan + "adjacent.uc", 3)] += 1
    check_rows("WAN fixture extraction", Counter(map(tuple, extracted)), expected)
    fixture_rows = query("wan-fixtures", fixture_db, "WanReloadCommand.ql")
    check_rows("WAN reload fixtures", Counter((path, line, shape) for path, shape, line, _ in fixture_rows), Counter(controls))
    shipped = query("wan-shipped", shipped_db, "WanReloadCommand.ql")
    check_rows("WAN reload shipped source", Counter((path, shape) for path, shape, _, _ in shipped), Counter({
        (preflight, "fixed-firewall-reload"): 1,
        (installed, "fixed-firewall-reload"): 1,
    }))


def check_rule_commands(query, fixture_db, shipped_db):
    path = "usr/libexec/fwlive-poll-runtime/rules.uc"
    reassigned = "controls/reassigned-rules.uc"
    fixture_rows = query("rules-fixtures", fixture_db, "RulesReadCommands.ql")
    check_rows("Rules command fixtures", Counter((file, line, shape) for file, shape, line, _ in fixture_rows),
               Counter({
                   (path, 6, "forwarded-read"): 1,
                   (path, 7, "other-popen"): 1,
                   (path, 8, "other-popen"): 1,
                   (path, 9, "other-popen"): 1,
                   (path, 13, "fixed-uci-read"): 1,
                   (path, 14, "fixed-nft-read"): 1,
                   (path, 15, "other-read-lines"): 1,
                   (path, 17, "other-read-lines"): 1,
                   (reassigned, 7, "other-popen"): 1,
                   (reassigned, 10, "other-read-lines"): 1,
               }))
    shipped = query("rules-shipped", shipped_db, "RulesReadCommands.ql")
    check_rows("Rules command shipped source", Counter((file, shape) for file, shape, _, _ in shipped),
               Counter({
                   (path, "forwarded-read"): 1,
                   (path, "fixed-uci-read"): 1,
                   (path, "fixed-nft-read"): 1,
               }))


def check_state_opens(query, fixture_db, shipped_db):
    adaptive = "usr/libexec/fwlive-poll-runtime/adaptive-state.uc"
    wan = "usr/libexec/fwlive-wan-native/state.uc"
    fixtures = query("state-open-fixtures", fixture_db, "PrivateStateOpens.ql")
    expected_fixtures = Counter({
        (adaptive, 5, "exclusive-private-open"): 1,
        (adaptive, 6, "other-open"): 1,
        (adaptive, 7, "other-open"): 1,
        (adaptive, 8, "other-open"): 1,
        (adaptive, 9, "read-write-reopen"): 1,
        (adaptive, 10, "other-open"): 1,
        (wan, 5, "other-open"): 1,
    })
    check_rows("State open fixtures",
               Counter((path, line, shape) for path, shape, line, _ in fixtures), expected_fixtures)
    shipped = query("state-open-shipped", shipped_db, "PrivateStateOpens.ql")
    expected_shipped = Counter({
        (adaptive, "exclusive-private-open"): 2,
        (adaptive, "read-write-reopen"): 1,
        (wan, "exclusive-private-open"): 2,
        (wan, "read-write-reopen"): 1,
    })
    check_rows("State open shipped source",
               Counter((path, shape) for path, shape, _, _ in shipped), expected_shipped)


def check_wan_uci_arguments(query, fixture_db, shipped_db):
    path = "usr/libexec/fwlive-wan-native/direct.uc"
    fixtures = query("wan-uci-fixtures", fixture_db, "WanUciArguments.ql")
    expected_fixture_shapes = [
        (4, "writer-set"),
        (5, "writer-delete"),
        (6, "writer-save"),
        (7, "writer-revert"),
        (8, "staged-revert"),
        (9, "staged-commit"),
        (10, "other-set"),
        (11, "other-delete"),
        (12, "other-save"),
        (13, "other-commit"),
        (14, "other-commit"),
        (15, "other-commit"),
        (16, "other-set"),
        (17, "other-set"),
        (18, "other-commit"),
    ]
    check_rows("WAN UCI fixtures",
               Counter((file, line, shape) for file, shape, line, _ in fixtures),
               Counter((path, line, shape) for line, shape in expected_fixture_shapes))
    shipped = query("wan-uci-shipped", shipped_db, "WanUciArguments.ql")
    check_rows("WAN UCI shipped source",
               Counter((file, shape) for file, shape, _, _ in shipped),
               Counter({
                   (path, "writer-set"): 1,
                   (path, "writer-delete"): 1,
                   (path, "writer-save"): 1,
                   (path, "writer-revert"): 1,
                   (path, "staged-revert"): 1,
                   (path, "staged-commit"): 1,
               }))



def check_native_rpc_contract(query, fixture_db, shipped_db, label, query_name, fixtures, shipped):
    fixture_rows = query(f"{label}-fixtures", fixture_db, query_name)
    check_rows(f"{label} fixtures",
               Counter((path, line, shape) for path, shape, line, _ in fixture_rows),
               Counter(fixtures))
    shipped_rows = query(f"{label}-shipped", shipped_db, query_name)
    check_rows(f"{label} shipped source",
               Counter((path, shape) for path, shape, _, _ in shipped_rows),
               Counter(shipped))


def check_native_rpc_boundaries(query, fixture_db, shipped_db):
    # Duplicate positive calls on the same fixture line must survive QL projection.
    poll = "usr/libexec/fwlive-poll-runtime/poll-owner.uc"
    check_native_rpc_contract(
        query, fixture_db, shipped_db, "poll-stages", "PollStages.ql",
        [(poll, 6, "source"), (poll, 6, "source"), (poll, 7, "filter"), (poll, 8, "publish")]
        + [(poll, line, "other") for line in (*range(10, 20), 21)],
        [(poll, "source"), (poll, "filter"), (poll, "publish")],
    )

    resolve = "usr/libexec/fwlive-poll-runtime/resolve-stdin.uc"
    check_native_rpc_contract(
        query, fixture_db, shipped_db, "resolve-boundaries", "ResolveBoundaries.ql",
        [(resolve, 6, "resolv-load"), (resolve, 6, "resolv-load"), (resolve, 7, "other-load"), (resolve, 12, "ptr-query"),
         (resolve, 28, "bounded-parse"), (resolve, 97, "bounded-parse"),
         (resolve, 99, "parsed-request"), (resolve, 99, "parsed-request"), (resolve, 101, "parsed-request")]
        + [(resolve, line, "other-request") for line in (102, 103, 106, 110, 113, 115)]
        + [(resolve, line, "other-query") for line in (14, 16, 17, 18, 19, 22, 72, 80, 89)]
        + [(resolve, line, "other-parse") for line in (33, 38, 43, 49, 55, 60, 65, 114)],
        [(resolve, "resolv-load"), (resolve, "ptr-query"), (resolve, "bounded-parse"), (resolve, "parsed-request")],
    )

    worker = "usr/libexec/fwlive-logging-status-worker.uc"
    status = "usr/libexec/fwlive-logging-status.uc"
    check_native_rpc_contract(
        query, fixture_db, shipped_db, "logging-status-uci", "LoggingStatusUci.ql",
        [(worker, 5, "uci-cursor"), (worker, 5, "uci-cursor"), (worker, 6, "firewall-load"),
         (worker, 11, "other-cursor"), (worker, 13, "other-cursor"),
         (worker, 17, "uci-cursor"), (worker, 18, "firewall-load"), (worker, 21, "uci-cursor"),
         (status, 4, "firewall-foreach"), (status, 8, "other-set"), (status, 9, "other-commit"),
         (status, 15, "other-list_append"), (status, 16, "other-list_remove"), (status, 17, "other-unload")]
        + [(worker, line, "other-load") for line in (7, 8, 9, 10, 22)]
        + [(status, line, "other-foreach") for line in (5, 6, 7, 12)],
        [(worker, "uci-cursor"), (worker, "firewall-load"), (status, "firewall-foreach")],
    )


def check_poll_worker_arguments(query, fixture_db, shipped_db):
    collector = "usr/libexec/fwlive-poll-runtime/guarded-reply.uc"
    worker = "usr/libexec/fwlive-poll-runtime/poll-filter-worker.uc"
    fixtures = query("poll-argv-fixtures", fixture_db, "PollArgv.ql")
    check_rows("Poll worker argument fixtures",
               Counter((path, line, kind, value) for path, kind, value, line, _ in fixtures),
               Counter([
                   (collector, 3, "arity", "1"), (collector, 3, "index", "0"),
                   (collector, 5, "index", "0"),
                   (worker, 3, "index", "1"), (worker, 4, "arity", "2"),
                   (worker, 4, "index", "0"), (worker, 6, "index", "0"),
                   (worker, 7, "index", "0"), (worker, 7, "index", "0"),
                   (worker, 8, "index", "2"), (worker, 9, "index", "dynamic"),
                   (worker, 10, "arity", "3"),
               ]))
    shipped = query("poll-argv-shipped", shipped_db, "PollArgv.ql")
    # Keep repeated accesses in the inventory even when they share a line.
    check_rows("Poll worker arguments in shipped source",
               Counter((path, kind, value) for path, kind, value, _, _ in shipped),
               Counter({
                   (collector, "arity", "1"): 1, (collector, "index", "0"): 2,
                   (worker, "arity", "2"): 1, (worker, "index", "0"): 2,
                   (worker, "index", "1"): 1,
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
    check_source_contracts(run, bootstrap["codeql"], producer_root)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--consumer", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--run-id", required=True)
    args = parser.parse_args()
    # The bundle verifier requires archive directories to extract as 0755.
    os.umask(0o022)
    scan(args.consumer.resolve(strict=True), args.output.resolve(), args.run_id)
