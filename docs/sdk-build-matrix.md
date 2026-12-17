# SDK build matrix (OpenWrt versions × targets)

Cross-build **`luci-app-fwlive`** for multiple OpenWrt releases and CPU targets from a **Linux x86_64** host using official **[`ghcr.io/openwrt/sdk`](https://github.com/openwrt/docker)** images.

## Matrix

| OpenWrt version | Image tag suffix | Artifact | Notes |
|-----------------|------------------|----------|--------|
| **snapshot** (latest) | *(none)* | `luci-app-fwlive-*.apk` | Internal SDK/matrix option only — not published to the feed |
| **25.12** | `-25.12.5` | App and matching runtime APKs | Signed feed SDK pin |
| **24.10** | `-24.10.8` | `luci-app-fwlive_*_all.ipk` | Pinned to current 24.10 point release |
| **23.05** | `-23.05.5` | `luci-app-fwlive_*_all.ipk` | Pinned to current 23.05 point release |

| Target | SDK image prefix | Package arch dir |
|--------|------------------|------------------|
| **armsr-armv8** | `ghcr.io/openwrt/sdk:armsr-armv8` | `aarch64_generic` |
| **x86-64** | `ghcr.io/openwrt/sdk:x86-64` | `x86_64` |

**Eight listed cells** (4 versions × 2 targets). Three published lines are **23.05** / **24.10** / **25.12**; **snapshot** is an internal SDK option only. Legacy **21.02** / **22.03** lines are no longer in the active build/publish matrix; see [supported releases](supported-releases.md) for historical notes.

Each cell uses its **own Docker volume** (separate SDK tree + `.config`). First use runs `./setup.sh` inside the container to download the matching SDK archive.

## Quick start

```sh
./scripts/docker-sdk.sh list

# One cell (defaults: armsr-armv8 + snapshot — same as legacy sdk-official)
./scripts/docker-sdk.sh setup
./scripts/docker-sdk.sh make
./scripts/docker-sdk.sh copy-out

# Or setup + make + copy-out in one step
./scripts/docker-sdk.sh build --target x86-64 --version 24.10

# Parallel compile (default -j8 on 8+ cores; this host has 16 — use more if you like)
OWRT_MAKE_JOBS=16 ./scripts/docker-sdk.sh make --target x86-64
./scripts/docker-sdk.sh make -j 4
```

Artifacts land under `out/<package-arch>/<version>/fwlive/`. **23.05** / **24.10** emit `*_all.ipk`; **25.12** / **snapshot** emit `.apk`:

```text
out/aarch64_generic/snapshot/fwlive/luci-app-fwlive-*.apk
out/aarch64_generic/25.12.5/fwlive/luci-app-fwlive-*.apk
out/aarch64_generic/25.12.5/fwlive/fwlive-poll-runtime-*.apk
out/aarch64_generic/24.10.8/fwlive/luci-app-fwlive_*_all.ipk
out/x86_64/23.05.5/fwlive/luci-app-fwlive_*_all.ipk
```

Local SDK output gets its architecture from the parent directory. Feed staging adds the architecture suffix to each runtime APK so both can share one index. Use the versioned directories shown above.

## Build everything

```sh
# All active cells (feeds setup runs once per volume)
./scripts/docker-sdk.sh build-all

# Subset
./scripts/docker-sdk.sh build-all --target x86-64
./scripts/docker-sdk.sh build-all --version 23.05
```

Expect **long runtime** on first `build-all` (SDK downloads + feed setups per cell). The **x86-64** cells (especially **snapshot**) may compile a large slice of the **`base`** feed on first `make` (kernel modules, nftables stack); subsequent builds are incremental.

Pinned point releases: **25.12 → 25.12.5**, **24.10 → 24.10.8**, **23.05 → 23.05.5**. Line aliases (`--version 24.10`) resolve to the pin; an explicit off-pin patch is rejected.

QEMU smoke per version: [`validation-matrix.md`](validation-matrix.md).

## Legacy wrappers

These still work and default to **armsr-armv8 + snapshot**:

```sh
./scripts/docker-sdk-official-setup-feeds.sh
./scripts/docker-sdk-official-make.sh
./scripts/docker-sdk-official-copy-out.sh
```

Pass matrix options through them:

```sh
./scripts/docker-sdk-official-make.sh --target x86-64 --version 24.10
```

## Deploy hints

`scripts/agent-build-and-deploy.sh` is **ipk-only** (`opkg`, OpenWrt **23.05** / **24.10**). For **25.12** / **snapshot** `.apk`, use `qemu-install-fwlive.sh` or `docker-rootfs-x86-install-fwlive.sh`.

| Runtime | Package path |
|---------|----------------|
| QEMU **armsr** guest (**23.05** / **24.10**) | `out/aarch64_generic/<version>/fwlive/luci-app-fwlive_*_all.ipk` |
| QEMU **armsr** guest (**25.12** / **snapshot**) | `out/aarch64_generic/<version>/fwlive/luci-app-fwlive-*.apk` |
| **x86** Docker experiment (**25.12** / **snapshot**) | `out/x86_64/<version>/fwlive/luci-app-fwlive-*.apk` |

```sh
./scripts/agent-build-and-deploy.sh --legacy-hostfwd \
  --ipk out/aarch64_generic/24.10.8/fwlive/luci-app-fwlive_*_all.ipk

./scripts/docker-rootfs-x86-install-fwlive.sh \
  out/x86_64/snapshot/fwlive/luci-app-fwlive-*.apk
```

## Environment overrides

| Variable | Default | Purpose |
|----------|---------|---------|
| `OWRT_SDK_TARGET` | `armsr-armv8` | Default target for `docker-sdk.sh` |
| `OWRT_SDK_VERSION` | `snapshot` | Default version |
| `FWLIVE_MOUNT` | `.` | Repo mount inside SDK container |

Docker Compose service **`sdk`** reads `OWRT_SDK_IMAGE` and `OWRT_SDK_VOLUME` (set automatically by `scripts/lib/sdk-matrix.sh`). Service **`sdk-official`** remains a fixed alias for the original default volume.

## Feeds note

Setup enables the **`base`** feed and installs **`liblua`**, **`libucode`**, and related packages before **`luci-base`**. The official SDK image is minimal; without this step **`lucihttp`** fails with missing `lua.h` / `ucode/module.h`. See [`minimal-build-sdk.md`](minimal-build-sdk.md).

## Related docs

- [Development environment](developer/environment.md) — host setup, Docker SDK, QEMU
- [`minimal-build-sdk.md`](minimal-build-sdk.md) — native SDK / fallback image
- [`openwrt-rootfs-x86-docker.md`](openwrt-rootfs-x86-docker.md) — x86 LuCI smoke test
