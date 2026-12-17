# OpenWrt feed: `luci-app-fwlive`

This third-party feed contains **LuCI Firewall Live View**. It also contains `fwlive-poll-runtime`, the optional runtime for OpenWrt 25.12.

## Documentation

| Audience | Link |
|----------|------|
| **Router owners** | [Installation and operation](../docs/user/README.md) |
| **Developers** | [Build and development instructions](../docs/developer/README.md) |

## Distribution

| Path | Audience |
|------|----------|
| **[GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases)** | Router owners who need `.ipk` or `.apk` files |
| **`src-link` feed** | Firmware and SDK builders |
| **Docker SDK** | Contributors who [build and test the app](../docs/developer/build-and-test.md) |

For maintainers, see the [release workflow](../docs/release.md).

## Wire the feed

1. Configure the standard OpenWrt feeds for your SDK or source tree.
2. Add a `src-link` entry with the absolute path to this directory.
3. In `menuconfig`, select **LuCI → Applications → luci-app-fwlive**.

For the native 25.12 package pair, do these additional steps.

1. Register `fwlive-poll-runtime`.
2. Select the runtime for the same target as the app.

For the commands, see the [source installation instructions](../docs/user/installation.md#3-feed-via-src-link-builders).

## Build paths

| Build method | Instructions |
|--------------|--------------|
| **Docker SDK** (recommended) | [Build and test](../docs/developer/build-and-test.md) |
| **Full OpenWrt tree** | [Build from source](../docs/openwrt-full-source-build.md) |
| **Native SDK tarball** | [Build with the SDK](../docs/minimal-build-sdk.md) |

## Runtime

The published packages support [OpenWrt **23.05**, **24.10**, and **25.12**](../docs/supported-releases.md).
LuCI shows the menu when the user has the `luci-app-fwlive` ACL.
The menu check does not require the `nft` or `iptables` executable.

The app uses the result of `nft list ruleset` to identify the firewall backend.
The OpenWrt version does not determine the result.

| Condition | Reported backend |
|-----------|------------------|
| The command succeeds. | `nft` |
| The command fails. | `unknown` |
| The app cannot prepare temporary files before the check. | `nft` with an enrichment error |

The app calls `ubus fwlive poll` to get filtered firewall log entries from logd.
The parser also classifies entries with the **iptables** tag.
To record traffic, [enable **`log`** on the applicable firewall rules](../docs/user/enabling-firewall-logs.md).
