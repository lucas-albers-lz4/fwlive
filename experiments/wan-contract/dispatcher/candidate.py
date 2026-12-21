# SPDX-License-Identifier: Apache-2.0
"""Assemble the WAN candidate in a private, unpacked C1 source tree."""

from pathlib import Path
import shutil

HERE = Path(__file__).resolve().parent


def install_candidate(root):
    app = root / "usr/libexec/fwlive-poll"
    wan = root / "usr/libexec/fwlive-wan-native"
    # Only the original adapter calls the separate preflight worker.
    (app / "wan.sh").unlink()
    (wan / "preflight-entry.uc").unlink()
    (wan / "preflight.uc").unlink()
    toggle = wan / "toggle.sh"
    source = toggle.read_text()
    start = source.index("native_wan_toggle() {")
    end = source.index("native_wan_restore() {", start)
    toggle.write_text(source[:start] + source[end:])
    for name in ("dispatcher.uc", "wan-compat.sh"):
        shutil.copyfile(HERE / name, app / name)
    (app / "wan-compat.sh").chmod(0o700)
    for name in ("owner-binding.uc", "native-owner.uc", "direct-preflight.uc"):
        shutil.copyfile(HERE.parent / name, wan / name)
    (wan / "installed-map.uc").rename(wan / "original-map.uc")
    for name in ("installed-map.uc", "dispatch-toggle.uc", "compat-check.uc"):
        shutil.copyfile(HERE / name, wan / name)
