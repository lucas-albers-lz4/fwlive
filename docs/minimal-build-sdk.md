# Minimal build: SDK only (no full image)

Use the **OpenWrt SDK** for the release and target of your router or VM.
You can build the package without a firmware build.

The deployment examples use `.ipk` files.
For the native 25.12 APK pair, see the [SDK matrix](sdk-build-matrix.md) and [APK installation instructions](user/installation.md#2-github-release-manual-download).

The [development environment guide](developer/environment.md) gives the standard procedure.
A [full source build](openwrt-full-source-build.md) is optional and takes longer.

---

## Build host: Linux x86_64 only

| Item | Requirements |
|------|--------------|
| Compile host | **Linux x86_64** (Intel/AMD). SDK archives have the suffix **`…Linux-x86_64.tar.zst`**. |
| Unsupported compile hosts | Linux **aarch64**, **macOS**, Windows |
| Targets | **`armsr` / `armv8`** (`aarch64_generic`) and **`x86/64`** (`x86_64`). QEMU emulates the ARM guest on x86_64. |
| [Versions](sdk-build-matrix.md) | **23.05**, **24.10**, **25.12**, **snapshot** (internal SDK option) |

Install the host packages with `sudo apt install build-essential libncurses-dev gawk`.
The `jsmin` and `csstidy` packages are optional.

---

## Recommended: official OpenWrt SDK Docker image

On **Linux x86_64**, use **[`ghcr.io/openwrt/sdk`](https://github.com/openwrt/docker)** with the [build matrix](sdk-build-matrix.md).

```sh
./scripts/docker-sdk.sh list
./scripts/docker-sdk.sh build                                    # armsr-armv8 + snapshot
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
./scripts/docker-sdk.sh build-all                                # 23.05–snapshot × both targets
```

The legacy scripts use the same default target and version.

```sh
./scripts/docker-sdk-official-setup-feeds.sh
./scripts/docker-sdk-official-make.sh
./scripts/docker-sdk-official-copy-out.sh
```

On first use, the container runs **`./setup.sh`** to download the applicable SDK.
You do not need to import a `.tar.zst` archive manually.

The `docker-sdk-official-setup-feeds.sh` script enables the **`base`** feed.
It installs **`liblua`**, **`libucode`**, and related packages.
LuCI requires **`lucihttp`**, which needs the Lua 5.1 and ucode headers from **`feeds/base`**.
The **`luci`** and **`packages`** feeds alone do not supply these headers.

If the build reports a missing `lua.h` or `ucode/module.h` file, run the setup script again.

---

## Fallback: manual SDK tarball

### 1. Get the SDK

1. For QEMU ARM64 tests, open **24.10.x → targets → armsr → armv8** in [OpenWrt downloads](https://downloads.openwrt.org/releases/).
2. Download the **OpenWrt SDK** `.tar.zst` archive for the release of your VM image.
3. Extract the archive to a directory with a short path.

```sh
mkdir -p .sdk && tar -C .sdk -xf ~/Downloads/openwrt-sdk-24.10.*-armsr-armv8_*_musl.Linux-x86_64.tar.zst
# → .sdk/openwrt-sdk-24.10-.../   ← cd here for steps 2–4
```

### 2. Prepare feeds inside the SDK

In steps 2 through 4, use the extracted SDK directory.
If you used the example above, replace `~/openwrt-sdk` with the actual path under `.sdk/`.

```sh
cd ~/openwrt-sdk
test -f feeds.conf || cp feeds.conf.default feeds.conf
./scripts/feeds update luci packages
./scripts/feeds install luci-base
```

### 3. Add this project as a feed

Use the **absolute path** to the `openwrt-feed` directory in your checkout.

```sh
echo "src-link fwlive /path/to/fwlive/openwrt-feed" >> feeds.conf
./scripts/feeds update fwlive
./scripts/feeds install luci-app-fwlive
```

See [`feeds.conf.example`](../feeds.conf.example).

### 4. Build the package only

```sh
make defconfig
make package/luci-app-fwlive/compile V=s
```

The build writes `bin/packages/<arch>/fwlive/luci-app-fwlive_*.ipk`.
The target determines `<arch>`. The registered feed name (`fwlive`) determines the package directory.

### 4a. Compile with Docker (optional; same result as §4)

For a Docker build, use the SDK driver from the project repository.
It selects the specified official SDK image and keeps the SDK in a named Docker volume.
You do not need a bind mount from the host.

```sh
./scripts/docker-sdk.sh build --target armsr-armv8 --version 24.10
```

The command prepares the feeds, compiles `luci-app-fwlive`, and copies the packages to `out/`.
For a different target or release, specify `--target x86-64` or another supported `--version`.
To see the available combinations, run `./scripts/docker-sdk.sh --help`.

### 5. Deploy on the router or QEMU guest

The examples use the package path from step 4.
For a Docker build, use the applicable package path under `out/`.

#### Typical LAN router

```sh
scp bin/packages/*/fwlive/luci-app-fwlive_*.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 'opkg install /tmp/luci-app-fwlive_*.ipk'
```

#### Linux: QEMU user networking (hostfwd)

```sh
./scripts/agent-build-and-deploy.sh --legacy-hostfwd --ipk bin/packages/*/fwlive/luci-app-fwlive_*.ipk
```

For LuCI, open **`http://127.0.0.1:8080`**.
For SSH, run **`ssh -p 2222 root@127.0.0.1`**.

#### macOS QEMU with vmnet (no host port forwarding)

For SSH and SCP, use the IP address of the guest and port 22.

```sh
scp -o StrictHostKeyChecking=no bin/packages/*/fwlive/luci-app-fwlive_*.ipk root@<guest-ip>:/tmp/luci-app-fwlive.ipk
ssh -o StrictHostKeyChecking=no root@<guest-ip> 'opkg install /tmp/luci-app-fwlive.ipk'
```

Alternatively, use the deployment script.

```sh
export QEMU_MAC_LAN=52:54:00:44:55:66
./scripts/agent-build-and-deploy.sh --ipk bin/packages/*/fwlive/luci-app-fwlive_*.ipk
```

## 6. Post-deploy: run the checks

1. Open **Status → Firewall Live View**.
2. If the table is empty, [add **`log`** to the fw4/nft rules](user/enabling-firewall-logs.md).

---

## When you would use a full buildroot instead

Use a full buildroot for a custom kernel, extra feeds in the firmware image, or reproducible OEM images.
The SDK is sufficient for the LuCI package alone.

---

## Troubleshooting / edge cases

## Expected noise during feed setup

When **`scripts/feeds`** reads Makefiles, the SDK can report **`has a dependency on 'libubox', which does not exist`** many times.
This message usually does not affect **`make package/luci-app-fwlive/compile`**.

The **kconfig** merge can also produce these common warnings.

- **`tmp/.config-package.in` … redefinition**
- **`Config-build.in` … defaults for choice**

If the SDK reports **`tmp/.packagedeps: … unterminated variable reference`**, do these steps.

1. In the SDK root directory, run **`rm -rf tmp`**.
2. Run **`make defconfig`** again.

## `lua.h: No such file or directory` or `ucode/module.h: No such file or directory`

Run `docker-sdk-official-setup-feeds.sh` again.
Do not skip the **`base`** feed.
LuCI requires headers from **`feeds/base`**.

## Apple Silicon Mac: Docker `linux/amd64` and GCC segfaults

Official OpenWrt SDKs contain binaries for **Linux x86_64** hosts.
On **Apple Silicon**, Docker uses CPU emulation for `linux/amd64` containers.
Under emulation, GCC can report a segmentation fault when CMake tests the compiler (for example, for `lucihttp`).

Select one of these options.

- For the recommended configuration, build on **Linux x86_64** (for example, Ubuntu desktop).
- To edit files on macOS, connect to a remote **x86_64** Docker host with **`docker context`** or **SSH**.
- Try the Docker Desktop option “Use Rosetta for x86/amd64”, OrbStack, or Colima. Results vary.

## Case-insensitive filesystem errors

An SDK bind mount from a case-insensitive macOS volume can cause this error.

```text
OpenWrt can only be built on a case-sensitive filesystem
```

Run `./scripts/docker-sdk.sh build --target armsr-armv8 --version 24.10`.
The driver keeps the SDK in a named Docker volume on a case-sensitive filesystem.

## `No rule to make target 'package/luci-app-fwlive/compile'`

This error can occur if the feeds are absent or the SDK configuration is incomplete.

- For Docker, run `./scripts/docker-sdk.sh setup --target armsr-armv8 --version 24.10`.
- For a host SDK, complete steps 2 through 4 above.

## macOS deployment: finding the guest IP

Find the **`hw_address`** entry in **`/var/db/dhcpd_leases`** that matches the QEMU **`mac=`** value for the LAN interface.
You do not need `sudo`.
