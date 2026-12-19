#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Recompute #1667 controls 1–3 from the reviewed, trace-validated boot records."""

import csv
import math
import sys
from pathlib import Path
from statistics import median
from uuid import UUID

PROFILES = ("short-128", "short-512", "long-128")
BUILDS = ("submitted", "c1")
METRICS = ("register_ms", "dispatch_ms", "births", "peak", "idle_ms", "loaded_ms")


def expected_order(profiles):
    for profile in profiles:
        for pair in range(1, 6):
            for build in BUILDS if pair % 2 else reversed(BUILDS):
                yield profile, pair, build


def positive(value):
    if not math.isfinite(value) or value <= 0:
        raise ValueError("expected a positive finite measurement")
    return value


def validate(rows):
    if not rows or len(rows) % 10:
        raise ValueError("need complete ten-boot groups in plan order")
    profiles = PROFILES[:len(rows) // 10]
    seen = set()
    for row, expected in zip(rows, expected_order(profiles), strict=True):
        if None in row or None in row.values():
            raise ValueError("wrong column count")
        for field in ("trace_sha256", "log_sha256"):
            if len(row[field]) != 64 or len(bytes.fromhex(row[field])) != 32:
                raise ValueError("invalid evidence digest")
        key = row["profile"], int(row["pair"]), row["build"]
        if key != expected:
            raise ValueError(f"unexpected boot order {key}, expected {expected}")
        boot = UUID(row["boot"])
        if boot in seen:
            raise ValueError(f"reused boot {boot}")
        seen.add(boot)
        for field in ("births", "peak", "execs"):
            positive(int(row[field]))
        if int(row["peak"]) < 2 or int(row["peak"]) > int(row["births"]):
            raise ValueError("inconsistent process counts")
        for field in ("register_ms", "dispatch_ms", "count_overlap_ms"):
            positive(float(row[field]))
        for i in range(1, 21):
            for kind in ("idle", "loaded", "overlap"):
                positive(float(row[f"{kind}_{i}_ms"]))

    return profiles


def metrics(rows):
    def p95(kind):
        times = sorted(float(row[f"{kind}_{i}_ms"]) for row in rows for i in range(1, 21))
        return times[94]  # nearest rank over 100 observations

    return (
        median(float(row["register_ms"]) for row in rows),
        median(float(row["dispatch_ms"]) for row in rows),
        median(int(row["births"]) for row in rows),
        max(int(row["peak"]) for row in rows),
        p95("idle"), p95("loaded"),
    )


def main(path):
    with path.open(newline="") as source:
        reader = csv.DictReader(source)
        fields = reader.fieldnames or []
        if len(fields) != len(set(fields)):
            raise ValueError("duplicate CSV header")
        rows = list(reader)
    profiles = validate(rows)
    failed = False
    print("profile metric submitted c1 ceiling verdict")
    for profile in profiles:
        groups = [metrics([r for r in rows if r["profile"] == profile and r["build"] == b]) for b in BUILDS]
        for name, ref, value in zip(METRICS, *groups, strict=True):
            limit = ref if name in ("births", "peak") else ref + max(10, 0.15 * ref)
            print(profile, name, ref, value, limit, "PASS" if value <= limit else "OVER")
            failed |= value > limit
    for profile in PROFILES[len(profiles):]:
        print(profile, "HOLD (unmeasured)")
    return int(failed or profiles != PROFILES)


if __name__ == "__main__":
    default = Path(__file__).resolve().parents[3] / "docs/evidence/issue-1667/rebuilt-controls.csv"
    sys.exit(main(Path(sys.argv[1]) if len(sys.argv) > 1 else default))
