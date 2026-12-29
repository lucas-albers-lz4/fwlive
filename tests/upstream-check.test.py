#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise the public comparison command in disposable repositories."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

APP = Path("applications/luci-app-fwlive")
LIB = Path("libs/luci-lib-fwlive")
LOCALE = APP / "po/es/app.po"
POT = APP / "po/templates/app.pot"


def snapshot(root):
    return {path.relative_to(root): (path.lstat().st_mode, path.read_bytes())
            for path in root.rglob("*") if path.is_file()}


class Comparison(unittest.TestCase):
    def git(self, *args):
        # Isolate even the first git init from the caller's checkout and configuration.
        env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)
        return subprocess.check_output(["git", "-C", self.repo, *args], env=env, text=True).strip()

    def commit(self):
        self.git("add", ".")
        self.git("-c", "user.name=Test", "-c", "user.email=fixture@example.org",
                 "commit", "--no-gpg-sign", "-qm", "fixture")
        return self.git("rev-parse", "HEAD")

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.repo = root / "LuCI repo"
        self.pair = root / "local pair"
        self.script = root / "upstream-check.py"
        shutil.copy(Path(__file__).resolve().parents[1] / "scripts" / self.script.name, self.script)
        self.repo.mkdir()
        self.git("init", "-q", "--object-format=sha1")
        self.git("config", "core.filemode", "true")
        for path in [APP / "Makefile", LIB / "Makefile", APP / "view.js", LIB / "worker", POT, LOCALE]:
            for tree in [self.repo, self.pair]:
                if tree == self.pair and path == LOCALE:
                    continue
                (tree / path).parent.mkdir(parents=True, exist_ok=True)
                (tree / path).write_text("base")
        base = self.commit()
        (self.pair / "LOCAL-ONLY").write_text(
            f"Local build fixture only. Do not deploy or publish. Source {base}\n")
        self.record = root / "upstream-baseline.json"
        self.record.write_text(json.dumps({
            "source_version": "1", "source_commit": base, "luci_commit": base,
            "packages": {str(p): self.git("rev-parse", f"HEAD:{p}") for p in [APP, LIB]},
        }))

    def check(self, status, ref="HEAD", *, env=None):
        before = snapshot(self.pair), snapshot(self.repo)
        result = subprocess.run([sys.executable, self.script, "--pair", self.pair,
                                 "--luci-tree", self.repo, "--luci-ref", ref],
                                text=True, capture_output=True, env=env)
        self.assertEqual(result.returncode, status, result.stdout + result.stderr)
        self.assertEqual(before, (snapshot(self.pair), snapshot(self.repo)))
        return result.stdout

    def test_comparison_ignores_inherited_repository(self):
        # Both repositories have the pinned baseline. Only the requested one advanced.
        other = self.repo.parent / "old checkout"
        shutil.copytree(self.repo, other)
        (self.repo / APP / "view.js").write_text("upstream correction")
        self.commit()
        env = dict(os.environ, GIT_DIR=str(other / ".git"))
        self.assertIn("upstream only", self.check(1, env=env))

    def test_fixture_ignores_inherited_repository(self):
        # Start before the child fixture's git init, config, add and commit.
        self.git("config", "core.filemode", "false")
        (self.repo / "pending").write_text("unrelated staged change")
        self.git("add", "pending")
        for key, name in (("GIT_DIR", ".git"), ("GIT_INDEX_FILE", ".git/index")):
            with self.subTest(key=key):
                other = self.repo.parent / key
                shutil.copytree(self.repo, other)
                before = snapshot(other)
                result = subprocess.run(
                    [sys.executable, Path(__file__).resolve(), "Comparison.test_reconcile"],
                    cwd=self.repo.parent, env={**os.environ, key: str(other / name)},
                    text=True, capture_output=True,
                )
                self.assertEqual(before, snapshot(other))
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_reconcile(self):
        view = APP / "view.js"
        (self.repo / view).write_text("upstream correction")
        (self.repo / LOCALE).write_text("Weblate update")
        (self.pair / LIB / "new.uc").write_text("candidate")
        self.commit()
        output = self.check(1)
        self.assertIn("upstream only", output)
        self.assertIn("candidate only", output)
        self.assertIn("preserve Weblate", output)
        (self.pair / view).write_text("different")
        self.assertIn("conflict", self.check(1))
        shutil.copy(self.repo / view, self.pair / view)
        self.assertIn("already incorporated", self.check(0))

    def test_template_and_mode(self):
        (self.repo / POT).write_text("updated template")
        (self.repo / LIB / "worker").chmod(0o755)
        self.commit()
        self.assertEqual(self.check(1).count("upstream only"), 2)
        (self.pair / LIB / "worker").chmod(0o755)
        (self.pair / POT).write_text("updated template")
        self.check(0)

    def test_add_delete_and_locale(self):
        (self.repo / LIB / "worker").unlink()
        (self.repo / LIB / "new").write_text("new")
        (self.repo / LOCALE).unlink()
        self.commit()
        self.assertEqual(self.check(1).count("upstream only"), 2)
        (self.pair / LIB / "worker").unlink()
        (self.pair / LIB / "new").write_text("new")
        self.check(0)

    def test_bad_inputs(self):
        self.check(2, "missing-ref")
        (self.pair / LOCALE).parent.mkdir()
        (self.pair / LOCALE).write_text("foreign catalog")
        self.check(2)
        (self.pair / LOCALE).unlink()
        (self.pair / LIB / "link").symlink_to("worker")
        self.check(2)
        (self.pair / LIB / "link").unlink()
        (self.pair / APP / "Makefile").unlink()
        self.check(2)

    def test_bad_tree_pin(self):
        data = json.loads(self.record.read_text())
        data["packages"][str(APP)] = "0" * 40
        self.record.write_text(json.dumps(data))
        self.check(2)


if __name__ == "__main__":
    unittest.main()
