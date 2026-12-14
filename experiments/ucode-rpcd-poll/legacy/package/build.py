#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build a private legacy lab IPK from a pinned baseline and SDK."""
import argparse
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile


BASELINES = {
    "23.05.5": (
        "sha256:1fcab6603d5686bf4127d4f4dc863c89463317d3a7acd815845a818ffe0c508f",
        "e143ca3bc3b532e5386d122cbff82163b9c2f1712c4885dea3f679de56787f87",
    ),
    "24.10.8": (
        "sha256:b28d5e4087dbd3f815a8bf5440a11e54e6bbd3d7400c3729d872e7940a4a77c1",
        "81c85c0ef39b036a6c644b48a0d2b7d0fdcdd037a6df613a4b8582b6b5dbe3d9",
    ),
}
ARM64_SDKS = {
    "23.05.5": "sha256:119a3edfe9113681185efe136d14037175baa16813fdde3a7a008d3947f094b9",
    "24.10.8": "sha256:6e63408098ef89036bd7a49ff70101279affc4db212931a8d528b197f7a48681",
}
LEGACY_READER = "5b027e9eb6241cbcc94db9e14d6b27359ed2a03786cfe430cf8579f2dfcca864"
LAB_PATH = "/usr/libexec/fwlive-poll-lab"
OWNER_PATH = "/usr/libexec/rpcd/fwlive"
VERSION = "0.1.61-r1504"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Expected one occurrence of {old!r}")
    return text.replace(old, new, 1)


def unpack(archive, destination):
    destination.mkdir()
    with tarfile.open(archive) as contents:
        entries = contents.getmembers()
        contents.extractall(destination, members=entries, filter="data")
        # The data filter leaves directory permissions to the host umask.
        # Keep the original ordinary permissions on the pinned package files.
        for entry in entries:
            if entry.isdir() or entry.isfile():
                (destination / entry.name).chmod(entry.mode & 0o777)


def pack(archive, directory, *entries):
    subprocess.run(
        ["tar", "--owner=0", "--group=0", "--numeric-owner", "--sort=name",
         "--mtime=@0", "-czf", archive, "-C", directory, *entries],
        check=True,
    )


def stage_owner(lab, payload, guard):
    closure = payload / LAB_PATH[1:]
    closure.mkdir(mode=0o700)
    owner = payload / OWNER_PATH[1:]
    legacy = payload / "usr/libexec/fwlive-poll-legacy.uc"
    if digest(legacy) != LEGACY_READER:
        raise ValueError("Legacy reader digest differs from the expected baseline")

    companion = closure / "fwlive.sh"
    text = replace_once(
        owner.read_text(),
        'LIBEXEC_DIR="$(cd "$(dirname "$0")/.." && pwd)"',
        "LIBEXEC_DIR=/usr/libexec",
    )
    companion.write_text(replace_once(
        text,
        "\t\tprintf '%s' \"$2\" | ucode -S \"$LIBEXEC_DIR/fwlive-poll-legacy.uc\" read \"$LEGACY_POLL_SERIES\" \"$3\"",
        f"\t\texec {OWNER_PATH} collector \"$$\" \"$3\" <<FWLIVE_LEGACY_SOURCE\n$2\nFWLIVE_LEGACY_SOURCE",
    ))
    companion.chmod(0o700)
    subprocess.run(["sh", "-n", companion], check=True)
    shutil.copyfile(guard, owner)
    owner.chmod(0o700)

    text = legacy.read_text()
    start = text.index("\nfunction readAuthorized(")
    stop = text.index("\n}\n", start) + 3
    reader = replace_once(
        (lab / "legacy/read-authorized.uc").read_text(),
        "/tmp/fw1502-legacy-owner/guard",
        OWNER_PATH,
    )
    imports = 'import { cursor } from "uci";'
    text = replace_once(
        text[:start] + "\n" + reader + text[stop:],
        imports,
        imports + '\nimport { readlink } from "fs";\nimport { captureReply, publishReply } from "./reply-budget.uc";',
    )
    (closure / "guarded-legacy.uc").write_text(text)
    shutil.copyfile(lab / "reply-budget.uc", closure / "reply-budget.uc")
    for file in closure.glob("*.uc"):
        file.chmod(0o600)


def build(release, baseline, output, arch):
    image, expected = BASELINES[release]
    if arch == "aarch64_generic":
        image = ARM64_SDKS[release]
    if digest(baseline) != expected:
        raise ValueError("Unexpected baseline IPK digest")
    lab = Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory(prefix="fwlive-legacy-ipk-") as work:
        work = Path(work)
        sdk = work / "sdk"
        sdk.mkdir()
        compile_script = (lab / "legacy/build.sh").read_text()
        if compile_script.count("/tmp/fw1502-legacy-owner") != 2:
            raise ValueError("Unexpected legacy guard SDK build paths")
        (sdk / "build.sh").write_text(compile_script.replace("/tmp/fw1502-legacy-owner", LAB_PATH))
        subprocess.run(
            ["docker", "run", "--rm", "--pull", "never", "--network", "none",
             "-v", f"{lab}:/src:ro", "-v", f"{sdk}:/out",
             f"ghcr.io/openwrt/sdk@{image}", "sh", "/out/build.sh", release, arch],
            check=True,
        )

        outer, payload, control = (work / name for name in ("outer", "payload", "control"))
        unpack(baseline, outer)
        unpack(outer / "data.tar.gz", payload)
        unpack(outer / "control.tar.gz", control)
        stage_owner(lab, payload, sdk / "guard")
        metadata = control / "control"
        text = metadata.read_text()
        for field, value in (
            ("Version", VERSION),
            ("Architecture", arch),
            ("Installed-Size", str(sum(file.stat().st_size for file in payload.rglob("*") if file.is_file()))),
        ):
            text, matches = re.subn(rf"^{field}: .+$", f"{field}: {value}", text, flags=re.M)
            if matches != 1:
                raise ValueError(f"Expected one baseline {field} field")
        metadata.write_text(text)
        pack(outer / "control.tar.gz", control, ".")
        pack(outer / "data.tar.gz", payload, ".")
        output.mkdir(mode=0o700)
        artifact = output / f"luci-app-fwlive_{VERSION}_{release}_{arch}.ipk"
        pack(artifact, outer, "./debian-binary", "./data.tar.gz", "./control.tar.gz")
        (output / "SHA256SUMS").write_text(f"{digest(artifact)}  {artifact.name}\n")
        (output / "guard.sha256").write_text(digest(sdk / "guard") + "\n")
        print(artifact)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--disposable-qemu", required=True, action="store_true")
    parser.add_argument("--arch", choices=("x86_64", "aarch64_generic"), default="x86_64")
    parser.add_argument("release", choices=BASELINES)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("new_output_dir", type=Path)
    args = parser.parse_args()
    build(args.release, args.baseline.resolve(strict=True), args.new_output_dir, args.arch)
