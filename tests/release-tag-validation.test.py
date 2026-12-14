#!/usr/bin/env python3
"""Execute the inline publish guards in disposable Git fixtures (no publication)."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


WORKFLOW = Path(__file__).resolve().parents[1] / ".github/workflows/publish-packages.yml"
def job_steps(name):
    # Restrict extraction to the named job; fail closed if its structure changes.
    match = re.search(rf"^  {re.escape(name)}:\n(.*?)(?=^  \S|\Z)", WORKFLOW.read_text(), re.M | re.S)
    if not match:
        raise AssertionError(f"missing workflow job: {name}")
    return re.split(r"^      - ", match[1], flags=re.M)[1:]


BUILD_STEPS = job_steps("build-publish")
SMOKE_STEPS = job_steps("smoke-from-feed")


def step(name, steps):
    return next(s for s in steps if s.startswith(f"name: {name}\n"))


def script(name, steps):
    block = step(name, steps).split("        run: |\n", 1)[1]
    lines = []
    for line in block.splitlines():
        if line and not line.startswith("          "):
            break
        lines.append(line[10:])
    return "\n".join(lines)


class ReleaseTagValidation(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.envfile = self.root / "github-env"
        self.envfile.touch()
        self.outputfile = self.root / "github-output"
        self.outputfile.touch()
        self.env = dict(os.environ, GITHUB_ENV=str(self.envfile),
                        GITHUB_OUTPUT=str(self.outputfile), TAG="v1.2.3",
                        EVENT_NAME="workflow_dispatch",
                        GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_SHA="",
                        GITHUB_REF="refs/heads/master",
                        FWLIVE_RELEASE_TAG="v1.2.3", GIT_CONFIG_NOSYSTEM="1",
                        GIT_CONFIG_GLOBAL=os.devnull)

    def run_guard(self, name, job="build-publish", **env):
        steps = BUILD_STEPS if job == "build-publish" else SMOKE_STEPS
        return subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", script(name, steps)],
                              cwd=self.root, env=dict(self.env, **env), capture_output=True, text=True)

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, env=self.env,
                                       stderr=subprocess.DEVNULL, text=True).strip()

    def init_repo(self):
        self.git("init", "-q")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("config", "user.name", "Fixture")
        self.git("commit", "--allow-empty", "-qm", "first")
        return self.git("rev-parse", "HEAD")

    def test_optional_profile_build_reproducibility_and_smoke(self):
        scripts = self.root / "scripts"
        scripts.mkdir()
        for helper in ("docker-sdk.sh", "verify-reproducible-build.sh", "validate-feed-smoke.sh"):
            path = scripts / helper
            path.write_text('#!/bin/sh\nprintf "%s" "${0##*/}"; [ "$#" -eq 0 ] || printf " %s" "$@"; printf "\\n"\n')
            path.chmod(0o755)
        self.init_repo()
        lib = self.root / ".ci-sdk-copyout-tools/scripts/lib"
        lib.mkdir(parents=True)
        for helper in ("sdk-matrix.sh", "feeds-lock.sh", "feed-publish.sh", "sdk-secret-pin.sh"):
            shutil.copy(WORKFLOW.parents[2] / "scripts/lib" / helper, lib / helper)

        app = self.root / "openwrt-feed/luci-app-fwlive"
        runtime = self.root / "openwrt-feed/fwlive-poll-runtime"
        app.mkdir(parents=True)
        runtime.mkdir()
        (app / "Makefile").write_text("PKG_VERSION:=1.2.3\nPKG_RELEASE:=1\n")
        (runtime / "Makefile").write_text("PKG_VERSION:=1\nPKG_RELEASE:=1\n")
        marker = app / "apk-recipe-profile"
        fetch = step("Fetch current release helpers", BUILD_STEPS)
        self.assertIn("ref: ${{ github.workflow_sha }}", fetch)
        self.assertIn("scripts/stage-optional-apk-feed.sh", fetch)
        self.assertIn("scripts/lib/feed-apk-profile.py", fetch)

        stock_build = [f"docker-sdk.sh build --target x86-64 --version {version}"
                       for version in ("23.05", "24.10", "25.12")]
        for profile, build_calls, verify_calls, smoke_call in (
            ("stock", stock_build, ["verify-reproducible-build.sh"],
             "validate-feed-smoke.sh --version 24.10"),
            ("optional-install-if-v1", [*stock_build, "docker-sdk.sh build --target armsr-armv8 --version 25.12"],
             ["verify-reproducible-build.sh", "verify-reproducible-build.sh --target armsr-armv8 --version 25.12"],
             "validate-feed-smoke.sh --version 25.12 --expect-optional-profile"),
        ):
            with self.subTest(profile=profile):
                if profile != "stock":
                    marker.write_text(profile + "\n")
                self.git("add", "openwrt-feed")
                self.envfile.write_text("")
                self.outputfile.write_text("")
                result = self.run_guard("Select checked-out APK recipe")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.outputfile.read_text(), f"profile={profile}\n")
                self.assertEqual(self.envfile.read_text(), f"FWLIVE_APK_RECIPE_PROFILE={profile}\n")
                build_env = {"FWLIVE_APK_RECIPE_PROFILE": profile, "GITHUB_WORKSPACE": str(self.root),
                             "SOURCE_DATE_EPOCH": "1700000000"}
                build = self.run_guard("Build packages (23.05, 24.10, 25.12)", **build_env)
                self.assertEqual(build.returncode, 0, build.stderr)
                calls = [line for line in build.stdout.splitlines() if line.startswith("docker-sdk.sh ")]
                self.assertEqual(calls, build_calls)
                if profile != "stock":
                    self.assertEqual(int((app / "Makefile").stat().st_mtime), 1700000000)
                    self.assertEqual(int((runtime / "Makefile").stat().st_mtime), 1700000000)
                    self.assertEqual(int(runtime.stat().st_mtime), 1700000000)
                repro = self.run_guard("Verify reproducible builds", **build_env)
                self.assertEqual(repro.returncode, 0, repro.stderr)
                self.assertEqual(repro.stdout.splitlines(), verify_calls)
                smoke = self.run_guard("Feed smoke (single reference cell)", job="smoke-from-feed",
                                       APK_PROFILE=profile, SMOKE_VERSION="auto")
                self.assertEqual(smoke.returncode, 0, smoke.stderr)
                self.assertEqual(smoke.stdout.splitlines()[-1], smoke_call)

        smoke = self.run_guard("Feed smoke (single reference cell)", job="smoke-from-feed",
                               APK_PROFILE="optional-install-if-v1", SMOKE_VERSION="24.10")
        self.assertEqual(smoke.returncode, 0, smoke.stderr)
        self.assertTrue(smoke.stdout.endswith("--version 24.10\n"))
        smoke = self.run_guard("Feed smoke (single reference cell)", job="smoke-from-feed",
                               APK_PROFILE="optional-install-if-v1", SMOKE_VERSION="25.12.5")
        self.assertEqual(smoke.returncode, 0, smoke.stderr)
        self.assertTrue(smoke.stdout.endswith("--version 25.12.5 --expect-optional-profile\n"))
        marker.write_text("invalid\n")
        self.assertNotEqual(self.run_guard("Select checked-out APK recipe").returncode, 0)
        self.assertIn('"${FWLIVE_PKG_VERSION}" feed-staging',
                      script("Stage and verify release assets before deploy", BUILD_STEPS))

    def test_only_marked_staging_uses_workflow_signer(self):
        checkout = self.root / "scripts"
        workflow = self.root / ".ci-sdk-copyout-tools/scripts"
        (checkout / "lib").mkdir(parents=True)
        (workflow / "lib").mkdir(parents=True)
        runner = self.root / "runner-temp"
        runner.mkdir()
        original = {
            "publish-packages.sh": "#!/bin/sh\nprintf 'tag publisher %s\\n' \"$1\"\n",
            "stage-optional-apk-feed.sh": "tag stager\n",
            "lib/feed-apk-profile.py": "tag validator\n",
        }
        reviewed = {
            "publish-packages.sh": "#!/bin/sh\nprintf 'workflow publisher %s\\n' \"$1\"\n",
            "stage-optional-apk-feed.sh": "workflow stager\n",
            "lib/feed-apk-profile.py": "workflow validator\n",
        }
        for path in original:
            (checkout / path).write_text(original[path])
            (workflow / path).write_text(reviewed[path])
        (checkout / "publish-packages.sh").chmod(0o755)

        result = self.run_guard("Stage signed feed", FWLIVE_APK_RECIPE_PROFILE="stock", RUNNER_TEMP=str(runner))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "tag publisher feed-staging\n")
        self.assertEqual(list(runner.iterdir()), [])
        result = self.run_guard("Stage signed feed", FWLIVE_APK_RECIPE_PROFILE="optional-install-if-v1",
                                RUNNER_TEMP=str(runner))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "workflow publisher feed-staging\n")
        for path in original:
            self.assertEqual((checkout / path).read_text(), reviewed[path])
            self.assertEqual((runner / (Path(path).name + ".release-tag")).read_text(), original[path])

    def test_order_and_qualified_checkout(self):
        self.assertTrue(BUILD_STEPS[0].startswith("name: Resolve release tag\n"))
        self.assertTrue(BUILD_STEPS[1].startswith("uses: actions/checkout@"))
        self.assertIn("id: release-tag\n", BUILD_STEPS[0])
        self.assertIn("ref: refs/tags/${{ steps.release-tag.outputs.tag }}\n", BUILD_STEPS[1])
        self.assertIn("persist-credentials: false", BUILD_STEPS[1])
        self.assertEqual(BUILD_STEPS[2], step("Verify release tag commit", BUILD_STEPS))
        self.assertGreater(BUILD_STEPS.index(step("Install validation tools", BUILD_STEPS)), 2)
        self.assertIn("npm ci", step("Install validation tools", BUILD_STEPS))

        self.assertTrue(SMOKE_STEPS[0].startswith("name: Resolve release tag\n"))
        self.assertTrue(SMOKE_STEPS[1].startswith("uses: actions/checkout@"))
        self.assertIn("id: smoke-release-tag\n", SMOKE_STEPS[0])
        self.assertIn("ref: refs/tags/${{ steps.smoke-release-tag.outputs.tag }}\n", SMOKE_STEPS[1])
        verify_index = SMOKE_STEPS.index(step("Verify release tag commit", SMOKE_STEPS))
        deps_index = SMOKE_STEPS.index(step("Install lab dependencies", SMOKE_STEPS))
        self.assertLess(verify_index, deps_index)

    def test_sdk_output_directories_are_runner_owned_before_rebuild(self):
        ownership = step("Fix SDK cache and output permissions", BUILD_STEPS)
        verify = step("Verify reproducible builds", BUILD_STEPS)
        self.assertLess(BUILD_STEPS.index(ownership), BUILD_STEPS.index(verify))
        self.assertIn('sdk_matrix_reject_symlink_path "$PWD/out"', ownership)
        self.assertIn('[[ -d "$PWD/out" ]] ||', ownership)
        self.assertIn('out_uid="$(id -u)"', ownership)
        self.assertIn('out_gid="$(id -g)"', ownership)
        self.assertIn('sudo find "$PWD/out" -type d -exec chown "$out_uid:$out_gid" {} +', ownership)
        self.assertIn("Package bytes and file modes remain unchanged.", ownership)

    def test_reproducibility_overlays_current_helper_and_restores_tag_helper(self):
        fetch = step("Fetch current release helpers", BUILD_STEPS)
        install = step("Install current SDK copy-out helper", BUILD_STEPS)
        verify = step("Verify reproducible builds", BUILD_STEPS)
        restore = step("Restore release-tag SDK helper", BUILD_STEPS)
        install_feed = step("Install current feed publish helper", BUILD_STEPS)
        stage = step("Stage signed feed", BUILD_STEPS)
        upload = step("Upload GitHub Release assets", BUILD_STEPS)
        restore_feed = step("Restore release-tag feed publish helper", BUILD_STEPS)
        self.assertLess(BUILD_STEPS.index(fetch), BUILD_STEPS.index(install))
        self.assertLess(BUILD_STEPS.index(install), BUILD_STEPS.index(verify))
        self.assertLess(BUILD_STEPS.index(verify), BUILD_STEPS.index(restore))
        self.assertLess(BUILD_STEPS.index(restore), BUILD_STEPS.index(stage))
        self.assertLess(BUILD_STEPS.index(install_feed), BUILD_STEPS.index(stage))
        asset_guard = step("Stage and verify release assets before deploy", BUILD_STEPS)
        deploy = step("Deploy to GitHub Pages (fwlive-packages)", BUILD_STEPS)
        self.assertLess(BUILD_STEPS.index(stage), BUILD_STEPS.index(asset_guard))
        final_guard = step("Verify published release before deploy", BUILD_STEPS)
        self.assertLess(BUILD_STEPS.index(asset_guard), BUILD_STEPS.index(upload))
        self.assertLess(BUILD_STEPS.index(upload), BUILD_STEPS.index(final_guard))
        self.assertLess(BUILD_STEPS.index(final_guard), BUILD_STEPS.index(deploy))
        self.assertIn(".ci-sdk-copyout-tools/scripts/guard-release-assets.py", final_guard)
        self.assertIn("scripts/guard-release-assets.py", fetch)
        self.assertIn(".ci-sdk-copyout-tools/scripts/guard-release-assets.py", asset_guard)
        self.assertIn(".ci-sdk-copyout-tools/scripts/guard-release-assets.py", upload)
        self.assertLess(BUILD_STEPS.index(upload), BUILD_STEPS.index(restore_feed))
        self.assertIn("uses: actions/checkout@", fetch)
        self.assertIn("repository: lucas-albers-lz4/fwlive", fetch)
        self.assertIn("ref: ${{ github.workflow_sha }}", fetch)
        self.assertIn("path: .ci-sdk-copyout-tools", fetch)
        self.assertIn("scripts/lib/sdk-matrix.sh", fetch)
        self.assertIn("scripts/lib/feed-publish.sh", fetch)
        self.assertIn("persist-credentials: false", fetch)
        self.assertIn('cp -- scripts/lib/sdk-matrix.sh "$RUNNER_TEMP/sdk-matrix-release-tag.sh"', install)
        self.assertIn("install -m 0755 .ci-sdk-copyout-tools/scripts/lib/sdk-matrix.sh scripts/lib/sdk-matrix.sh", install)
        self.assertIn("if: always()", restore)
        self.assertIn('install -m 0755 "$RUNNER_TEMP/sdk-matrix-release-tag.sh" scripts/lib/sdk-matrix.sh', restore)
        self.assertIn('cp -- scripts/lib/feed-publish.sh "$RUNNER_TEMP/feed-publish-release-tag.sh"', install_feed)
        self.assertIn("install -m 0755 .ci-sdk-copyout-tools/scripts/lib/feed-publish.sh scripts/lib/feed-publish.sh", install_feed)
        self.assertIn("if: always()", restore_feed)
        self.assertIn('install -m 0755 "$RUNNER_TEMP/feed-publish-release-tag.sh" scripts/lib/feed-publish.sh', restore_feed)
        self.assertIn("rm -rf .ci-sdk-copyout-tools", restore_feed)

    def test_old_tag_helpers_are_overlaid_and_restored(self):
        names = ("scripts/lib/sdk-matrix.sh", "scripts/lib/feed-publish.sh",
                 "scripts/lib/feed-keys.sh", "scripts/validate-feed-keys.sh")
        for name in names:
            old = self.root / name
            new = self.root / ".ci-sdk-copyout-tools" / name
            old.parent.mkdir(parents=True, exist_ok=True)
            new.parent.mkdir(parents=True, exist_ok=True)
            old.write_text("old-tag\n")
            new.write_text("current-workflow\n")
        pin = self.root / ".ci-sdk-copyout-tools/scripts/lib/sdk-secret-pin.sh"
        pin.write_text("current-pin\n")
        validator = self.root / ".ci-sdk-copyout-tools/scripts/validate-feed-keys.sh"
        validator.write_text("#!/bin/bash\nset -euo pipefail\ngrep -qx old-tag scripts/lib/sdk-matrix.sh\n"
                             "grep -qx current-workflow scripts/lib/feed-publish.sh\n"
                             "grep -qx current-workflow scripts/lib/feed-keys.sh\n"
                             "grep -qx current-pin scripts/lib/sdk-secret-pin.sh\n")
        result = self.run_guard("Validate signing keys", RUNNER_TEMP=str(self.root))
        self.assertEqual(result.returncode, 0, result.stderr)
        for name in names:
            self.assertEqual((self.root / name).read_text(), "old-tag\n")
        self.assertFalse((self.root / "scripts/lib/sdk-secret-pin.sh").exists())
        result = self.run_guard("Install current feed publish helper", RUNNER_TEMP=str(self.root))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "scripts/lib/sdk-matrix.sh").read_text(), "old-tag\n")
        self.assertEqual((self.root / "scripts/lib/feed-publish.sh").read_text(), "current-workflow\n")
        self.assertEqual((self.root / "scripts/lib/sdk-secret-pin.sh").read_text(), "current-pin\n")
        result = self.run_guard("Restore release-tag feed publish helper", RUNNER_TEMP=str(self.root))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "scripts/lib/sdk-matrix.sh").read_text(), "old-tag\n")
        self.assertEqual((self.root / "scripts/lib/feed-publish.sh").read_text(), "old-tag\n")
        self.assertFalse((self.root / "scripts/lib/sdk-secret-pin.sh").exists())

    def test_dispatch_and_push(self):
        for env in ({}, {"EVENT_NAME": "push", "GITHUB_REF": "refs/tags/v1.2.3", "TAG": "ignored"}):
            with self.subTest(env=env):
                self.envfile.write_text("")
                self.outputfile.write_text("")
                for job in ("build-publish", "smoke-from-feed"):
                    self.envfile.write_text("")
                    self.outputfile.write_text("")
                    result = self.run_guard("Resolve release tag", job=job, **env)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(self.envfile.read_text(), "FWLIVE_RELEASE_TAG=v1.2.3\n")
                    self.assertEqual(self.outputfile.read_text(), "tag=v1.2.3\n")

    def test_invalid_inputs_do_not_write_environment(self):
        for tag in ("", "master", "refs/tags/v1.2.3", "v1.2", "v1.2.3-rc1", "v1234567890.2.3",
                    "v1.2.3\nINJECT=yes", "v1.2.3\r", "v1.2.3\t", "$(touch sentinel)"):
            with self.subTest(tag=tag):
                for job in ("build-publish", "smoke-from-feed"):
                    self.envfile.write_text("")
                    self.outputfile.write_text("")
                    self.assertNotEqual(self.run_guard("Resolve release tag", job=job, TAG=tag).returncode, 0)
                    self.assertEqual(self.envfile.read_text(), "")
                    self.assertEqual(self.outputfile.read_text(), "")
        self.assertFalse((self.root / "sentinel").exists())
        for job in ("build-publish", "smoke-from-feed"):
            self.assertNotEqual(self.run_guard("Resolve release tag", job=job, EVENT_NAME="push").returncode, 0)
            self.assertNotEqual(self.run_guard("Resolve release tag", job=job, EVENT_NAME="schedule").returncode, 0)

    def test_lightweight_annotated_and_collision(self):
        first = self.init_repo()
        self.git("tag", "v1.2.3")
        for job in ("build-publish", "smoke-from-feed"):
            self.assertEqual(self.run_guard("Verify release tag commit", job=job).returncode, 0)
        self.git("tag", "-am", "annotated", "v1.2.4")
        for job in ("build-publish", "smoke-from-feed"):
            self.assertEqual(self.run_guard("Verify release tag commit", job=job, FWLIVE_RELEASE_TAG="v1.2.4").returncode, 0)
        self.git("commit", "--allow-empty", "-qm", "second")
        self.git("branch", "v1.2.3")
        for job in ("build-publish", "smoke-from-feed"):
            self.assertNotEqual(self.run_guard("Verify release tag commit", job=job).returncode, 0)
        # Model the explicit checkout ref, not actions/checkout internals.
        self.git("checkout", "--detach", "refs/tags/v1.2.3")
        self.assertEqual(self.git("rev-parse", "HEAD"), first)
        for job in ("build-publish", "smoke-from-feed"):
            self.assertEqual(self.run_guard("Verify release tag commit", job=job).returncode, 0)

    def test_push_requires_the_triggering_commit(self):
        expected = self.init_repo()
        self.git("tag", "v1.2.3")
        for job in ("build-publish", "smoke-from-feed"):
            self.assertEqual(self.run_guard("Verify release tag commit", job=job,
                                            EVENT_NAME="push", GITHUB_EVENT_NAME="push", GITHUB_SHA=expected).returncode, 0)
            self.assertNotEqual(self.run_guard("Verify release tag commit", job=job,
                                               EVENT_NAME="push", GITHUB_EVENT_NAME="push", GITHUB_SHA="0" * 40).returncode, 0)

    def test_missing_branch_only_and_noncommit_tags(self):
        self.init_repo()
        for job in ("build-publish", "smoke-from-feed"):
            self.assertNotEqual(self.run_guard("Verify release tag commit", job=job).returncode, 0)
        self.git("branch", "v1.2.3")
        for job in ("build-publish", "smoke-from-feed"):
            self.assertNotEqual(self.run_guard("Verify release tag commit", job=job).returncode, 0)
        tree = self.git("rev-parse", "HEAD^{tree}")
        self.git("tag", "v1.2.3", tree)
        for job in ("build-publish", "smoke-from-feed"):
            self.assertNotEqual(self.run_guard("Verify release tag commit", job=job).returncode, 0)


if __name__ == "__main__":
    unittest.main()
