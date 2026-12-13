#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Replay isolated native UCI output through the shipped shell and lab worker."""

import json
import os
from pathlib import Path
import resource
import shutil
import signal
import subprocess
import tempfile
import unittest


HERE = Path(__file__).resolve().parent
RPC = HERE.parents[1] / "openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive"
FIRST = "config rule\n option name 'Allow_SSH'\n option target 'ACCEPT'\n"
CONFLICT = FIRST.replace("ACCEPT", "DROP")
LABELS = {"Allow_SSH": "Allow_SSH", "allow-ssh": "Allow_SSH"}
TARGETS = {"Allow_SSH": "ACCEPT", "allow-ssh": "ACCEPT"}
NFT = {"allow-ssh": "Nft_SSH"}


def reply(labels, targets=None, *, truncated=False, nft=True):
    return dict(backend="nft" if nft else "unknown", rules=labels,
                targets=targets or {}, target_folds={"allow-ssh": True} if targets else {},
                truncated=truncated, **({} if nft else {"error": "no_backend"}))


class RulesUci(unittest.TestCase):
    def setUp(self):
        private = tempfile.TemporaryDirectory(prefix="fwlive-rules-")
        self.addCleanup(private.cleanup)
        self.work = Path(private.name)
        for subdir in ("config", "overrides", "delta", "bin"):
            (self.work / subdir).mkdir()
        self.uci = Path(os.environ["FWLIVE_TEST_UCI_NATIVE"])
        self.assertTrue(self.uci.is_absolute())
        self.worker = [os.environ["UCODE_BIN"]]
        self.assertTrue(Path(self.worker[0]).is_absolute())
        if os.environ.get("UCODE_MODULE_DIR"):
            self.worker.extend(["-L", os.environ["UCODE_MODULE_DIR"]])
        self.worker.extend(["-S", HERE / "rules.uc"])
        self.busybox = shutil.which("busybox")
        self.assertIsNotNone(self.busybox)
        # Only fixture commands can resolve through PATH. Never invoke live nft.
        for name in ("awk", "cat", "dirname", "mktemp", "rm", "sed"):
            (self.work / "bin" / name).symlink_to(self.busybox)
        self.stub("uci", """[ "$*" = '-q show firewall' ] || exit 1
cat firewall.show || exit 1
exit "$UCI_STATUS"
""")
        self.stub("nft", """[ "$*" = 'list ruleset' ] || exit 1
echo 'log prefix "allow-ssh" comment "!fw4: Nft_SSH"'
exit "$NFT_STATUS"
""")

    def stub(self, name, script):
        path = self.work / "bin" / name
        path.write_text("#!/bin/sh\n" + script)
        path.chmod(0o700)

    def capture(self, config, limit=None):
        # Some builds also consult the default savedir despite -t.
        for delta in ("/tmp/.uci/firewall", "/var/run/uci/firewall"):
            self.assertFalse(os.path.lexists(delta), f"ambient UCI delta at {delta}")
        (self.work / "config/firewall").write_text(config)

        def cap_output():
            resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
            resource.setrlimit(resource.RLIMIT_FSIZE, (limit, limit))

        path = self.work / "firewall.show"
        with path.open("wb") as output:
            result = subprocess.run(
                [self.uci, "-c", "config", "-C", "overrides", "-t", "delta",
                 "-q", "show", "firewall"], cwd=self.work, stdout=output,
                preexec_fn=cap_output if limit is not None else None, timeout=10)
        self.status = result.returncode
        return path.read_bytes()

    def compare(self, shell, worker, *, nft=True):
        env = dict(os.environ, PATH=str(self.work / "bin"), LC_ALL="C",
                   UCI_STATUS=str(self.status if self.status >= 0 else 128 - self.status),
                   NFT_STATUS="0" if nft else "1")
        for command, expected in (([self.busybox, "ash", RPC, "call", "rules"], shell),
                                  (self.worker, worker)):
            with self.subTest(command=command[0]):
                raw = subprocess.check_output(command, cwd=self.work, env=env,
                                              input=b"{}\n", timeout=10)
                self.assertLessEqual(len(raw), 65536)
                self.assertEqual(json.loads(raw), expected)

    def test_incomplete_record_stream(self):
        prefix = self.capture(FIRST)
        self.assertEqual(self.status, 0)
        self.compare(reply(LABELS, TARGETS), reply(LABELS, TARGETS))
        complete = self.capture(FIRST + CONFLICT)
        self.assertEqual(self.status, 0)
        self.assertTrue(complete.startswith(prefix) and b"'DROP'" in complete[len(prefix):])
        self.compare(reply(LABELS), reply(LABELS))

        # Limit only this CLI child's regular-file output to one whole rule.
        self.assertEqual(self.capture(FIRST + CONFLICT, len(prefix)), prefix)
        self.assertEqual(self.status, -signal.SIGXFSZ)
        self.compare(reply(LABELS, TARGETS), reply(NFT))
        self.compare(reply(LABELS, TARGETS, nft=False), reply({}, nft=False), nft=False)

        # Missing target metadata on a named duplicate still makes the
        # complete source ambiguous. Keep the label and omit both targets.
        self.capture(FIRST + "config rule 'duplicate'\n option name 'Allow_SSH'\n")
        self.assertEqual(self.status, 0)
        self.compare(reply(LABELS), reply(LABELS))

        self.assertEqual(self.capture(FIRST + "config rule\n option name 'unterminated"), b"")
        self.assertGreater(self.status, 0)
        self.compare(reply(NFT), reply(NFT))

    def test_cli_line_limit(self):
        for extra in (0, 1):
            size = 128 * 1024 + extra
            value = "x" * (size - len("firewall.@rule[0].note=''"))
            dump = self.capture(FIRST + f" option note '{value}'\n")
            self.assertEqual(self.status, 0)
            self.assertEqual(len(dump.splitlines()[-1]), size)
            self.compare(reply(LABELS, TARGETS),
                         reply(NFT, truncated=True) if extra else reply(LABELS, TARGETS))


if __name__ == "__main__":
    unittest.main()
