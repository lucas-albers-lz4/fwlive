# Full OpenWrt source: tools + toolchain (no SDK tarball)

Use the full OpenWrt source tree if you need a custom firmware image or a full buildroot.
You can build the host tools and cross toolchain in this tree without a separate SDK `.tar.zst` archive.
The first build can take hours and use 15 GB or more of disk space.

For routine **fwlive** work, use the **SDK** on **Linux x86_64**.
The first [SDK build](minimal-build-sdk.md) is faster.
See the [development environment](developer/environment.md) for host requirements.

## 1. Host prerequisites (Linux x86_64)

Install the OpenWrt [build dependencies](https://openwrt.org/docs/guide-developer/toolchain/install-buildsystem).
This example applies to Debian, Ubuntu, and Mint.

```sh
sudo apt update
sudo apt install build-essential clang flex bison g++ gawk gcc-multilib gettext \
  git libncurses5-dev libssl-dev python3-distutils rsync unzip zlib1g-dev file wget
```

If your distribution renamed **`libncurses5-dev`**, use **`libncurses-dev`**.

## 2. Check out OpenWrt and feeds

The commands below build only the app.
For the optional 25.12 runtime, follow the [source installation instructions](user/installation.md#3-feed-via-src-link-builders).

Select the OpenWrt branch that matches your QEMU image or router firmware.
This example uses **24.10**.

```sh
git clone https://git.openwrt.org/openwrt/openwrt.git
cd openwrt
git checkout openwrt-24.10   # match your QEMU image / router release

test -f feeds.conf || cp feeds.conf.default feeds.conf
./scripts/feeds update luci packages
./scripts/feeds install luci-base
```

## 3. Add the `fwlive` feed and install the package

Use the **absolute path** to the **`openwrt-feed`** directory in this repository.

```sh
echo "src-link fwlive /absolute/path/to/fwlive/openwrt-feed" >> feeds.conf
./scripts/feeds update fwlive
./scripts/feeds install luci-app-fwlive
```

## 4. Select the target (must match your device / QEMU image)

This example uses **`armsr` / `armv8`**, the target for the [QEMU disk image](armvirt-armsr-testing.md).

To select the target interactively, run this command.

```sh
make menuconfig
```

1. Set **Target System** to **Arm SystemReady (EFI) compatible** or the equivalent **`armsr`** option.
2. Set **Subtarget** to **armv8 (64-bit)**.
3. Save the configuration.
4. Exit `menuconfig`.

Alternatively, use these commands to select **`armsr` / `armv8` / Generic EFI** without `menuconfig`.
This configuration matches the usual QEMU **`combined-efi`** image.

**Caution** — If you need the current configuration, save a copy first.
The first command deletes the current `.config` file.

```sh
rm -f .config
printf '%s\n' \
  'CONFIG_TARGET_armsr=y' \
  'CONFIG_TARGET_armsr_armv8=y' \
  'CONFIG_TARGET_armsr_armv8_DEVICE_generic=y' \
  > .config
make defconfig
```

## 5. Build tools, then toolchain, then the package

For a new source tree, run the commands in this order.

```sh
make download          # optional; fetches sources early
make tools/install -j$(nproc)
make toolchain/install -j$(nproc)
make package/luci-app-fwlive/compile V=s
```

The **`/install`** targets put the tools and toolchain in the staging directories of the build system.
These targets complete the `make tools` and `make toolchain` stages.

Install the `.ipk` on the guest or router with `scp` and `opkg`.
See step 5 of the [SDK instructions](minimal-build-sdk.md).

## Notes

- The first `tools/install` and `toolchain/install` builds can take tens of minutes to hours.
  The time depends on the CPU and disk.
- For binary compatibility, the OpenWrt branch, QEMU image, and router firmware must use the same release series (for example, **24.10.x**).
- The package alone is sufficient to test **`luci-app-fwlive`**. A firmware build is optional.
