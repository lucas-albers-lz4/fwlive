# SDK build matrix (OpenWrt versions × targets)

Use the official **[`ghcr.io/openwrt/sdk`](https://github.com/openwrt/docker)** images on a **Linux x86_64** host.
The images let you cross-compile **`luci-app-fwlive`** for multiple OpenWrt releases and CPU targets.

## Matrix

| OpenWrt version | Image tag suffix | Artifact | Use |
|-----------------|------------------|----------|-----|
| **snapshot** (latest) | *(none)* | `luci-app-fwlive-*.apk` | Internal SDK builds only |
| **25.12** | `-25.12.5` | App and matching runtime APKs | Signed feed |
| **24.10** | `-24.10.8` | `luci-app-fwlive_*_all.ipk` | Signed feed |
| **23.05** | `-23.05.5` | `luci-app-fwlive_*_all.ipk` | Signed feed |

| Target | SDK image prefix | Package architecture directory |
|--------|------------------|--------------------------------|
| **armsr-armv8** | `ghcr.io/openwrt/sdk:armsr-armv8` | `aarch64_generic` |
| **x86-64** | `ghcr.io/openwrt/sdk:x86-64` | `x86_64` |

The matrix has **eight cells**, one for each combination of four versions and two targets.
The project publishes feeds for **23.05**, **24.10**, and **25.12**.
It no longer builds or publishes packages for **21.02** or **22.03**.
For historical information, see [supported releases](supported-releases.md).

Each cell has a separate Docker volume with its own SDK tree and `.config`.
On first use, the container runs `./setup.sh` to download the applicable SDK archive.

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

The build script copies packages to `out/<package-arch>/<version>/fwlive/`.
OpenWrt **23.05** and **24.10** use `*_all.ipk` files.
OpenWrt **25.12** and **snapshot** use `.apk` files.

```text
out/aarch64_generic/snapshot/fwlive/luci-app-fwlive-*.apk
out/aarch64_generic/25.12.5/fwlive/luci-app-fwlive-*.apk
out/aarch64_generic/25.12.5/fwlive/fwlive-poll-runtime-*.apk
out/aarch64_generic/24.10.8/fwlive/luci-app-fwlive_*_all.ipk
out/x86_64/23.05.5/fwlive/luci-app-fwlive_*_all.ipk
```

For local SDK builds, use the version directories above.
The parent directory identifies the package architecture.
The feed script adds the architecture to each runtime APK filename.
This lets both runtime APKs use one index.

## Build everything

```sh
# All active cells (feeds setup runs once per volume)
./scripts/docker-sdk.sh build-all

# Subset
./scripts/docker-sdk.sh build-all --target x86-64
./scripts/docker-sdk.sh build-all --version 23.05
```

The first `build-all` takes longer because it downloads the SDK and prepares the feeds for each cell.
The first `make` for **x86-64** can compile much of the **`base`** feed, especially for **snapshot**.
This includes kernel modules and the nftables stack. Later builds are incremental.

The driver uses the patch versions in the matrix.
For example, `--version 24.10` selects **24.10.8**.
The driver rejects other patch versions in that series.

For QEMU tests by version, see the [validation matrix](validation-matrix.md).

## Legacy wrappers

These scripts use **armsr-armv8** and **snapshot** by default.

```sh
./scripts/docker-sdk-official-setup-feeds.sh
./scripts/docker-sdk-official-make.sh
./scripts/docker-sdk-official-copy-out.sh
```

To change the target or version, specify the matrix options.

```sh
./scripts/docker-sdk-official-make.sh --target x86-64 --version 24.10
```

## Deploy hints

For **23.05** or **24.10** IPKs (`opkg`), use `scripts/agent-build-and-deploy.sh`.
This script accepts IPKs only.
For **25.12** or **snapshot** APKs, use `qemu-install-fwlive.sh` or `docker-rootfs-x86-install-fwlive.sh`.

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
| `FWLIVE_MOUNT` | `.` | Repository mount in the SDK container |

The `scripts/lib/sdk-matrix.sh` script sets `OWRT_SDK_IMAGE` and `OWRT_SDK_VOLUME` for the **`sdk`** service in Docker Compose.
The **`sdk-official`** service always uses the original default volume.

## Feeds note

The setup script enables the **`base`** feed.
It installs **`liblua`**, **`libucode`**, and related packages before **`luci-base`**.
Without these packages, the build for **`lucihttp`** fails because the official SDK image lacks `lua.h` and `ucode/module.h`.
See the [SDK instructions](minimal-build-sdk.md).

## Related docs

- [Development environment](developer/environment.md) for host setup, Docker SDK, and QEMU
- [Minimal build](minimal-build-sdk.md) for the native SDK and alternative image
- [OpenWrt in Docker](openwrt-rootfs-x86-docker.md) for the x86 LuCI smoke test
