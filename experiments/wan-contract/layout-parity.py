# SPDX-License-Identifier: Apache-2.0
"""Compare the released and prototype shell helpers with native WAN readers."""

import argparse
import collections
import hashlib
import itertools
import json
import os
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("fixture", type=Path)
parser.add_argument("--full", action="store_true", help="run all 13,608 layouts instead of 100")
parser.add_argument(
    "--readiness", action="store_true", help="run only the 1,331 logger combinations"
)
args = parser.parse_args()
fixture = args.fixture
lib = fixture / "root/usr/libexec"
uc = [os.getenv("UCODE_BIN", "ucode")]
if os.getenv("UCODE_MODULE_DIR"):
    uc.extend(["-L", os.environ["UCODE_MODULE_DIR"]])
uc.extend(["-S", "--"])
control = fixture / "control.sh"
candidate = lib / "fwlive-logging.sh"
conf = fixture / "config/firewall"


def read_json(cmd, payload=None):
    return json.loads(subprocess.check_output(cmd, input=payload, text=True, timeout=8))


for path, value in [("ipv4", "nf_log_ipv4"), ("ipv6", "nf_log_ipv6"), ("addresses", "lo")]:
    (fixture / path).write_text(value + "\n")
(fixture / "meminfo").write_text("MemTotal: 512000 kB\n")
(fixture / "cpuinfo").write_text("processor : 0\nprocessor : 1\n")
paths = {
    k: str(fixture / v)
    for k, v in [
        ("ipv4Log", "ipv4"),
        ("ipv6Log", "ipv6"),
        ("ipv6Addresses", "addresses"),
        ("meminfo", "meminfo"),
        ("cpuinfo", "cpuinfo"),
        ("ipv4Tables", "ipv4Tables"),
        ("ipv6Tables", "ipv6Tables"),
    ]
}
status_input = json.dumps(
    dict(
        config=str(conf.parent),
        savedir=str(fixture / "delta"),
        overrides=str(fixture / "overrides"),
        paths=paths,
    )
)
uc_driver = Path("../../tests/fixtures/fwlive-ucode-logging-status-driver.uc")


def case(idx):
    depth, section, name, network, device, tail = idx
    lines = ["config defaults", " option input 'DROP'"]
    for n in range(depth):
        lines += [
            "config zone" + (f" 'local{n}'" if n % 2 == 0 else ""),
            f" option name 'lan{n}'",
            f" option network 'lan{n}'",
        ]
    lines += ["config zone" + section]
    if name is not None:
        lines += [f" option name '{name}'"]
    if network:
        lines += [" " + network]
    if device:
        lines += [" " + device]
    lines += [" option log '002'", " option log_limit '7/second'"]
    if tail:
        lines += [tail]
    return "\n".join(lines) + "\n"


layouts = (
    [0, 1, 2, 6, 7, 8, 9, 15],
    ["", " 'wan'", " 'uplink'"],
    [None, "wan", "wan6", "outside", "WAN", "back up", "wan2"],
    [
        None,
        "option network 'wan'",
        "option network 'wan6'",
        "option network 'lan'",
        "option network 'lan wan'",
        "option network 'wwan'",
        "list network 'lan'\n list network 'wan6'",
        "list network 'wan'\n list network 'wan6'",
        "list network 'wan lan'",
    ],
    [None, "option device 'eth0.2'", "list device 'eth0'\n list device 'eth1'"],
    [
        None,
        "config zone\n option name 'wan'\n option log '1'",
        "config rule\n option name 'first\nsecond'",
    ],
)
counts = collections.Counter()
seq = list(itertools.product(*layouts))
seq.sort(key=lambda spec: hashlib.sha256(repr(spec).encode()).digest())


def check_unchanged(config):
    for name in ("delta", "writer", "overrides"):
        if any((fixture / name).iterdir()):
            raise RuntimeError(f"unexpected files in {name}")
    for name in ("baseline", "baseline.legacy", "generation", "lock", "reload-intent"):
        if os.path.lexists(fixture / name):
            raise RuntimeError(f"unexpected {name}")
    if conf.read_text() != config:
        raise RuntimeError("firewall configuration changed")


def same_reply(a, b):
    # Python considers False equal to 0. Preserve JSON scalar types.
    return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)


def check_readiness():
    backends = [
        None,
        "",
        "NONE",
        " NoNe \n",
        "nf_log_ipv4\n",
        "nf_log_ipv6\n",
        *("x" * n for n in (255, 256, 257, 4096, 4097)),
    ]
    addresses = [
        None,
        "",
        "lo\n",
        " \n\t",
        " " * 4096 + "lo",
        " " * 65535,
        " " * 65536,
        " " * 65537,
        " " * 65536 + "lo",
        " " * 1048577,
        " " * 1048576 + "lo",
    ]

    def ready(value):
        return bool(value and value.strip() and value.strip().lower() != "none")

    conf.write_text("")
    for i, values in enumerate(itertools.product(backends, backends, addresses), 1):
        for name, value in zip(("ipv4", "ipv6", "addresses"), values, strict=True):
            path = fixture / name
            if value is None:
                path.unlink(missing_ok=True)
            else:
                path.write_text(value)
        v4, v6, inventory = values
        expected = {"ipv4": ready(v4), "ipv6": not (inventory or "").strip() or ready(v6)}
        for sh in (["dash"], ["busybox", "sh"]):
            for helper in (control, candidate):
                reply = read_json(sh + ["layout-capture.sh", fixture, helper, "readiness"])
                check_unchanged("")
                if not same_reply(reply, expected):
                    raise ValueError(f"readiness {i}, {sh}, {helper}: {reply} vs {expected}")
    print(i, "readiness combinations matched")


def compare(op, config):
    expected = None
    for sh in (["dash"], ["busybox", "sh"]):
        for helper in (control, candidate):
            reply = read_json(sh + ["layout-capture.sh", fixture, helper, op])
            check_unchanged(config)
            if not isinstance(reply, dict) or not reply:
                raise ValueError(f"empty shell response {reply!r}")
            if expected is None:
                expected = reply
            elif not same_reply(reply, expected):
                raise ValueError(f"{sh} {helper}: {reply} vs {expected}")
    if op == "status":
        native = read_json(uc + [uc_driver], status_input)
    else:
        native = read_json(uc + [lib / "fwlive-wan-native/test-preflight.uc", fixture, op])
    check_unchanged(config)
    if op != "status" and native is None:
        return "delegate"
    if not same_reply(native, expected):
        raise ValueError(f"native {native} vs shell {expected}")
    return "match"


if args.readiness:
    check_readiness()
    raise SystemExit(0)

# Stable sampling interleaves zone counts and both sides of the scan limit.
for i, spec in enumerate(seq if args.full else seq[:100]):
    config = case(spec)
    conf.write_text(config)
    for op in ("status", "enable", "disable"):
        try:
            counts[op, compare(op, config)] += 1
        except Exception as error:
            raise RuntimeError(f"layout {i}, {op}\n{config}") from error
    if (i + 1) % 100 == 0:
        print(i + 1, counts, flush=True)

# A reader that always delegates would otherwise pass every comparison.
matched, delegated = (9198, 4410) if args.full else (60, 40)
for op in ("enable", "disable"):
    if counts[op, "match"] != matched or counts[op, "delegate"] != delegated:
        raise RuntimeError(f"unexpected native coverage: {counts}")
