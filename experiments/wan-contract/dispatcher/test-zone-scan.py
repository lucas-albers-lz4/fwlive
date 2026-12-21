#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Repeat the disposable WAN experiments retaining only zone sections."""

import os
from pathlib import Path
import runpy
import tempfile

boundary = runpy.run_path(str(Path(__file__).with_name("test-boundaries.py")))
native = boundary["experiment"]
t = native["t"]


def narrow(root):
    # Keep selectZone's existing validation and original UCI indices.
    native["replace"](
        root / "usr/libexec/fwlive-wan-native/direct.uc",
        """const all = ctx.get_all('firewall');
	if (type(all) != 'object')""",
        """const all = {};
	let invalid = false;
	const ok = ctx.foreach('firewall', 'zone', (section) => {
		if (section['.type'] !== 'zone')
			return;
		const id = section['.name'];
		if (type(id) !== 'string' || exists(all, id)) {
			invalid = true;
			return;
		}
		all[id] = section;
	});
	if (!ok || invalid)""",
    )


def interleaved(tmp):
    # Compare against the full get_all() native writer. The capture path
    # still walks every section, so a renumbered index must fail identity.
    roots = [tmp / "original", tmp / "filtered"]
    for root in roots:
        t["prepare"](root, True)
        native["install"](root)
    narrow(roots[1])
    for anonymous in (False, True):
        results = []
        for root in roots:
            tree = tmp / str(anonymous) / root.name
            t["initialize"](tree)
            target = "config zone" if anonymous else "config zone 'target'"
            config = tree / boundary["BASE"]
            config.write_text(
                f"""config rule
 option name 'before'
config zone 'first'
 option name 'other'
 option log '4'
config rule
 option name 'between'
{target}
 option name 'backup'
 list network 'wan6'
 option log '2'
config rule
 option name 'after'
"""
                + t["FIREWALL"]
            )
            changes = []
            for action in ("enable", "disable"):
                reply, paths = boundary["call"](root, tree, action)
                expected = "@zone[1]" if anonymous else "target"
                assert reply == dict(ok=True, changed=True, wan_zone=expected), reply
                assert paths == [t["UC"], *t["RELOAD"]]
                assert boundary["masks"](tree, boundary["BASE"]) == [
                    4,
                    3 if action == "enable" else 2,
                    2,
                    4,
                ]
                changes.append(t["snapshot"](tree))
            results.append(changes)
        assert results[0] == results[1]
        print("PASS interleaved rules", expected)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("assertions required")
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        interleaved(tmp)
        native["main"](tmp / "matrix", narrow)
        boundary["main"](tmp / "limits", narrow)
