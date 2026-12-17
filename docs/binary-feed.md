# Binary package feed (GitHub Pages)

Signed **opkg** / **apk** feed for installing `luci-app-fwlive` with `opkg install` or `apk add` — hosted on GitHub Pages at:

**https://lucas-albers-lz4.github.io/fwlive-packages/**

Manual `.ipk` / `.apk` downloads remain on [GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases). See [Installation](user/installation.md).

---

## Feed layout

```text
fwlive-packages/          (gh-pages branch)
  README.md               repo landing page (from packages-repo/ in fwlive)
  public.key              opkg trust anchor
  fwlive-feed.rsa.pub     apk trust anchor
  manifest.json           release metadata + sha256
  23.05/
    luci-app-fwlive_*_all.ipk
    luci-i18n-fwlive-{de,ru,zh-cn}_*_all.ipk
    Packages  Packages.gz  Packages.sig
  24.10/
    … (same as 23.05)
  25.12/
    all/
      luci-app-fwlive-*-noarch.apk
      fwlive-poll-runtime-*-{x86_64,aarch64_generic}.apk
      luci-i18n-fwlive-{de,ru,zh-cn}-*.apk
      packages.adb
```

Each OpenWrt series has one feed URL. The app is architecture-independent, and the 25.12 index lists both compiled runtime builds.

## OpenWrt 25.12 runtime

The published `25.12/all/packages.adb` index includes one noarch app and the optional runtime for `x86_64` and `aarch64_generic`. The SDK index names archives using
`${name}-${version}-${arch}.apk`. This lets the x86/64 and ARM64
runtimes share a package name and version while retaining distinct
archives. The runtime is installed automatically when the exact app
version and `libc` are installed. The runtime pulls in `ucode-mod-resolv`
from the matching OpenWrt base feed for native PTR lookups. Other
architectures can install the noarch app from the same index without the
runtime. The matching runtime enables the ucode defaults for Poll, Rules, and PTR. The app supplies native Logging Status and supported WAN logging changes in either profile. [RPC routing and fallbacks](developer/ucode-rpc-validation.md#shipped-routes)

### Local staging

Use a separate build root containing the optional candidate artifacts
in `<arch>/25.12.5/fwlive/`. Place byte-identical copies of the noarch app
and translations in both architecture cells, with each runtime in its
matching cell. Use a new local output directory and a disposable
RSA key pair for staging.

```sh
./scripts/stage-optional-apk-feed.sh "$build_root" "$new_output" \
  "$test_private_key" "$test_public_key"
```

The stager verifies the signed index and requires one noarch app,
all three translations, and matching runtime revisions for
`x86_64` and `aarch64_generic`. It reads the app and runtime
`PKG_VERSION` and `PKG_RELEASE` from the checked-out recipes and
requires both full APK revisions in the index. It checks the exact conditional
dependency against the indexed app version, rejects a hard app dependency
on the companion, and verifies each archive's name, version, architecture,
and digest against its index entry. The standalone command writes a local signed stage for verification.

An isolated trial can set the two release numbers explicitly.

```sh
./scripts/stage-optional-apk-feed.sh --trial-revisions 1603 1 \
  "$trial_build_root" "$new_output" "$test_private_key" "$test_public_key"
```

The trial option still uses the checked-out base versions and checks
the exact runtime conditions against the trial app revision.

Run `bash tests/feed-apk-signed-matrix.test.sh` with the pinned SDK
image cached locally to replay upgrade and rollback with test-signed
synthetic payloads on `x86_64`, `aarch64_generic`, and `mips_24kc`.
Building the optional runtime metadata and verifying the real split
package payloads are separate release gates.

---

The local publish entry point selects the optional stager only when the
checked-out recipe has the optional profile marker. It uses the exact recipe
revisions and the SDK pin receipts for both targets. On earlier checkouts
without the marker, the workflow uses the stock signing path. Marked releases
build and check both x86/64 and ARM64 SDK outputs for 25.12. Reproducibility
checks reuse each build's pinned SDK digest and compare the app, runtime
and all three translations within each target. The signed staging step verifies that the noarch archives also
match between targets.

The default post-deploy smoke remains 24.10 for unmarked tags and is 25.12
for marked tags. On 25.12 the smoke installs only the app, then checks the
installed app and runtime revisions, the runtime architecture and the
packaged guard. A workflow dispatch can choose a legacy reference cell to
verify that legacy feed cell on its own.

## Release manifest

`manifest.json` records release metadata plus one entry per published cell
(**target × OpenWrt line**). The SDK images referenced by the build are
**mutable tags** (`ghcr.io/openwrt/sdk:x86-64-23.05.5`), so each cell also
records the **immutable digest** of the image it was actually built from —
making a release attributable to the exact image despite the moving tag.

```json
{
  "git_tag": "v0.1.16",
  "packages": [
    {
      "openwrt": "23.05",
      "file": "luci-app-fwlive_0.1.16_all.ipk",
      "sha256": "…",
      "sdk_image": "ghcr.io/openwrt/sdk:x86-64-23.05.5",
      "sdk_digest": "ghcr.io/openwrt/sdk@sha256:…",
      "feeds_lock_sha256": "…",
      "feeds": {
        "base": "…",
        "packages": "…",
        "luci": "…"
      }
    },
    …
  ]
}
```

The `file` and `sha256` fields name the primary `luci-app-fwlive` artifact.
Each cell also lists every published package in `artifacts` (app plus
`luci-i18n-fwlive-{de,ru,zh-cn}`). Feed basenames match gh-pages; GitHub
Release download names may add a line suffix such as `_23.05` to disambiguate
assets.

Releases with the runtime profile list both runtime APKs in the 25.12 entry. Each runtime artifact records its architecture and pinned SDK image
digest. The manifest hashes the exact signed-feed archives, whose names
include their architectures. GitHub assets retain the previous noarch
download names and include both architecture-qualified runtime names.
The optional asset step consumes the validated signed feed directory.

Each cell records the package hash, the SDK image and digest, the feeds lock
hash, and the `base` / `packages` / `luci` commits from that lock. Those SHAs
are the pins `feeds_lock_assert_heads` checks when the SDK volume is set up
or reused; manifest generation copies the lock pins rather than re-running
`rev-parse` at publish time. A host-signed opkg cell (`feeds_ready` exit 1)
therefore records **declared** pins, not HEADs observed in that job.
`feeds_lock_assert_heads` treats untracked files as a dirty tree — an extra
Makefile under a feed checkout is visible to `feeds install`.

### Digest source

After the SDK image is pulled, the digest is resolved per cell with:

```sh
docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' \
	ghcr.io/openwrt/sdk:x86-64-23.05.5 \
	| awk -v r='ghcr.io/openwrt/sdk' 'index($0, r "@sha256:") == 1 { print; exit }'
# → ghcr.io/openwrt/sdk@sha256:…
```

The selected entry is the `RepoDigest` whose repository prefix matches the image
that was actually pulled and built against; list position is not trusted. This
is implemented in `scripts/lib/sdk-matrix.sh` → `sdk_matrix_image_digest`.

### Fallback

If no matching `RepoDigest` is available (for example, a locally built or
registry-less image), the image ID is recorded as `@sha256:<image ID>` and a
**warning** is emitted to stderr — an empty digest is **never** recorded
silently. If neither the matching `RepoDigest` nor the image ID can be read,
manifest generation **fails** (no silent empty value).

### Out of scope

`ghcr.io/openwrt/rootfs:x86-64` is **not** recorded: it is
docker-compose-experimental only and is never pulled by the release workflow.

---

## User install

For install commands, see the [Installation guide](user/installation.md). This file is the feed and CI reference.

---

## Lab: install from feed URL

```sh
FWLIVE_FEED_BASE_URL=https://lucas-albers-lz4.github.io/fwlive-packages \
  ./scripts/validate-feed-smoke.sh --version 24.10
```

---

# Maintainer: one-time repo setup

## 1. Create `fwlive-packages`

1. Create empty GitHub repo **`lucas-albers-lz4/fwlive-packages`** (public).
2. **Settings → Pages → Build and deployment:** source = **`gh-pages`** branch (CI writes this branch; no manual Pages source needed after first deploy).

## 2. Deploy key

On **`fwlive-packages`**: Settings → Deploy keys → Add deploy key (read/write), note the private key.

On **`fwlive`**: Settings → Secrets → Actions:

| Secret | Value |
|--------|-------|
| `FEED_DEPLOY_KEY` | Private deploy key for `fwlive-packages` |
| `OPKG_FEED_SECRET_KEY` | Full contents of usign secret key file |
| `OPKG_FEED_PUBLIC_KEY` | Full contents of `public.key` |
| `APK_FEED_SECRET_KEY` | Full contents of RSA private key (`apk-secret.rsa`) |
| `APK_FEED_PUBLIC_KEY` | Full contents of `fwlive-feed.rsa.pub` |

## 3. Generate signing keys (once, offline)

```sh
# opkg (usign)
usign -G -s opkg-secret.key -p public.key -c "fwlive opkg feed"

# apk (RSA for apk mkndx --sign)
openssl genrsa -out apk-secret.rsa 4096
openssl rsa -in apk-secret.rsa -pubout -out fwlive-feed.rsa.pub
```

Store **private** keys only in GitHub Actions secrets. Never commit them to either repo.

### Common mistakes

- `OPKG_FEED_SECRET_KEY` must be the **usign** secret from `usign -G` (two lines: `untrusted comment:` + `RW…` base64). The **openssl RSA** key is only for `APK_FEED_SECRET_KEY`.
- Pasting the secret into GitHub as **one line** (no newline between comment and key) makes usign fail with **`Premature end of file`**. Either paste the file verbatim with its line break, or store **`base64 -w0 opkg-secret.key`** in the secret (CI auto-decodes).

Make sure that the signing keys work locally before you update the GitHub secrets:

```sh
OPKG_FEED_SECRET_KEY=./opkg-secret.key OPKG_FEED_PUBLIC_KEY=./public.key \
APK_FEED_SECRET_KEY=./apk-secret.rsa APK_FEED_PUBLIC_KEY=./fwlive-feed.rsa.pub \
  ./scripts/validate-feed-keys.sh
```

Expected usign secret shape:

```text
untrusted comment: fwlive opkg feed
RWRCSwAAAAD…base64…=
```

Expected apk secret shape: PEM `-----BEGIN PRIVATE KEY-----` (openssl genrsa output).

---

## Automated publish (CI)

On **tag push** (`v*`) or **workflow_dispatch**, [`.github/workflows/publish-packages.yml`](../.github/workflows/publish-packages.yml):

1. Checks the signing keys via [`validate-feed-keys.sh`](../scripts/validate-feed-keys.sh) (before build).
2. Builds `luci-app-fwlive` for **23.05**, **24.10**, **25.12** with pinned SDK feeds. Marked releases also build the ARM64 25.12 cell.
3. Runs [`verify-reproducible-build.sh`](../scripts/verify-reproducible-build.sh) to compare consecutive builds for the required cells.
4. Stages signed feed via [`publish-packages.sh`](../scripts/publish-packages.sh).
5. Guards against a live-feed downgrade ([`guard-feed-deploy.sh`](../scripts/guard-feed-deploy.sh); HTTP 404 still checks the staged `git_tag`).
6. Uploads and verifies the `.ipk` and `.apk` assets in the GitHub Release.
7. Deploys to **`fwlive-packages`** `gh-pages`.
8. Boots one QEMU x86 reference guest and installs from the **live Pages URL**. Marked releases default to **25.12** and older tags default to **24.10**. [Feed smoke script](../scripts/validate-feed-smoke.sh)

### Downgrade guard (#590)

Before Pages deploy, `build-publish` fetches the live `manifest.json`
(cache-bust `?cb=${GITHUB_RUN_ID}`, `Cache-Control: no-cache`) and runs
`guard-feed-deploy.sh`. A newer or equal `git_tag` proceeds; an older tag
is rejected unless workflow_dispatch `allow_rollback=true`.

HTTP 404 (no live `manifest.json` yet — first publish or wiped `gh-pages`)
prints a warning and **skips only the live-version comparison**. The
staged manifest is still parsed and its `git_tag` must match the release
tag. Any other non-200 or curl failure fails the job.

Guard, Deploy, and Upload GitHub Release assets are **sequential steps in
the same `build-publish` job** (not split jobs). A rejected or failed
downgrade guard aborts that job, so GitHub Release assets are **not**
uploaded for that run. Bootstrap 404 does not skip staged-manifest
validation or the rest of the job.

---

## Manual publish (fallback)

The current 25.12 feed stage needs SDK output for both runtime architectures.
Build both cells from the same checkout and source timestamp.

```sh
# Build
export SOURCE_DATE_EPOCH=$(git log -1 --format=%ct)
./scripts/docker-sdk.sh build --target x86-64 --version 23.05
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
./scripts/docker-sdk.sh build --target x86-64 --version 25.12
./scripts/docker-sdk.sh build --target armsr-armv8 --version 25.12
./scripts/verify-reproducible-build.sh
./scripts/verify-reproducible-build.sh --target armsr-armv8 --version 25.12

# Stage (signing keys via env)
OPKG_FEED_SECRET_KEY=./opkg-secret.key OPKG_FEED_PUBLIC_KEY=./public.key \
APK_FEED_SECRET_KEY=./apk-secret.rsa APK_FEED_PUBLIC_KEY=./fwlive-feed.rsa.pub \
  ./scripts/publish-packages.sh feed-staging

# Push feed-staging/ to fwlive-packages gh-pages (or open PR)
```

---

## Reproducible builds

Pinned inputs (regenerate when bumping OpenWrt point releases):

| Input | Location |
|-------|----------|
| Feed commits | [`scripts/feeds.lock/`](../scripts/feeds.lock/) per SDK version (GitHub mirrors of git.openwrt.org; every `src-git` line is a peeled `^<40-hex>` commit, including 23.05 `base`) |
| SDK image tag | [`scripts/lib/sdk-matrix.sh`](../scripts/lib/sdk-matrix.sh) |
| SDK image digest | Recorded per cell in `manifest.json` ([release manifest](#release-manifest)) |
| Feed revisions | Same manifest: lock pins for `feeds.base` / `feeds.packages` / `feeds.luci` plus `feeds_lock_sha256` |
| Package version | `PKG_VERSION` / `PKG_RELEASE` in package Makefile |
| Timestamps | `SOURCE_DATE_EPOCH` (git commit epoch; set in CI on release tag) |

`verify-reproducible-build.sh` is unchanged — it still proves input
determinism; the recorded `sdk_digest` makes each release attributable to the
exact SDK image it was built from.

Publish CI (`publish-packages`) retries `feeds update` (3× + wipe partial clones +
HTTP/1.1) and bind-mounts host `.ci-sdk-cache/{dl,feeds/<version>}` into `/builder`.
Actions caches those dirs with an exact `feeds.lock` hash key (no `restore-keys`) so
a lock change never restores a stale tree. Note: GHA caches are **ref-scoped** — tag
publishes do not warm-hit across tags; the bind mounts still speed local rebuilds and
same-ref re-runs. A lock stamp under feeds forces refresh when pins change.

Make sure that the build is reproducible:

```sh
./scripts/verify-reproducible-build.sh
```

### Refresh feed lock files

When OpenWrt bumps a point release (e.g. 24.10.8 → 24.10.9):

```sh
docker run --rm ghcr.io/openwrt/sdk:x86-64-24.10.9 cat feeds.conf.default
# Copy into scripts/feeds.lock/24.10.9/feeds.conf (add src-link fwlive line).
# Replace any `;branch` src-git ref with the peeled 40-hex commit
# (`git ls-remote … 'refs/tags/vX.Y.Z^{}'`). `tests/feeds-lock-pins.test.sh`
# rejects unpinned src-git lines.
# Update every pin site. The two tests below cover the matrix version-label
# mapping and the per-patch helper/fallback sites; verify the remaining entries
# in this checklist directly because neither test covers the whole list.
# Run tests/sdk-matrix-release-labels.test.sh and tests/pin-sites.test.sh:
#   scripts/lib/sdk-matrix.sh          sdk_matrix_version_patch
#   scripts/lib/feed-publish.sh        feed_publish_feed_dir (major.minor layout)
#                                      feed_publish_ipkg_index_script (commit + sha256 per patch)
#   scripts/download-openwrt-x86-64.sh RELEASE default + `== "24.10.x"` symlink
#   scripts/download-openwrt-armsr-armv8.sh  same
#   scripts/qemu-install-fwlive.sh     no-artifact artifact-search fallback labels
#   scripts/verify-reproducible-build.sh     (line keys stay 23.05/24.10/25.12)
#   scripts/validate-baseline.sh       feeds.lock/<patch>/feeds.conf list
#   .github/workflows/publish-packages.yml   cache-dir pre-create labels
#   docs/supported-releases.md / docs/sdk-build-matrix.md   pin tables
#   lab/README.md                            default image symlink notes
```

Feed staging directories stay on the major.minor line (`feed-staging/24.10/`) for any patch on that line. Do not add a `/24.10.9/` publish path.

---

## Related

- [Release workflow](release.md)
- [Publish checklist](github-publish-checklist.md)
- [SDK build matrix](sdk-build-matrix.md)
