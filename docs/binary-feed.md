# Binary package feed (GitHub Pages)

Use `opkg install` or `apk add` to install `luci-app-fwlive` from the signed feed.
GitHub Pages hosts the feed at **https://lucas-albers-lz4.github.io/fwlive-packages/**.

For manual installation, download the `.ipk` or `.apk` files from [GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases).
See the [installation instructions](user/installation.md).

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

Each OpenWrt series has one feed URL.
The app is architecture-independent.
The 25.12 index also lists both compiled runtime packages.

## OpenWrt 25.12 runtime

The `25.12/all/packages.adb` index lists one `noarch` app and the optional runtime for `x86_64` and `aarch64_generic`.
The SDK index uses the filename format `${name}-${version}-${arch}.apk`.
The two runtime packages have the same package name and version.
The architecture suffix identifies each archive.

On these two architectures, `apk` automatically installs the runtime when the exact app revision and `libc` are present.
The runtime requires `ucode-mod-resolv` from the applicable OpenWrt base feed for native PTR queries.
The app does not require the runtime.
Other architectures can install the `noarch` app from the same index.

With the matching runtime, Poll, Rules, and PTR use ucode by default.
With or without the runtime, the app uses ucode for Logging Status and supported changes to WAN logging.
See [RPC routing and fallbacks](developer/ucode-rpc-validation.md#shipped-routes).

### Local staging

1. In a separate build root, prepare `<arch>/25.12.5/fwlive/` for each architecture.
2. Put identical copies of the `noarch` app and all three translations in both directories.
3. Put each runtime in the directory for its architecture.
4. Select a new local output path.
5. Generate a temporary RSA key pair for this test.
6. Run the staging script.

```sh
./scripts/stage-optional-apk-feed.sh "$build_root" "$new_output" \
  "$test_private_key" "$test_public_key"
```

The script prepares a signed local feed and verifies the index.
It reads `PKG_VERSION` and `PKG_RELEASE` from the app and runtime recipes in the checkout.
It then checks these conditions.

- The index contains one `noarch` app, three translations, and matching runtime revisions for `x86_64` and `aarch64_generic`.
- The complete app and runtime revisions match the recipes.
- The runtime `install-if` condition specifies the exact app revision and `libc`.
- The app has no mandatory dependency on the runtime.
- Each archive matches its index entry for name, version, architecture, and digest.

For an isolated test, you can specify the two release numbers.

```sh
./scripts/stage-optional-apk-feed.sh --trial-revisions 1603 1 \
  "$trial_build_root" "$new_output" "$test_private_key" "$test_public_key"
```

This option keeps the base versions from the recipes.
The script checks the runtime conditions against the test revision of the app.

To repeat the upgrade and rollback tests, use the pinned SDK image in the local cache.
Run `bash tests/feed-apk-signed-matrix.test.sh`.
The tests use synthetic packages with test signatures on `x86_64`, `aarch64_generic`, and `mips_24kc`.
The release process also requires a build of the runtime metadata.
A separate check verifies the contents of the actual app and runtime packages.

---

The local publish script selects the optional staging procedure only if the recipe contains the optional profile marker.
It uses the exact recipe revisions and the SDK digest records for both targets.
For older checkouts without the marker, the workflow uses the original signing procedure.

For releases with the marker, CI builds and checks the 25.12 packages for x86/64 and ARM64.
The reproducibility tests use the same SDK digest for both builds of each target.
They compare the app, runtime, and three translations for that target.
The staging script also checks that the `noarch` archives are identical across targets.

After deployment, the smoke test uses 25.12 for tags with the marker and 24.10 for older tags by default.
On 25.12, the test requests only the app.
It checks the installed app and runtime revisions, the runtime architecture, and the guard executable.
For a manual workflow run, you can select an earlier OpenWrt series to test that feed separately.

## Release manifest

The `manifest.json` file contains release metadata and one entry per published OpenWrt series.
An SDK image tag such as `ghcr.io/openwrt/sdk:x86-64-23.05.5` can refer to different images over time.
The manifest also records the immutable digest that identifies the exact SDK image for the build.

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

The `file` and `sha256` fields identify the primary `luci-app-fwlive` package and its digest.
The `artifacts` list includes each published package, including the app and translations (`luci-i18n-fwlive-{de,ru,zh-cn}`).
The filenames match the feed on `gh-pages`.
GitHub Releases adds a suffix such as `_23.05` to distinguish IPKs for different series.

For releases with the optional runtime, the 25.12 entry includes both runtime APKs.
Each runtime record includes the architecture and SDK image digest.
The manifest gives the hashes of the exact archives in the signed feed.
The workflow takes the release APKs from the verified feed directory.
It removes `-noarch` from the GitHub download names and keeps the architecture suffixes for the runtime APKs.

Each entry also contains the lock file hash and the `base`, `packages`, and `luci` commit SHAs.
When the SDK prepares or reuses a volume, `feeds_lock_assert_heads` checks the feed commits against these SHAs.
The check treats untracked files as changes because `feeds install` can read an extra Makefile in the feed checkout.

The manifest script copies the commit SHAs from the lock file.
It does not run `rev-parse` again at publication.
If the host signs the opkg index (`feeds_ready` exit 1), the SHAs identify the declared commits.
The job does not observe the actual feed HEADs in that case.

### Digest source

After Docker downloads an SDK image, the script gets the digest for each target and version.
This example uses the x86-64 SDK for 23.05.5.

```sh
docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' \
	ghcr.io/openwrt/sdk:x86-64-23.05.5 \
	| awk -v r='ghcr.io/openwrt/sdk' 'index($0, r "@sha256:") == 1 { print; exit }'
# → ghcr.io/openwrt/sdk@sha256:…
```

The `sdk_matrix_image_digest` function in `scripts/lib/sdk-matrix.sh` selects the `RepoDigest` with the same repository prefix as the downloaded image.
The position in the list does not determine the selection.

### Fallback

If no `RepoDigest` matches, the script records the image ID as `@sha256:<image ID>`.
It writes a **warning** to stderr.
This can occur for a local build or an image without a registry.
If the script cannot read either value, manifest generation fails.

### Out of scope

Only the experimental Docker Compose setup uses `ghcr.io/openwrt/rootfs:x86-64`.
The release workflow does not download this image or record it in the manifest.

---

## User install

For the installation commands, see the [installation guide](user/installation.md).

---

## Lab: install from feed URL

```sh
FWLIVE_FEED_BASE_URL=https://lucas-albers-lz4.github.io/fwlive-packages \
  ./scripts/validate-feed-smoke.sh --version 24.10
```

---

# Maintainer: one-time repo setup

## 1. Create `fwlive-packages`

1. Create a public GitHub repository named **`lucas-albers-lz4/fwlive-packages`**.
2. Add an initial commit on the **`gh-pages`** branch.
3. In **Settings → Pages → Build and deployment**, select the **`gh-pages`** branch as the source.
   CI publishes the feed to this branch.

## 2. Deploy key

1. In **`fwlive-packages`**, open **Settings → Deploy keys → Add deploy key**.
2. Add a deploy key with read and write access.
3. In **`fwlive`**, open **Settings → Secrets → Actions**.
4. Save the private deploy key as `FEED_DEPLOY_KEY`.

After you generate and test the signing keys in section 3, add the other four secrets.

| Secret | Value |
|--------|-------|
| `FEED_DEPLOY_KEY` | Private deploy key for `fwlive-packages` |
| `OPKG_FEED_SECRET_KEY` | Full contents of the usign secret key file |
| `OPKG_FEED_PUBLIC_KEY` | Full contents of `public.key` |
| `APK_FEED_SECRET_KEY` | Full contents of the RSA private key (`apk-secret.rsa`) |
| `APK_FEED_PUBLIC_KEY` | Full contents of `fwlive-feed.rsa.pub` |

## 3. Generate signing keys (once, offline)

```sh
# opkg (usign)
usign -G -s opkg-secret.key -p public.key -c "fwlive opkg feed"

# apk (RSA for apk mkndx --sign)
openssl genrsa -out apk-secret.rsa 4096
openssl rsa -in apk-secret.rsa -pubout -out fwlive-feed.rsa.pub
```

**Caution** — Keep private keys only in GitHub Actions secrets.
Never commit them to either repository.
Anyone with a private signing key can sign a false index.

### Common mistakes

Use the **usign** secret from `usign -G` for `OPKG_FEED_SECRET_KEY`.
The first line starts with `untrusted comment:`.
The second line contains the base64 key (`RW…`).
Use the **OpenSSL RSA** private key only for `APK_FEED_SECRET_KEY`.

If you remove the line break between the comment and the key, usign reports **`Premature end of file`**.
Copy both lines exactly as they appear in the file.
Alternatively, store the output of `base64 -w0 opkg-secret.key` in the secret.
CI decodes it automatically.

Before you update the GitHub secrets, test the signing keys locally.

```sh
OPKG_FEED_SECRET_KEY=./opkg-secret.key OPKG_FEED_PUBLIC_KEY=./public.key \
APK_FEED_SECRET_KEY=./apk-secret.rsa APK_FEED_PUBLIC_KEY=./fwlive-feed.rsa.pub \
  ./scripts/validate-feed-keys.sh
```

A usign secret has this format.

```text
untrusted comment: fwlive opkg feed
RWRCSwAAAAD…base64…=
```

The apk secret uses PEM format.
The output of `openssl genrsa` starts with `-----BEGIN PRIVATE KEY-----`.

---

## Automated publish (CI)

A `v*` tag push or `workflow_dispatch` starts [`publish-packages.yml`](../.github/workflows/publish-packages.yml).
The workflow runs in this order.

1. CI checks the signing keys with [`validate-feed-keys.sh`](../scripts/validate-feed-keys.sh) before the build.
2. CI builds `luci-app-fwlive` for **23.05**, **24.10**, and **25.12** with fixed SDK feed revisions.
   For releases with the optional runtime, CI also builds the ARM64 packages for 25.12.
3. [`verify-reproducible-build.sh`](../scripts/verify-reproducible-build.sh) compares consecutive builds for each required target and version.
4. [`publish-packages.sh`](../scripts/publish-packages.sh) prepares the signed feed.
5. [`guard-feed-deploy.sh`](../scripts/guard-feed-deploy.sh) checks for a downgrade.
6. CI uploads the `.ipk` and `.apk` assets to GitHub Releases.
7. CI verifies the published assets against the staged packages.
8. CI deploys the feed to the `gh-pages` branch of **`fwlive-packages`**.
9. The [feed smoke test](../scripts/validate-feed-smoke.sh) starts one QEMU x86 guest and installs the app from the live Pages URL.
   The default version is **25.12** for releases with the optional runtime and **24.10** for older tags.

### Downgrade guard (#590)

Before deployment, `build-publish` requests the live `manifest.json` with `?cb=${GITHUB_RUN_ID}` and `Cache-Control: no-cache`.
It then runs `guard-feed-deploy.sh`.
The staged `git_tag` must match the release tag.

| Response | Result |
|----------|--------|
| HTTP 200 | The guard accepts an equal or newer tag. An older tag requires `allow_rollback=true` in `workflow_dispatch`. |
| HTTP 404 | The guard issues a warning and skips only the comparison with the live version. |
| Other HTTP status or curl failure | The job fails. |

HTTP 404 can occur on the first publication or after removal of the `gh-pages` contents.
The guard still checks the staged manifest.
The same `build-publish` job runs the guard, uploads release assets, and deploys the feed in sequence.
If the guard fails, the job stops before the upload.

---

## Manual publish (fallback)

The 25.12 feed requires SDK output for both runtime architectures.
Use the same checkout and source timestamp for both builds.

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

When the OpenWrt patch changes, update the applicable inputs.

| Input | Location |
|-------|----------|
| Feed commits | [`scripts/feeds.lock/`](../scripts/feeds.lock/) for each SDK version |
| SDK image tag | [`scripts/lib/sdk-matrix.sh`](../scripts/lib/sdk-matrix.sh) |
| SDK image digest | `manifest.json` for each series and runtime architecture (see the [release manifest](#release-manifest)) |
| Feed revisions | `feeds.base`, `feeds.packages`, `feeds.luci`, and `feeds_lock_sha256` in the manifest |
| Package version | `PKG_VERSION` and `PKG_RELEASE` in the package Makefile |
| Timestamps | `SOURCE_DATE_EPOCH` from the Git commit timestamp. CI uses the release tag. |

The feed lock files use GitHub mirrors of git.openwrt.org.
Each `src-git` line specifies the commit itself (`^<40-hex>`), including the 23.05 `base` feed.
The `verify-reproducible-build.sh` script compares builds from the same inputs.
The `sdk_digest` field identifies the exact SDK image for each build.

The `publish-packages` workflow makes up to three attempts to run `feeds update` with HTTP/1.1.
It removes incomplete clones after a failure.
It mounts `.ci-sdk-cache/{dl,feeds/<version>}` from the host under `/builder`.
GitHub Actions requires an exact match for the `feeds.lock` hash in the cache key.
The workflow uses no `restore-keys`. A lock stamp in the feeds directory forces an update when the commits change.

GitHub Actions limits caches to a Git ref.
A new release tag cannot reuse the cache from another tag.
The mounts still reduce build time for local builds and repeated runs on the same ref.

Check that the build is reproducible.

```sh
./scripts/verify-reproducible-build.sh
```

### Refresh feed lock files

For a new OpenWrt patch, follow this procedure.
The example changes 24.10.8 to 24.10.9.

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

For every patch in the series, keep the staging directory at the major.minor level (`feed-staging/24.10/`).
Do not add a `/24.10.9/` publication path.

---

## Related

- [Release workflow](release.md)
- [Publish checklist](github-publish-checklist.md)
- [SDK build matrix](sdk-build-matrix.md)
