# Requirements

## Router / OpenWrt

| Item | Requirement |
|------|-------------|
| **OpenWrt (primary releases)** | **24.10.x** or **25.12.x** |
| **OpenWrt (older release)** | **23.05.x**. The project tested 23.05.5 in the lab. This series has reached its end of life (EOL). See [Supported releases](../supported-releases.md). |
| **Unsupported releases** | OpenWrt **21.02**, **22.03**, and earlier releases |
| **Firewall** | **firewall4** (fw4) with nftables, the default on supported images |
| **LuCI** | JavaScript version of LuCI (`luci-base`) |
| **Logging** | `logd` and `jsonfilter` |
| **RPC** | `rpcd` for the `fwlive` methods on `ubus`, including `poll`, `resolve`, and `rules` |

The `luci-app-fwlive` access control list (ACL) controls access to the menu entry.
LuCI can show the entry without the `iptables` or `nft` executable.
The app uses firewall4 and nftables for rule information.

## Supported OpenWrt releases

The project tested these releases in the lab.

| Release | Package format | Notes |
|---------|----------------|-------|
| **23.05.x** | `.ipk` (`opkg`) | LuCI uses the ucode dispatcher. This series is EOL. See [Supported releases](../supported-releases.md). |
| **24.10.x** | `.ipk` (`opkg`) | Primary production target |
| **25.12.x** | `.apk` (`apk`) | The app uses ucode for Logging Status and supported changes to WAN logging. The optional runtime adds ucode support for Poll, Rules, and reverse DNS. |

If possible, upgrade OpenWrt 23.05.x to **24.10** or later.

The app recognizes log lines with the `iptables` tag, including lines from `iptables-nft` and `xt_LOG`.
It can detect standalone **iptables-legacy** but does not support it.
The app reads logs. It does not use iptables TRACE. See the [iptables logging reference](../fwlive-iptables-logging.md).

The app APK works on all router architectures.
The optional 25.12 runtime supplies compiled process guards and a dependency on the DNS resolver.
The [signed feed](../binary-feed.md#openwrt-2512-runtime) supplies separate runtime APKs for `x86_64` and `aarch64_generic`.

## What you need on the router

- Sufficient free flash memory and RAM for the app and any runtime packages
- Firewall rules that [log the traffic you want to see](enabling-firewall-logs.md)
- A LuCI session with read access through the `luci-app-fwlive` ACL
- For live polling, separate permission to read the system log in the same session
- To change WAN logging, write access through the `luci-app-fwlive` ACL

The default administrator account has these permissions.

## What you do not need

- Docker, QEMU, or a Linux build host on the router
- OPNsense or other software from outside OpenWrt
- iptables TRACE or nft trace. Firewall rules with `log` are sufficient.

## Build host (only if you compile yourself)

For a build from source, use a **Linux x86_64** host with the OpenWrt SDK or the full OpenWrt source tree.
See the [developer guide](../developer/README.md).
You can install a prebuilt `.ipk` or `.apk` package without a build host.
