#!/usr/bin/env python3
"""Exercise the production release guard with fake GitHub API responses."""
import hashlib
import json
import os
import runpy
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
GUARD = ROOT / "scripts/guard-release-assets.py"


class ReleaseAssets(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.assets = self.root / "assets"
        self.assets.mkdir()
        self.names = ["luci-app-fwlive_1_23.05_all.ipk", "luci-app-fwlive_1_all.apk"]
        for name in self.names:
            (self.assets / name).write_bytes(name.encode())
        self.release = {"id": 7, "tag_name": "v1.2.3", "immutable": True, "draft": False}
        self.items = [{"name": name, "digest": "sha256:" + hashlib.sha256(name.encode()).hexdigest(),
                       "state": "uploaded"} for name in self.names]
        gh = self.root / "gh"
        gh.write_text('''#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
if args[0] == "release":
    with open(os.environ["CALLS"], "a") as calls:
        calls.write(" ".join(args) + "\\n")
    if args[1:3] == ["view", "v1.2.3"]:
        print(os.environ.get("DRAFT", "false") if "isDraft" in args else os.environ.get("COUNT", "2"))
    sys.exit(0)
endpoint = args[-1]
if os.environ.get("API_FAIL") == "1":
    print("HTTP/2 500\\n\\n{}")
    sys.exit(1)
if "releases/tags/" in endpoint:
    if os.environ.get("MISSING") == "1" or json.loads(os.environ["RELEASE"]).get("draft"):
        print("HTTP/2 404\\n\\n{}")
        sys.exit(1)
    print("HTTP/2 200\\n\\n" + os.environ["RELEASE"])
elif "/assets?" in endpoint:
    if os.environ.get("ASSET_FAIL") == "1":
        sys.exit(1)
    print(os.environ["PAGES"])
elif "/releases?" in endpoint:
    if os.environ.get("LIST_FAIL") == "1":
        sys.exit(1)
    listing = [] if os.environ.get("MISSING") == "1" else [json.loads(os.environ["RELEASE"])]
    print(os.environ.get("RELEASE_PAGES", json.dumps([listing])))
else:
    if os.environ.get("REPO_FAIL") == "1":
        print("HTTP/2 404\\n\\n{}")
        sys.exit(1)
    print("HTTP/2 200\\n\\n" + os.environ.get("REPOSITORY", '{"full_name":"owner/repo"}'))
''')
        gh.chmod(0o755)

    def run_guard(self, **env):
        variables = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                         GITHUB_REPOSITORY="owner/repo", GH_TOKEN="fixture-token", RELEASE=json.dumps(self.release),
                         PAGES=json.dumps([self.items]))
        variables.update(env)
        return subprocess.run(["python3", str(GUARD), "v1.2.3", str(self.assets)],
                              env=variables, capture_output=True, text=True)

    def test_matching_paginated_and_non_package_assets(self):
        pages = [[self.items[0], {"name": "notes.txt"}], [self.items[1]]]
        result = self.run_guard(PAGES=json.dumps(pages))
        self.assertEqual((result.returncode, result.stdout.strip()), (0, "published"), result.stderr)

    def test_incomplete_mismatch_or_unavailable_evidence_fails_closed(self):
        cases = [[], self.items[:1], self.items + [self.items[0]],
                 [dict(self.items[0], digest=None), self.items[1]],
                 [dict(self.items[0], state="new"), self.items[1]],
                 [dict(self.items[0], digest="sha256:" + "0" * 64), self.items[1]],
                 [dict(self.items[0], name="extra.ipk"), self.items[1]]]
        for items in cases:
            with self.subTest(items=items):
                result = self.run_guard(PAGES=json.dumps([items]))
                self.assertNotEqual(result.returncode, 0)
        self.release["immutable"] = False
        self.assertNotEqual(self.run_guard(PAGES=json.dumps([self.items[:1]])).returncode, 0)
        self.assertEqual(self.run_guard().stdout.strip(), "published")
        self.release["immutable"] = True
        self.assertNotEqual(self.run_guard(PAGES="not json").returncode, 0)
        self.assertNotEqual(self.run_guard(API_FAIL="1").returncode, 0)
        self.assertNotEqual(self.run_guard(ASSET_FAIL="1").returncode, 0)
        self.assertNotEqual(self.run_guard(MISSING="1", REPO_FAIL="1").returncode, 0)
        self.release.pop("immutable")
        self.assertNotEqual(self.run_guard().returncode, 0)

    def test_new_draft_and_mutable_releases(self):
        result = self.run_guard(MISSING="1")
        self.assertEqual((result.returncode, result.stdout.strip()), (0, "missing"))
        for immutable, draft in ((True, True), (False, True)):
            self.release.update(immutable=immutable, draft=draft)
            result = self.run_guard()
            self.assertEqual((result.returncode, result.stdout.strip()), (0, "draft"))

    def test_missing_lookup_fails_closed_on_ambiguous_evidence(self):
        self.assertNotEqual(self.run_guard(MISSING="1", GH_TOKEN="").returncode, 0)
        for repository in ({}, {"full_name": "owner/another"}, {"full_name": True}):
            with self.subTest(repository=repository):
                self.assertNotEqual(self.run_guard(MISSING="1", REPOSITORY=json.dumps(repository)).returncode, 0)
        for pages in ("not json", "[]", "{}", "[{}]", "[[{}]]", "[[null]]", '[[{"tag_name":""}]]'):
            with self.subTest(pages=pages):
                self.assertNotEqual(self.run_guard(MISSING="1", RELEASE_PAGES=pages).returncode, 0)
        self.assertNotEqual(self.run_guard(MISSING="1", LIST_FAIL="1").returncode, 0)
        self.assertNotEqual(self.run_guard(MISSING="1", RELEASE_PAGES=json.dumps([[self.release]])).returncode, 0)
        self.release["draft"] = True
        pages = [[{"tag_name": "v9.9.9"}], [self.release]]
        self.assertEqual(self.run_guard(RELEASE_PAGES=json.dumps(pages)).stdout.strip(), "draft")
        pages.append([self.release])
        self.assertNotEqual(self.run_guard(RELEASE_PAGES=json.dumps(pages)).returncode, 0)

    def test_hashing_works_without_file_digest_and_across_chunks(self):
        module = runpy.run_path(str(GUARD))
        package = self.assets / self.names[0]
        data = b"a" * ((1 << 20) + 1)
        package.write_bytes(data)
        from unittest.mock import patch
        with patch.object(hashlib, "file_digest", None, create=True):
            self.assertEqual(module["local_assets"](self.assets)[self.names[0]],
                             "sha256:" + hashlib.sha256(data).hexdigest())

    def test_draft_extra_package_fails_before_upload(self):
        self.release["draft"] = True
        extra = {"name": "old-version.ipk", "state": "uploaded", "digest": "sha256:" + "0" * 64}
        result = self.run_guard(PAGES=json.dumps([self.items + [extra]]))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("extra package", result.stderr)
        result = self.run_guard(PAGES=json.dumps([self.items[:1]]))
        self.assertEqual((result.returncode, result.stdout.strip()), (0, "draft"))
        self.assertNotEqual(self.run_guard(ASSET_FAIL="1").returncode, 0)

    def test_final_workflow_guard_requires_published_matching_assets(self):
        module = runpy.run_path(str(ROOT / "tests/release-tag-validation.test.py"))
        guard = module["script"]("Verify published release before deploy", module["BUILD_STEPS"])
        current = self.root / ".ci-sdk-copyout-tools/scripts"
        current.mkdir(parents=True)
        shutil.copy(GUARD, current / "guard-release-assets.py")
        shutil.move(str(self.assets), self.root / "fwlive-release-assets")
        env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                   GITHUB_REPOSITORY="owner/repo", GH_TOKEN="fixture-token", RELEASE=json.dumps(self.release),
                   PAGES=json.dumps([self.items]), RUNNER_TEMP=str(self.root), FWLIVE_RELEASE_TAG="v1.2.3")
        for overrides, expected in [({}, True), ({"MISSING": "1"}, False),
                                    ({"RELEASE": json.dumps(dict(self.release, draft=True))}, False),
                                    ({"PAGES": json.dumps([self.items[:1]])}, False)]:
            result = subprocess.run(["bash", "-eo", "pipefail", "-c", guard], cwd=self.root,
                                    env=dict(env, **overrides), capture_output=True, text=True)
            self.assertEqual(result.returncode == 0, expected, result.stderr)

    def test_actual_upload_step_new_draft_and_published(self):
        module = runpy.run_path(str(ROOT / "tests/release-tag-validation.test.py"))
        upload = module["script"]("Upload GitHub Release assets", module["BUILD_STEPS"])
        current = self.root / ".ci-sdk-copyout-tools/scripts"
        current.mkdir(parents=True)
        shutil.copy(GUARD, current / "guard-release-assets.py")
        lib = self.root / "scripts/lib"
        lib.mkdir(parents=True)
        (lib / "feed-publish.sh").write_text("feed_publish_release_notes_file() { return 1; }\n")
        shutil.move(str(self.assets), self.root / "fwlive-release-assets")
        calls = self.root / "calls"
        env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                   GITHUB_REPOSITORY="owner/repo", GH_TOKEN="fixture-token", RELEASE=json.dumps(self.release),
                   PAGES=json.dumps([self.items]), RUNNER_TEMP=str(self.root),
                   FWLIVE_RELEASE_TAG="v1.2.3", FWLIVE_PKG_VERSION="1", CALLS=str(calls))
        scenarios = [({}, []), ({"MISSING": "1"}, ["release create"]),
                     ({"RELEASE": json.dumps(dict(self.release, draft=True)), "DRAFT": "true", "COUNT": "0"},
                      ["release delete", "release create"]),
                     ({"RELEASE": json.dumps(dict(self.release, draft=True)), "DRAFT": "true"},
                      ["release upload", "release edit"]),
                     ({"RELEASE": json.dumps(dict(self.release, immutable=False))}, [])]
        for overrides, expected in scenarios:
            with self.subTest(overrides=overrides):
                calls.write_text("")
                result = subprocess.run(["bash", "-eo", "pipefail", "-c", upload], cwd=self.root,
                                        env=dict(env, **overrides), capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                commands = calls.read_text()
                for command in expected:
                    self.assertIn(command, commands)
                if not expected:
                    self.assertEqual(commands, "")
        calls.write_text("")
        result = subprocess.run(["bash", "-eo", "pipefail", "-c", upload], cwd=self.root,
                                env=dict(env, PAGES=json.dumps([self.items[:1]])),
                                capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(calls.read_text(), "")
        result = subprocess.run(["bash", "-eo", "pipefail", "-c", upload], cwd=self.root,
                                env=dict(env, RELEASE=json.dumps(dict(self.release, draft=True)),
                                         DRAFT="false"),
                                capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("changed state during draft recovery", result.stderr)
        self.assertEqual(calls.read_text().splitlines(), ["release view v1.2.3 --json isDraft -q .isDraft"])
        calls.write_text("")
        extra = {"name": "old-version.ipk", "state": "uploaded"}
        result = subprocess.run(["bash", "-eo", "pipefail", "-c", upload], cwd=self.root,
                                env=dict(env, RELEASE=json.dumps(dict(self.release, draft=True)),
                                         PAGES=json.dumps([self.items + [extra]])),
                                capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(calls.read_text(), "")


if __name__ == "__main__":
    unittest.main()
