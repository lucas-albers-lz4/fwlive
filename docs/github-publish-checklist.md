# Publish checklist (GitHub / GitLab)

Use this checklist before you make the repository public or publish a release.

## Pre-flight

- [x] Set `PKG_MAINTAINER` to `Lucas Albers <lucas.b.albers@gmail.com>` in the upstream `Name <email>` format.
- [ ] Review [LICENSE](../LICENSE) (Apache-2.0).
- [ ] Review [ATTRIBUTION.md](../ATTRIBUTION.md) (OPNsense BSD 2-Clause).
- [ ] Run `./scripts/fwlive-test.sh`.
- [ ] Run `./scripts/validate-baseline.sh`.
- [ ] Complete [formal sign-off before tagging](release.md#formal-sign-off-before-tagging) on the exact release commit (TLC, rollback replay, induction, and Quint).
- [ ] Record the verified SHA and results.
- [ ] For an optional QEMU test, run `./scripts/validate-openwrt.sh --version 24.10`. See the [validation matrix](validation-matrix.md).
- [ ] Check that new users need no files from `archive/`. Change #98 removed this directory.
- [ ] Run `rg -n 'archive/' docs scripts docker-compose.yml --glob '!CHANGELOG.md' --glob '!docs/github-publish-checklist.md'`.
- [ ] Check that no current instructions refer to the removed directory.
      Historical references in the changelog and this checklist are acceptable.

### Security (pre-release)

- [ ] Check the server limit of `POLL_LINES_MAX=2000` for `poll` in [`rpcd/fwlive`](../openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive).
- [ ] Make sure that rpcd escapes control characters in JSON responses (`json_escape` and `map_add`).
- [ ] Check that Git tracks `core/fwlive-log.js` as a regular file.
- [ ] Keep `node_modules/` out of Git.
- [ ] Declare development dependencies in the root `package.json`.
- [ ] Check the `luci-app-fwlive` ACL against the permissions below.
- [ ] Grant access only to trusted LuCI administrators.
- [ ] Check the latest release of `peaceiris/actions-gh-pages`.
- [ ] Verify that `.github/workflows/publish-packages.yml` specifies the exact commit SHA for that tag.
      This step uses `FEED_DEPLOY_KEY`. Dependabot version updates are off.

| Access | Methods |
|--------|---------|
| Read on `fwlive` | `rules`, `poll`, `resolve`, `logging_status` |
| Write on `fwlive` | `enable_wan_logging`, `disable_wan_logging` |

The ACL must never grant direct `ubus log.read` access.
The `poll` method reads logd as root inside rpcd.
Live polling requires a separate grant to read the system log in the same session.

## Distribution (canonical)

| Path | Audience | Instructions |
|------|----------|--------------|
| **GitHub Pages feed** with signed opkg and apk indexes | Router owners (`opkg install` or `apk add`) | [Binary feed](binary-feed.md) |
| **GitHub Releases** with `.ipk` and `.apk` files | Router owners who download files manually | [Release workflow](release.md), [installation](user/installation.md) |
| **`src-link`** to `openwrt-feed/` | Firmware and SDK builders | [`feeds.conf.example`](../feeds.conf.example) |

### External repo: `fwlive-packages`

For the initial setup, see the [binary feed instructions](binary-feed.md).

- [x] Create the public repository **`lucas-albers-lz4/fwlive-packages`**.
      CI updates the `gh-pages` branch for GitHub Pages.
- [x] Add the private deploy key to **`fwlive`** as the `FEED_DEPLOY_KEY` secret.
- [x] Generate the usign and RSA keys.
- [x] Add the keys to **`fwlive`** as `OPKG_FEED_*` and `APK_FEED_*` secrets.
- [x] Under **Settings → Actions → General → Workflow permissions**, select **Read and write permissions**.
      Alternatively, use `contents: write` in `publish-packages.yml`.
- [x] Add [`packages-repo/README.md`](../packages-repo/README.md).
      [`publish-packages.sh`](../scripts/publish-packages.sh) copies it to `gh-pages`.

The feed starts in `openwrt-feed/`.
A `src-git` entry for the main `fwlive` repository does not work because it uses the repository root.
A separate source mirror with the feed at its root can support `src-git`.
Version 1 does not require a mirror. See the [feed layout decision](developer/architecture.md#feed-layout-decision).

## Repo contents

Include these files and directories.

| Path | Purpose |
|------|---------|
| `openwrt-feed/` | Feed root for the app and optional runtime |
| `core/fwlive-log.js` | Parser source for the app and Node tests |
| `tests/`, `scripts/`, `docs/` | Tests, lab tools, and documentation |
| `formal/` and `scripts/formal-tlc.sh` | Versioned TLC models and a repeatable runner with fixed tool versions |
| `feeds.conf.example` | Template for `src-link` |
| `scripts/feeds.lock/` | Fixed OpenWrt feed commits for reproducible SDK builds |
| `README.md`, `docs/user/`, `docs/developer/`, `.gitignore`, `docker-compose.yml` | Entry points and configuration |
| `.github/workflows/fwlive-test.yml` | Parser tests on pushes and PRs |
| `.github/workflows/formal-tlc.yml` | Status on every push and PR. TLC runs for relevant or unclassified paths. |
| `.github/workflows/publish-packages.yml` | Release build, feed deployment, and QEMU smoke test |

The `formal TLC` workflow reports the `formal-tlc` check through GitHub Actions.
An owner must add this check to branch protection or a ruleset to make it mandatory.
If you introduce a merge queue, add the `merge_group` event.

Keep these items out of Git.

- `node_modules/` (development only). For screenshots, install the dependencies with `npm install`.
- `lab/images/*.img`, SDK archives, `out/`, and local `openwrt/` or `luci/` clones.
- The full OPNsense `core` submodule. The project includes only `core/fwlive-log.js` from that tree.

## OpenWrt feed integration

Use **`src-link`** with `openwrt-feed/` as shown in `feeds.conf.example`.
This is the standard layout for a third-party feed in a shared repository.

Two other layouts are possible.

- For a LuCI fork, copy `luci-app-fwlive/` to `luci/applications/`. See `openwrt-feed/README.md`.
- For **`src-git`**, use a separate mirror with the feed at its root.

### Upstream cut into `openwrt/luci`

Follow the [upstream procedure](developer/upstream-openwrt.md) for the target tree, cut script, FormalityCheck, Weblate, and PR description.
Before you open the PR, follow the [review order](developer/pr-cycle.md).

- [ ] Run `./scripts/upstream-cut.sh`.
- [ ] On a feature branch, copy `out/upstream/luci-app-fwlive/` into `luci/applications/luci-app-fwlive/`.
- [ ] From the LuCI checkout, run `./build/i18n-scan.pl applications/luci-app-fwlive > /tmp/luci-app-fwlive.pot`.
- [ ] Compare the output with `applications/luci-app-fwlive/po/templates/luci-app-fwlive.pot`.
- [ ] Run `msgmerge` on the feed `.po` files as specified in the [full procedure](developer/upstream-openwrt.md#luci-shaped-copy--pot).
- [ ] Prepare a FormalityCheck commit with `Signed-off-by` and an email address linked to GitHub.
- [ ] Limit each line in the commit body to 100 columns.
- [ ] Specify Apache-2.0 in the PR description.
- [ ] Keep CodeRabbit discussions in the fwlive repository.

## Package conventions (checked)

- `LUCI_PKGARCH:=all` keeps the app architecture-independent. The optional 25.12 runtime contains the executables for each target.
- The `htdocs/` and `root/` directories follow the LuCI.mk layout.
- The package includes `menu.d` JSON, the `rpcd` ACL, and `usr/libexec/rpcd/fwlive` (`list` and `call`).
- The app requires `luci-base`, `logd`, `jsonfilter`, `ucode`, `ucode-mod-fs`, `ucode-mod-ubus`, and `ucode-mod-uci`.
  The runtime also requires `ucode-mod-resolv`.
- The view marks translatable strings with `_()`. The translation template is `po/templates/luci-app-fwlive.pot`.

## macOS contributors

- On macOS, edit only JavaScript and documentation.
- Do not run `./scripts/fwlive-test.sh` on macOS.
- For host tests, SDK builds, and QEMU labs, use [Linux x86_64](developer/environment.md) in a VM, CI, or a remote host.

Change #98 removed the old macOS QEMU scripts in `archive/scripts/legacy/`.
Git history contains the previous versions.

## After publish

1. Push the `v*` tag as specified in the [release workflow](release.md).
   CI builds the feed, creates the GitHub Release with its assets, and deploys the feed to Pages.
2. Check that the [binary feed](binary-feed.md) URLs respond.
3. Check that the README installation section links to the feed, Releases, and `src-link`.
4. Optionally, submit the feed to a third-party OpenWrt feed index.

## CI

| Workflow | Trigger and checks |
|----------|--------------------|
| `fwlive-test.yml` | Each push or PR runs parser tests. |
| `publish-packages.yml` | A `v*` tag push or `workflow_dispatch` starts the SDK build, reproducibility checks, release upload, and Pages deployment. The QEMU test uses [one reference version](release.md#release-steps-automated-ci). |

The #1322 polling pilot proposes `formal-quint` as a required check.
GitHub Actions reports it through the `formal Quint` workflow.
See the [polling fidelity map](../formal/poll-coordinator/README.md).

Before you report a check as mandatory, verify the repository protection settings.
A successful workflow run shows only that the check ran.
