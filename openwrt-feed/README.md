# OpenWrt feed: `luci-app-fwlive`

Third-party feed containing **LuCI Firewall Live View** and its optional OpenWrt 25.12 companion, `fwlive-poll-runtime`.

## Documentation

| Audience | Link |
|----------|------|
| **Install & use on a router** | [`../docs/user/README.md`](../docs/user/README.md) |
| **Build from source / develop** | [`../docs/developer/README.md`](../docs/developer/README.md) |

## Distribution

| Path | Audience |
|------|----------|
| **[GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases)** | Router owners — prebuilt `.ipk` / `.apk` |
| **`src-link` feed** (below) | Firmware / SDK builders |
| **Docker SDK** | Contributors — see [build & test](../docs/developer/build-and-test.md) |

Maintainers: [Release workflow](../docs/release.md)

## Wire the feed

Use `src-link` with an absolute path to this directory and the standard
OpenWrt feeds for your SDK or source tree. Enable **LuCI → Applications →
luci-app-fwlive** in menuconfig. To build the native 25.12 pair, also register
and select `fwlive-poll-runtime` for the same target. [Source install commands](../docs/user/installation.md#3-feed-via-src-link-builders)

## Build paths

| Path | When |
|------|------|
| **Docker SDK** (recommended) | [`../docs/developer/build-and-test.md`](../docs/developer/build-and-test.md) |
| **Full OpenWrt tree** | [`../docs/openwrt-full-source-build.md`](../docs/openwrt-full-source-build.md) |
| **Native SDK tarball** | [`../docs/minimal-build-sdk.md`](../docs/minimal-build-sdk.md) |

## Runtime

- Menu visible when the `luci-app-fwlive` ACL is granted (no `nft`/`iptables` binary check)
- Published packages cover OpenWrt **23.05**, **24.10**, and **25.12**. [Supported releases](../docs/supported-releases.md)
- Runtime backend reporting follows the `nft` ruleset probe, not the image release version. A successful `nft list ruleset` reports `nft`; if that command fails, the backend remains `unknown`. If temporary-file setup fails before the probe, the current implementation reports `nft` with an enrichment error. Log lines tagged **iptables** still classify.
- Polls **`ubus fwlive poll`** (filtered firewall log lines from logd) — firewall rules must **`log`** matching traffic
- See [`../docs/user/enabling-firewall-logs.md`](../docs/user/enabling-firewall-logs.md)
