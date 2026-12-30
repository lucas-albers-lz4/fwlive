# Release workflow

Maintainers publish packages on [GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases) and in the [signed binary feed](binary-feed.md) on GitHub Pages.
For installation on a router or a build with **`src-link`**, see [Installation](user/installation.md).

For backup coverage or a release in progress, see the [maintainer handoff](developer/maintenance-handoff.md).

## Distribution model

| Path | Audience |
|------|----------|
| **GitHub Releases** with `.ipk` and `.apk` attachments | Router owners who download files manually |
| **GitHub Pages feed** at [fwlive-packages](binary-feed.md) | Router owners who use `opkg install` or `apk add` |
| **`src-link`** to `openwrt-feed/` | Firmware and SDK builders |

## Pre-flight

Use a **Linux x86_64** host.
For upstream or release sign-off, configure the OpenWrt scanner before the tests.

1. Export `FWLIVE_I18N_REQUIRE_SCAN=1` to require a new scan of the source files.
2. If the scanner is absent from `PATH`, export `FWLIVE_I18N_SCAN=/path/to/luci/build/i18n-scan.pl`.
3. Run these commands from the repository root.

```sh
./scripts/fwlive-test.sh
./scripts/validate-baseline.sh
```

With the required scan, missing prerequisites cause the sign-off run to fail.
For an optional QEMU test, run `./scripts/validate-openwrt.sh --version 24.10`.
See the [validation matrix](validation-matrix.md).

Use the [publish checklist](github-publish-checklist.md) for the complete procedure.
Before you create a `v*` tag, check the `peaceiris/actions-gh-pages` SHA in `publish-packages.yml`.
It must match the upstream tag.

## Ucode sign-off before tagging

Run the [ucode release checks](../experiments/ucode-release-checks/README.md)
on the release commit with a 24.10-compatible host ucode. When a release
updates a supported ucode runtime, run the checks with that runtime too.
Record each interpreter revision, property seed and result before tagging.

## Formal sign-off before tagging

1. After you commit the version and changelog changes, use a clean checkout of that commit on Linux x86_64.
2. Make sure that the [formal tools](developer/build-and-test.md#formal-models-tlatlc) are available.
3. Get the commit SHA with `git rev-parse HEAD`.
4. Install the locked host dependencies with `npm ci --ignore-scripts`.
5. Run **all four checks** in the sequence below.

```sh
git rev-parse HEAD
npm ci --ignore-scripts
./scripts/formal-tlc.sh
./scripts/formal-rollback-trace-replay.sh
./scripts/formal-induction.sh
npm run test:formal-quint
```

Every command must succeed.
A CI run that skips a check does not qualify.
Results from an earlier commit do not qualify.

Record the commit SHA and the results in the release sign-off before you create or push the tag.
If the release commit changes, repeat the checks on the new commit.
Tag only the verified SHA.

Maintainers must do these checks before the tag push.
The publish workflow does not enforce or repeat them.
For a manual publication or a repeat run, use the same verified release tag.

## Release steps (automated CI)

The [optional runtime](../openwrt-feed/fwlive-poll-runtime/Makefile) has
its own package version and release number. A change to the compiled readers
can advance the runtime revision independently of the app. The app Makefile
and frontend must still agree on the app version.

**Prepare the release commit**

1. In the [app Makefile](../openwrt-feed/luci-app-fwlive/Makefile), set the third part of `PKG_VERSION` to the next unused number.
   The release number stays at `PKG_RELEASE:=1`. Examples include `0.1.33` → `0.1.34` and `0.1.19` → `0.1.21` after a skipped number.
2. In [`constants.js`](../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/constants.js), set `APP_VERSION` to the same value as `PKG_VERSION`.
   `AGENTS.md` requires this match.
3. Run `git log --oneline <previous-released-tag>..HEAD`.
4. Review the changes in each merged PR and direct commit since the previous release.
   GitHub can omit direct commits from its automatic release notes.
5. Check each notable user-visible change against the [changelog rule](developer/contributing.md#changelog-entries).
   Each such change needs an entry.
   You can omit tests, tools, and internal changes unless they affect a user or maintainer workflow.
6. Add a `## [v0.1.N] — YYYY-MM-DD` section below `## [Unreleased]` in [`CHANGELOG.md`](../CHANGELOG.md).
7. Move the release entries from `## [Unreleased]` into the new section.
8. Group related outcomes under `### Security`, `### Changed`, `### Added`, or `### Fixed`.
9. Add the issue and PR references.
10. At the end of the file, add the comparison link to the previous **released** tag.
    Use `[v0.1.N]: https://github.com/lucas-albers-lz4/fwlive/compare/<previous-released-tag>...v0.1.N`.
    For example, `v0.1.21` compares to `v0.1.19` because `v0.1.20` had no tag.
11. If the OpenWrt patch changed, update [`scripts/feeds.lock/`](../scripts/feeds.lock/) as specified in the [feed instructions](binary-feed.md).
12. Commit directly to `master` with the message `chore: release v0.1.N`.
    Do not open a PR for the release commit.
13. Push the commit.

**Create the release tag**

1. Check the [GitHub Actions secrets](binary-feed.md).
2. Complete [ucode sign-off](#ucode-sign-off-before-tagging) and [formal sign-off](#formal-sign-off-before-tagging) on the release commit.
3. Create an annotated tag on the verified commit.
4. Push the tag.

   ```sh
   git tag -a v0.1.N -m "fwlive v0.1.N"
   git push origin v0.1.N
   ```

Do not create or publish a GitHub Release before the workflow runs.
CI creates the release with the packages attached.

**Automatic publication**

The tag push starts [`publish-packages.yml`](../.github/workflows/publish-packages.yml).
The workflow builds packages for **23.05**, **24.10**, and **25.12**.
If the recipe selects the optional runtime, CI builds it for x86-64 and ARM64 on 25.12.

CI checks reproducibility with [`verify-reproducible-build.sh`](../scripts/verify-reproducible-build.sh) and prepares the signed feed.
It uploads the release assets, including an app IPK for each opkg series and APKs for 25.12.
The IPK filenames identify the OpenWrt series (for example, `luci-app-fwlive_0.1.34_23.05_all.ipk`).

CI compares the published filenames and SHA-256 digests with the staged packages.
If the packages match, CI deploys the feed to **`lucas-albers-lz4/fwlive-packages`** on GitHub Pages.

The `smoke-from-feed` job tests installation from the live feed in QEMU.
The default is **25.12** for releases with the optional runtime and **24.10** for older tags.
For a manual run, you can select a different version with `smoke_version`.

**Recovery**

If deployment fails after publication, GitHub Releases can show the new packages while Pages still serves the previous version.
Run the workflow again with the same tag.
The published packages must match the staged packages exactly before CI can deploy the feed.

GitHub does not accept new assets for a published immutable release.
If you published an empty release, keep the tag.

1. Delete only the empty release on GitHub.
2. In **Actions → Run workflow**, enter the same tag name.
3. Start the workflow.

## Manual build (local / fallback)

The app is architecture-independent.
To reproduce the full feed, build both 25.12 targets.
Each target supplies a separate runtime APK.

```sh
export SOURCE_DATE_EPOCH=$(git log -1 --format=%ct)
./scripts/docker-sdk.sh build --target x86-64 --version 23.05
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
./scripts/docker-sdk.sh build --target x86-64 --version 25.12
./scripts/docker-sdk.sh build --target armsr-armv8 --version 25.12
./scripts/verify-reproducible-build.sh
./scripts/verify-reproducible-build.sh --target armsr-armv8 --version 25.12
```

The build produces these files.

```text
out/x86_64/23.05.5/fwlive/luci-app-fwlive_*_all.ipk
out/x86_64/24.10.8/fwlive/luci-app-fwlive_*_all.ipk
out/x86_64/25.12.5/fwlive/luci-app-fwlive-*.apk
out/x86_64/25.12.5/fwlive/fwlive-poll-runtime-*.apk
out/aarch64_generic/25.12.5/fwlive/fwlive-poll-runtime-*.apk
```

The workflow adds the OpenWrt series to the filenames of GitHub Release attachments (for example, `_23.05_all.ipk`).
This gives each `_all.ipk` a different name.

Check each filename against `PKG_VERSION` in the applicable Makefile.

## Release notes template

The workflow uses `feed_publish_release_notes_file` to copy the matching `## [vX.Y.Z]` section of `CHANGELOG.md` into the GitHub Release.
It adds the feed installation instructions and the comparison link to the previous tag.

If the section is absent, the workflow issues a warning and uses GitHub’s `--generate-notes` option.
This option lists only merged PRs in the tag range.
For a release with only direct commits, the notes can contain only the comparison link, as in v0.1.40.

Complete the changelog section before you create the tag.
Write the section so that readers can understand it on the release page.
Describe the behavior at that release.
Record later changes in the release that introduced them.
For example, v0.1.47 required the GNU timeout helper.
Version v0.1.48 removed the dependency and wrapper (#1053 / PR #1054).

Include these details in each release section.

- Supported OpenWrt versions (**23.05** and **24.10** for opkg, **25.12** for apk)
- [Installation from the feed](binary-feed.md)
- Menu location (**Status → Firewall Live View**)
- [Firewall rules with **`log`**](user/enabling-firewall-logs.md)
- [Manual installation](user/installation.md)

## After publish

- Check the [Install links in the README](../README.md#install).
- CI runs `./scripts/wait-feed-pages.sh` in `smoke-from-feed` to check the feed URL.
  Run it locally only for a `workflow_dispatch` with `feed_smoke=false` or to investigate Pages outside CI.
- Optionally, announce the release on OpenWrt forums or third-party feed indexes.
