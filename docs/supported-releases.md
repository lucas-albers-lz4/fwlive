# Supported OpenWrt releases

The table lists the OpenWrt releases that `luci-app-fwlive` supports.
The app package is architecture-independent.
The 25.12 feed also includes an optional compiled runtime for `x86_64` and `aarch64_generic`.

| Release | Validated patch | Firewall stack | Package format |
|---------|-----------------|----------------|----------------|
| **23.05.x** | **23.05.5** | firewall4 / nft (EOL) | `.ipk` (`opkg`) |
| **24.10.x** | **24.10.8** | firewall4 / nft | `.ipk` (`opkg`) |
| **25.12.x** | **25.12.5** | firewall4 / nft | `.apk` (`apk`) |

For new installations, use **24.10 or later**.
The project does not support OpenWrt **21.02**, **22.03**, or earlier releases.
The SDK uses `snapshot` for internal builds only.

The published feed uses **23.05** for all supported patches in the 23.05 series.
The lab validated **23.05.5**. Installation does not require that specific patch.

See the [installation guide](user/installation.md) and the [requirements](user/requirements.md).

## 21.02.x (historical)

OpenWrt 21.02 has reached end of life (EOL).
The SDK matrix has no build or validation commands for 21.02.
The project does not publish a `…/21.02` feed.
Use any 21.02 IPK that you build from source only in a lab.
Do not install a package for 23.05 or later on 21.02.

The lab validated the app only on **21.02.7 in QEMU on x86-64**.
Typical fw3 devices use MIPS or ARM. The lab did not validate these devices on hardware or in QEMU for `armsr`.

- The **iptables** backend produces fw3 LOG entries with the **`kern.warn kernel:`** prefix and netfilter key-value fields.
  The parser also accepts the `iptables:` tag.
- LuCI uses the **`lua_prefix`** dispatcher. If `dispatcher.uc` is absent, the lab preparation script skips the ucode changes.

The lab used these commands to enable logging for a custom chain ([#7](https://github.com/lucas-albers-lz4/fwlive/issues/7)).

```sh
iptables -N my-debug
iptables -A my-debug -j LOG --log-prefix "my-chain: "
iptables -A my-debug -j ACCEPT
iptables -I INPUT -p icmp --icmp-type echo-request -j my-debug
```

Where available, the equivalent UCI setting for `@rule` entries is `option log '1'`.

## 22.03.x (historical)

OpenWrt 22.03 has reached EOL.
The SDK matrix has no build or validation commands for 22.03.
The project does not publish a `…/22.03` feed.
Use any 22.03 IPK that you build from source only in a lab.

- OpenWrt 22.03 and 23.05 used firewall4/nft. They shared one source feed, one JavaScript view, and one parser.
- OpenWrt did not publish `ghcr.io/openwrt/sdk:armsr-armv8-22.03.7`.
  The lab used **`x86-64-22.03.7`** to build the `_all` IPK.
- Some new x86 images for 22.03.7 do not contain `/etc/config/network`.
  The lab preparation script adds a DHCP `lan` section before the first boot.

## 23.05.x

The project supports OpenWrt **23.05.x** despite its EOL status.
For new installations, use **24.10 or later**.

- OpenWrt 23.05 uses firewall4/nft. The app uses the same source feed, JavaScript view, and parser as later versions.
- Many 23.05 images include the **ucode** dispatcher, but `uhttpd` still specifies `lua_prefix`.
  If the dispatcher is present, the lab preparation script adds `ucode_prefix`.

Build the `_all` IPK with the **armsr-armv8** SDK.
Then run the validation script.

```sh
./scripts/docker-sdk.sh build --target armsr-armv8 --version 23.05
./scripts/validate-openwrt.sh --version 23.05
# default: x86_64 + KVM (fast). Production-shaped target:
# ./scripts/validate-openwrt.sh --version 23.05 --qemu-target armsr
```

## 24.10.x

The IPK from the signed feed uses the shell RPC entry point.
It includes a helper for the configured log file.

## 25.12.x

On `x86_64` and `aarch64_generic`, `apk` automatically selects the matching runtime from the signed feed.
With the runtime, all six RPCs use ucode by default.

Without the runtime, the app uses the shell for Poll, Rules, and PTR.
It still uses ucode for Logging Status and the supported changes to WAN logging.

The published builds use the OpenWrt 25.12.5 SDK.
The [RPC tests on both architectures](evidence/issue-1623-installed-rpc.md) used installed packages on OpenWrt 25.12.5.

The `snapshot` target is for internal APK builds only.
