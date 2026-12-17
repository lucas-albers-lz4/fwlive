# Publish checklist (GitHub / GitLab)

Use before making this repo public upstream.

## Pre-flight

- [x] `PKG_MAINTAINER` set to `Lucas Albers <lucas.b.albers@gmail.com>` (Name \<email\> format for upstream)
- [ ] Review [LICENSE](../LICENSE) (Apache-2.0) and [ATTRIBUTION.md](../ATTRIBUTION.md) (OPNsense BSD 2-Clause)
- [ ] Run `./scripts/fwlive-test.sh`
- [ ] `./scripts/validate-baseline.sh`
- [ ] Complete [formal sign-off before tagging](release.md#formal-sign-off-before-tagging) on the exact release commit (TLC, rollback replay, induction and Quint); record the verified SHA and outcomes.
- [ ] Optional QEMU: `./scripts/validate-openwrt.sh --version 24.10` — see [`validation-matrix.md`](validation-matrix.md)
- [ ] Make sure that nothing in the removed `archive/` tree (deleted in #98) is required for new users
- [ ] `rg -n 'archive/' docs scripts docker-compose.yml --glob '!CHANGELOG.md' --glob '!docs/github-publish-checklist.md'` must return no live path hints (historical `archive/` mentions in CHANGELOG and this checklist are expected)

### Security (pre-release)

- [ ] rpcd `poll` line count capped server-side (`POLL_LINES_MAX=2000`) — [`rpcd/fwlive`](../openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive)
- [ ] rpcd JSON responses escape control characters (`json_escape` / `map_add`)
- [ ] `core/fwlive-log.js` tracked as a normal file (not a stale submodule gitlink)
- [ ] `node_modules/` not committed; dev deps declared in root `package.json`
- [ ] ACL scope understood: `luci-app-fwlive` grants read (`fwlive.rules|poll|resolve|logging_status`) and write (`enable_wan_logging`, `disable_wan_logging`) — **not** direct `ubus log.read` (poll reads logd as root inside rpcd). Grant only to trusted admin LuCI users
- [ ] Re-check `peaceiris/actions-gh-pages` latest release and that
      `.github/workflows/publish-packages.yml` still SHA-pins that tag
      (the step holds `FEED_DEPLOY_KEY`; Dependabot version updates are off)

## Distribution (canonical)

| Path | Audience | Doc |
|------|----------|-----|
| **GitHub Pages feed** — signed opkg/apk | Router owners (`opkg install` / `apk add`) | [binary-feed.md](binary-feed.md) |
| **GitHub Releases** — prebuilt `.ipk` / `.apk` | Router owners (manual download) | [release.md](release.md), [user/installation.md](user/installation.md) |
| **`src-link`** to `openwrt-feed/` | Firmware / SDK builders | [feeds.conf.example](../feeds.conf.example) |

### External repo: `fwlive-packages`

- [x] Create public repo **`lucas-albers-lz4/fwlive-packages`** (GitHub Pages via `gh-pages`, written by CI)
- [x] Add deploy key → secret `FEED_DEPLOY_KEY` on **`fwlive`**
- [x] Generate usign + RSA keys → secrets `OPKG_FEED_*`, `APK_FEED_*` on **`fwlive`**
- [x] **Settings → Actions → General → Workflow permissions:** “Read and write permissions” (or rely on `contents: write` in `publish-packages.yml`)
- [x] See [binary-feed.md](binary-feed.md) for one-time setup
- [x] Add repo README — [`packages-repo/README.md`](../packages-repo/README.md) (copied to `gh-pages` by [`publish-packages.sh`](../scripts/publish-packages.sh))

`src-git` to the main `fwlive` repo is **not supported** (feed root is `openwrt-feed/`, not repo root). A separate feed-only **source** mirror would be needed for `src-git`; not required for v1 — see [Feed layout decision](developer/architecture.md#feed-layout-decision).

## Repo contents

**Include:**

| Path | Purpose |
|------|---------|
| `openwrt-feed/` | Feed root (`luci-app-fwlive`) |
| `core/fwlive-log.js` | Parser source of truth + Node tests |
| `tests/`, `scripts/`, `docs/` | Tests, lab tooling, documentation |
| `formal/` + `scripts/formal-tlc.sh` | Versioned TLC models and pinned repeatable runner |
| `feeds.conf.example` | Feed wiring template (`src-link`) |
| `scripts/feeds.lock/` | Pinned OpenWrt feed commits (reproducible SDK builds) |
| `README.md`, `docs/user/`, `docs/developer/`, `.gitignore`, `docker-compose.yml` | Entry points |
| `.github/workflows/fwlive-test.yml` | Parser CI on push/PR |
| `.github/workflows/formal-tlc.yml` | Always-reporting formal check on pushes/PRs; TLC runs for relevant or unclassified paths |
| `.github/workflows/publish-packages.yml` | Release → build, feed deploy, QEMU smoke |

The formal workflow's required check context is `formal-tlc` (workflow: `formal TLC`, GitHub Actions app).
GitHub branch protection currently has no required status checks and the
repository has no rulesets, so an owner must add that context to branch
protection or a ruleset. No merge queue is configured; add the `merge_group`
event if a merge queue is introduced.

**Exclude** (already in `.gitignore` or should stay untracked):

- `node_modules/` (dev-only; install via `npm install` for screenshot capture)
- `lab/images/*.img`, SDK tarballs, `out/`, local `openwrt/` / `luci/` clones
- Full OPNsense `core` submodule (removed — we ship only `core/fwlive-log.js`)

## OpenWrt feed integration

This repo uses **`src-link`** to `openwrt-feed/` (see `feeds.conf.example`). That is the standard third-party feed pattern for a monorepo.

Alternatives (not primary):

- **LuCI tree fork** — copy `luci-app-fwlive/` into `luci/applications/` (see `openwrt-feed/README.md`).
- **`src-git` feed-only repo** — only if you later publish a mirror whose root *is* the feed.

### Upstream cut into `openwrt/luci`

**Owner:** [developer/upstream-openwrt.md](developer/upstream-openwrt.md)
(target tree, cut script, FormalityCheck, Weblate, PR-body answers).
Review order before filing: [developer/pr-cycle.md](developer/pr-cycle.md).

Checklist:

- [ ] `./scripts/upstream-cut.sh` → `out/upstream/luci-app-fwlive/`
- [ ] Copy into `luci/applications/luci-app-fwlive/` on a feature branch
- [ ] From the LuCI checkout, run
  `./build/i18n-scan.pl applications/luci-app-fwlive > /tmp/luci-app-fwlive.pot`
  and compare it with
  `applications/luci-app-fwlive/po/templates/luci-app-fwlive.pot`; then
  `msgmerge` the feed `.po` files. See the
  [full scan-and-diff procedure](developer/upstream-openwrt.md#luci-shaped-copy--pot).
- [ ] FormalityCheck commit (Signed-off-by, body ≤100 cols, linked GitHub email)
- [ ] State Apache-2.0 in the PR body; do not paste CodeRabbit threads upstream

## Package conventions (checked)

- `LUCI_PKGARCH:=all` keeps the app architecture-independent. The optional 25.12 runtime carries the target executables.
- `htdocs/` + `root/` layout per LuCI.mk
- `menu.d` JSON + `rpcd` ACL + `usr/libexec/rpcd/fwlive` (`list` / `call`)
- The app depends on `luci-base`, `logd`, `jsonfilter`, `ucode`, `ucode-mod-fs`,
  `ucode-mod-ubus`, and `ucode-mod-uci`. The runtime also pulls in
  `ucode-mod-resolv`.
- `po/templates/luci-app-fwlive.pot` — i18n scaffolding (strings marked with `_()` in the view)

## macOS contributors

- Edit JS/docs only — **do not** run `./scripts/fwlive-test.sh` on macOS (unsupported host)
- **Host tests, SDK builds, and QEMU labs:** Linux x86_64 only (VM, CI, or remote host) — [Environment](developer/environment.md)
- Unmaintained macOS QEMU: `archive/scripts/legacy/` *(removed in #98 — see git history)*

## After publish

1. Follow [release.md](release.md): push the `v*` tag → CI builds the feed, deploys to Pages, and creates the GitHub Release with assets attached
2. Make sure that the [binary feed](binary-feed.md) URLs respond
3. Make sure that the README install section points at feed + Releases + `src-link`
4. Optional: submit to third-party OpenWrt feed index (outside this checklist)

## CI

| Workflow | When |
|----------|------|
| `fwlive-test.yml` | Every push/PR — parser tests |
| `publish-packages.yml` | Tag push `v*` or `workflow_dispatch` — SDK build, reproducibility, Pages deploy, release assets, single-cell QEMU feed smoke ([reference selection](release.md#release-steps-automated-ci)) |

For the #1322 polling pilot, the required-check candidate is
`formal-quint` (workflow: `formal Quint`, GitHub Actions app); see the [polling fidelity map](../formal/poll-coordinator/README.md).
Confirm repository protection actually requires the current check before
reporting it as enforced. A recorded workflow pass alone is execution evidence.
