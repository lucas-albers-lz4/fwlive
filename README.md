# fwlive — Firewall Live View for OpenWrt

[![Tests](https://github.com/lucas-albers-lz4/fwlive/actions/workflows/fwlive-test.yml/badge.svg)](https://github.com/lucas-albers-lz4/fwlive/actions/workflows/fwlive-test.yml)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](LICENSE)

LuCI **Firewall Live View**: a live, filterable table of firewall **LOG** events on OpenWrt (firewall4/nft on **23.05+**) — inspired by OPNsense Live View, implemented as a small, portable LuCI app.

![Firewall Live View — Simple view](docs/user/assets/fwlive-simple-view.png)

## What it does

- Polls firewall log lines on **adaptive cadence** (fast path ~1s; [1/2/5s polling](docs/developer/architecture.md#design-choices)) — no page reload
- Shows **pass** / **drop** (and related actions) with clear styling
- **Simple view** (default) — compact table; click a row to expand the raw log message
- **Simple / Detail** — segmented View control; Detail shows the full 14-column table
- **Filter** by action, interface, protocol, addresses, ports; quick search across fields
- **Click-to-filter** and **URL hash** state for shareable troubleshooting views
- Resolves **rule names** from fw4/nft rule metadata and UCI firewall rule names where possible; iptables-tagged logs still classify

**Menu:** Status → Firewall Live View (`/cgi-bin/luci/admin/status/fwlive`)

Traffic appears only when firewall rules include **`log`**. After install, run the [quick-start commands](docs/user/enabling-firewall-logs.md#quick-start-after-install) (WAN zone logging or ping test) — stock configs log nothing by default.

Host unit tests (Linux **x86_64** only): `npm test` (runs `./scripts/fwlive-test.sh`). macOS is not a supported development host — see [Environment](docs/developer/environment.md). Legacy macOS/docs/scripts previously under `archive/` were removed; see git history if needed.

---

## Supported OpenWrt releases

| Release | Validated patch | Firewall stack | Package format |
|---------|-----------------|----------------|----------------|
| **23.05.x** | **23.05.5** | firewall4 / nft (EOL) | `.ipk` (`opkg`) |
| **24.10.x** | **24.10.8** | firewall4 / nft | `.ipk` (`opkg`) |
| **25.12.x** | **25.12.5** | firewall4 / nft | `.apk` (`apk`) |

**Not supported:** OpenWrt **21.02** / **22.03** and earlier. Historical lab notes remain in [supported releases](docs/supported-releases.md). Prefer **24.10+** for new deployments. `snapshot` is an internal SDK option only and is not a published feed.

The package is **`_all`** (LuCI JS + shell) — one artifact per OpenWrt release line works on any router architecture.

Details: [Supported releases](docs/supported-releases.md) · [Requirements](docs/user/requirements.md)

---

## Install

**Recommended — [binary feed](docs/binary-feed.md).** Run this on the router. It picks the signed feed for OpenWrt **23.05**, **24.10** (`opkg`), or **25.12** (`apk`):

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

On OpenWrt 25.12, the signed feed automatically selects the matching runtime on `x86_64` and `aarch64_generic`. All six RPC methods can then use ucode. [Installation guide](docs/user/installation.md)

**After install:** [enable logging](docs/user/enabling-firewall-logs.md#quick-start-after-install) — the table stays empty until you enable logging.

<details>
<summary>Other install methods</summary>

**GitHub Releases** — download the package for your OpenWrt version and install manually:

| OpenWrt | Package | Install |
|---------|---------|---------|
| **23.05.x** / **24.10.x** | `luci-app-fwlive_*_all.ipk` | `opkg install /tmp/luci-app-fwlive_*.ipk` |
| **25.12.x** | `luci-app-fwlive-*.apk` | `apk add --allow-untrusted /tmp/luci-app-fwlive-*.apk` |

The 25.12 app APK installs on its own. For native Poll, Rules, and PTR, install the runtime for your architecture from the same release. [Manual APK instructions](docs/user/installation.md#2-github-release-manual-download)

**Build from feed** (from your OpenWrt checkout or SDK tree — not the fwlive monorepo alone):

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

Full paths: [Installation guide](docs/user/installation.md) · [Binary feed](docs/binary-feed.md) · [Release workflow](docs/release.md) (maintainers)

---

## Documentation

| I want to… | Start here |
|------------|------------|
| **Install and use** on my router | **[User guide](docs/user/README.md)** |
| **Build, test, or contribute** | **[Developer guide](docs/developer/README.md)** |
| Browse all docs | [docs/README.md](docs/README.md) |
| Release history | [CHANGELOG.md](CHANGELOG.md) |
| FAQ | [docs/FAQ.md](docs/FAQ.md) |

### User guide (highlights)

| Guide | Summary |
|-------|---------|
| [Overview](docs/user/overview.md) | Problem, data flow, when to use it |
| [Requirements](docs/user/requirements.md) | Supported releases, firewall4/nft, dependencies |
| [Installation](docs/user/installation.md) | opkg, apk, or feed |
| [Using the UI](docs/user/using-the-ui.md) | Controls, filters, screenshots |
| [Enabling logs](docs/user/enabling-firewall-logs.md) | nft/fw4 `log` rules |

### Developer guide (highlights)

| Guide | Summary |
|-------|---------|
| [Environment](docs/developer/environment.md) | Linux x86_64, Docker SDK, QEMU |
| [Architecture](docs/developer/architecture.md) | LuCI JS + ubus + parser sync |
| [Build & test](docs/developer/build-and-test.md) | SDK matrix, validation, smoke |
| [Contributing](docs/developer/contributing.md) | Workflow and acceptance |

---

## Status

**Basic functionality complete** — current support floor is **23.05.5+**, with published packages for **23.05.5**, **24.10.8**, and **25.12.5**. Details: [acceptance criteria](docs/fwlive-acceptance.md).

| Phase | State |
|-------|-------|
| Live table + filters + rule names | Done |
| Multi-version x86 smoke | Done |
| Show hostnames, server-side read | Done — [ROADMAP](docs/ROADMAP.md) |
| Rule overlay, digest/SSE | Backlog |

---

## Repository layout

| Path | Purpose |
|------|---------|
| [`openwrt-feed/luci-app-fwlive/`](openwrt-feed/luci-app-fwlive/) | **Shipped package** |
| [`core/fwlive-log.js`](core/fwlive-log.js) | Parser source of truth |
| [`docs/user/`](docs/user/) | End-user documentation |
| [`docs/developer/`](docs/developer/) | Build & development documentation |
| [`scripts/`](scripts/) | SDK, QEMU lab, tests |
| [`feeds.conf.example`](feeds.conf.example) | Feed wiring template |

---

## Quick start (developers — x86 QEMU lab)

```sh
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
RELEASE=24.10.8 ./scripts/download-openwrt-x86-64.sh
sudo OWRT_IMG=lab/images/openwrt-x86-64-24.10.8.img ./scripts/qemu-lab-prepare-image.sh
OWRT_RELEASE=24.10.8 ./scripts/run-openwrt-x86-qemu.sh
./scripts/qemu-install-fwlive.sh
```

LuCI: http://localhost:8080/cgi-bin/luci/admin/status/fwlive

Full paths: [Developer environment](docs/developer/environment.md) · [QEMU lab](docs/developer/qemu-lab.md)

---

## License

**Apache-2.0** — see **[LICENSE](LICENSE)**. **OPNsense Live View** (BSD 2-Clause) UX reference — see **[ATTRIBUTION.md](ATTRIBUTION.md)**.
