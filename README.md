# fwlive — Firewall Live View for OpenWrt

[![Tests](https://github.com/lucas-albers-lz4/fwlive/actions/workflows/fwlive-test.yml/badge.svg)](https://github.com/lucas-albers-lz4/fwlive/actions/workflows/fwlive-test.yml)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](LICENSE)

**Firewall Live View** is a LuCI app that shows firewall log events on OpenWrt.
You can filter the table as new events arrive.
The app uses firewall4 (fw4) and nftables on supported releases from **23.05**.
OPNsense Live View was the design reference.

![Firewall Live View in Simple mode with the Help button beside the title, filter controls, and ICMP events](docs/user/assets/fwlive-simple-view.png)

## What it does

- The app polls the log at [intervals of 1, 2, or 5 seconds](docs/developer/architecture.md#design-choices) without a page reload.
- Colors identify **pass**, **drop**, and other actions.
- The default **Simple** view shows a compact table. Click a row to see the full log message.
- Select **Detail** under **View** to see all 14 columns.
- Filter by action, interface, protocol, address, or port. Use **Quick search** to search across fields.
- Click a value to filter the table. The URL fragment stores the filters so that you can share the view.
- The app uses fw4, nftables, and UCI data to find rule names when possible.
  It also recognizes log lines with the `iptables` tag.

In LuCI, open **Status → Firewall Live View** (`/cgi-bin/luci/admin/status/fwlive`).

The table shows traffic only if the firewall rules include `log`.
The default OpenWrt configuration logs very little traffic.
After installation, use the [quick start](docs/user/enabling-firewall-logs.md#quick-start-after-install) for WAN zone logging or a ping test.

For code changes, start with the [maintainer guide](MAINTAINERS.md).

For host tests, run `npm test` on **Linux x86_64**. This command runs `./scripts/fwlive-test.sh`.
The project does not support macOS as a development host. See [Environment](docs/developer/environment.md).
The Git history contains the former macOS files, documentation, and scripts from `archive/`.

---

## Supported OpenWrt releases

| Release | Validated patch | Firewall stack | Package format |
|---------|-----------------|----------------|----------------|
| **23.05.x** | **23.05.5** | firewall4 / nft (EOL) | `.ipk` (`opkg`) |
| **24.10.x** | **24.10.8** | firewall4 / nft | `.ipk` (`opkg`) |
| **25.12.x** | **25.12.5** | firewall4 / nft | `.apk` (`apk`) |

For new installations, use **24.10 or later**.
The project does not support OpenWrt **21.02**, **22.03**, or earlier releases.
For historical lab results, see [Supported releases](docs/supported-releases.md).
The SDK uses `snapshot` for internal builds only. The project does not publish a snapshot feed.

For each supported release series, the same app package (`_all`) works on all router architectures.
See [Supported releases](docs/supported-releases.md) and [Requirements](docs/user/requirements.md).

---

## Install

Use the signed [binary feed](docs/binary-feed.md) for automatic package selection and signature checks.
Run these commands on the router.
The script selects `opkg` for OpenWrt **23.05** or **24.10** and `apk` for **25.12**.

```sh
BASE='https://lucas-albers-lz4.github.io/fwlive-packages'
. /etc/openwrt_release
feed="$(echo "$DISTRIB_RELEASE" | cut -d. -f1,2)"
case "$feed" in
  23.05|24.10)
    wget -O /tmp/fwlive.key "$BASE/public.key" || exit 1
    opkg-key add /tmp/fwlive.key || exit 1
    echo "src/gz fwlive $BASE/$feed" >> /etc/opkg/customfeeds.conf
    opkg update && opkg install luci-app-fwlive
    ;;
  25.12)
    wget -O /tmp/fwlive-feed.rsa.pub "$BASE/fwlive-feed.rsa.pub" || exit 1
    mkdir -p /etc/apk/keys /etc/apk/repositories.d
    cp /tmp/fwlive-feed.rsa.pub /etc/apk/keys/fwlive-feed.rsa.pub || exit 1
    printf '%s\n' "$BASE/$feed/all/packages.adb" > /etc/apk/repositories.d/fwlive.list
    apk update && apk add luci-app-fwlive
    ;;
  21.02|22.03)
    echo "OpenWrt $DISTRIB_RELEASE is unsupported; no published feed" >&2
    exit 1
    ;;
  *)
    echo "OpenWrt $DISTRIB_RELEASE is not a published fwlive feed (23.05/24.10 opkg, 25.12 apk)" >&2
    exit 1
    ;;
esac
```

On OpenWrt 25.12, the signed feed automatically selects the runtime for `x86_64` or `aarch64_generic`.
With this runtime, all six RPC methods use ucode by default.
See the [installation guide](docs/user/installation.md).

After installation, [enable logging](docs/user/enabling-firewall-logs.md#quick-start-after-install).
The table stays empty until the firewall logs an event.

<details>
<summary>Other installation methods</summary>

**GitHub Releases**

1. Download the package for your OpenWrt series from [GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases).
2. Copy the package to `/tmp/` on the router.
3. On the router, run the installation command for your release.

| OpenWrt | Package | Installation command |
|---------|---------|----------------------|
| **23.05.x** or **24.10.x** | `luci-app-fwlive_*_all.ipk` | `opkg install /tmp/luci-app-fwlive_*.ipk` |
| **25.12.x** | `luci-app-fwlive-*.apk` | `apk add --allow-untrusted /tmp/luci-app-fwlive-*.apk` |

On OpenWrt 25.12, you can install the app APK alone.
To use ucode for Poll, Rules, and reverse DNS (PTR), also install the runtime for your architecture.
Use both APKs from the same release. See the [manual installation instructions](docs/user/installation.md#2-github-release-manual-download).

**Build from the feed**

Run these commands in your OpenWrt source tree or SDK.
Replace `/absolute/path/to/fwlive/openwrt-feed` with the absolute path to the feed directory in your local copy of fwlive.

```sh
git clone https://github.com/lucas-albers-lz4/fwlive.git
# In feeds.conf inside your OpenWrt/SDK checkout:
test -f feeds.conf || cp feeds.conf.default feeds.conf
echo "src-link fwlive /absolute/path/to/fwlive/openwrt-feed" >> feeds.conf
./scripts/feeds update luci packages fwlive
./scripts/feeds install luci-base luci-app-fwlive
```

See [Installation → Feed via src-link](docs/user/installation.md#3-feed-via-src-link-builders).

</details>

For more information, see the [installation guide](docs/user/installation.md) and [binary feed](docs/binary-feed.md).
For maintainers, see the [release workflow](docs/release.md).

---

## Documentation

| Task | Reference |
|------|-----------|
| Install and use the app on a router | [User guide](docs/user/README.md) |
| Build, test, or contribute | [Developer guide](docs/developer/README.md) |
| Find all documentation | [docs/README.md](docs/README.md) |
| Read the release history | [CHANGELOG.md](CHANGELOG.md) |
| Find answers to common questions | [docs/FAQ.md](docs/FAQ.md) |

### User guide (highlights)

| Guide | Topics |
|-------|--------|
| [Overview](docs/user/overview.md) | Purpose, data flow, and uses |
| [Requirements](docs/user/requirements.md) | Supported releases, firewall4, nftables, and dependencies |
| [Installation](docs/user/installation.md) | Binary feed, `opkg`, and `apk` |
| [Using the UI](docs/user/using-the-ui.md) | Controls, filters, and screenshots |
| [Enabling logs](docs/user/enabling-firewall-logs.md) | Rules with `log` in nftables and fw4 |

### Developer guide (highlights)

| Guide | Topics |
|-------|--------|
| [Environment](docs/developer/environment.md) | Linux x86_64, Docker SDK, and QEMU |
| [Architecture](docs/developer/architecture.md) | LuCI JavaScript, `ubus`, and parser synchronization |
| [Build & test](docs/developer/build-and-test.md) | SDK matrix, validation, and smoke tests |
| [Contributing](docs/developer/contributing.md) | Workflow and acceptance criteria |

---

## Status

The basic features are complete.
The project publishes packages for **23.05.x**, **24.10.x**, and **25.12.x**.
The lab validated **23.05.5**, **24.10.8**, and **25.12.5**.
See the [acceptance criteria](docs/fwlive-acceptance.md).

| Feature or test | Status |
|-----------------|--------|
| Live table, filters, and rule names | Complete |
| Smoke tests on multiple OpenWrt releases for x86 | Complete |
| Hostname display and log access on the server | Complete. See the [roadmap](docs/ROADMAP.md). |
| Rule overlay, digest, and server-sent events (SSE) | Backlog |

---

## Repository layout

| Path | Purpose |
|------|---------|
| [`openwrt-feed/luci-app-fwlive/`](openwrt-feed/luci-app-fwlive/) | OpenWrt app package |
| [`core/fwlive-log.js`](core/fwlive-log.js) | Primary parser source |
| [`docs/user/`](docs/user/) | User documentation |
| [`docs/developer/`](docs/developer/) | Build and development documentation |
| [`scripts/`](scripts/) | SDK, QEMU lab, and test scripts |
| [`feeds.conf.example`](feeds.conf.example) | Template for the feed configuration |

---

## Quick start (developers — x86 QEMU lab)

```sh
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
RELEASE=24.10.8 ./scripts/download-openwrt-x86-64.sh
sudo OWRT_IMG=lab/images/openwrt-x86-64-24.10.8.img ./scripts/qemu-lab-prepare-image.sh
OWRT_RELEASE=24.10.8 ./scripts/run-openwrt-x86-qemu.sh
./scripts/qemu-install-fwlive.sh
```

Open [Firewall Live View in LuCI](http://localhost:8080/cgi-bin/luci/admin/status/fwlive).

See [Developer environment](docs/developer/environment.md) and [QEMU lab](docs/developer/qemu-lab.md).

---

## License

The app uses the **Apache-2.0** license. See [LICENSE](LICENSE).
For the OPNsense Live View design reference (BSD 2-Clause), see [ATTRIBUTION.md](ATTRIBUTION.md).
