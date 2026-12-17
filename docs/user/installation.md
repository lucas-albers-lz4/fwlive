# Installation

Most users install from the **[binary feed](#1-binary-feed-recommended)**. It needs no manual download. When the feed does not work for you, use the other methods.

## 1. Binary feed (recommended)

Install directly from the signed GitHub Pages feed — no manual download.

| OpenWrt | Package manager | Feed path |
|---------|-----------------|-----------|
| **23.05** / **24.10** | `opkg` | `…/23.05` or `…/24.10` |
| **25.12.x** | `apk` | `…/25.12/all` |

OpenWrt **21.02** / **22.03** are unsupported: those feed directories are no longer published.

Run this on the router. It reads `/etc/openwrt_release` and installs from the matching **23.05** / **24.10** (`opkg`) or **25.12** (`apk`) feed:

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

On OpenWrt 25.12, this installs the matching `fwlive-poll-runtime` automatically when the feed has it for your package architecture (`x86_64` or `aarch64_generic`). The runtime pulls in `ucode-mod-resolv` from the OpenWrt base feed. With the matching runtime, all six RPCs default to ucode. [Feed layout and signing keys](../binary-feed.md#openwrt-2512-runtime)

<details>
<summary>Other install methods</summary>

Use these methods when the binary feed does not work for you. Most users do not need them.

## 2. GitHub Release (manual download)

Download the prebuilt package from **[GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases)** for your OpenWrt version.

`luci-app-fwlive` supplies the view and all six RPC methods. Releases may also publish individual language packages.

| OpenWrt | Artifact | Package manager |
|---------|----------|-----------------|
| **23.05** / **24.10** | `luci-app-fwlive_*_all.ipk` | `opkg` |
| **25.12.x** | `luci-app-fwlive-*.apk` | `apk` |

GitHub Release `.ipk` names include the OpenWrt line (`_23.05` or `_24.10`) so both files can attach to one release. Download the file that matches your OpenWrt version.

Choose the architecture-independent app for your OpenWrt series. If you want the 25.12 companion runtime, run `apk --print-arch` on the router and choose the runtime APK with that suffix, such as `aarch64_generic`.

Copy to the router and install:

**OpenWrt 23.05 / 24.10** (`opkg`):

```sh
scp luci-app-fwlive_*.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 opkg install /tmp/luci-app-fwlive_*.ipk
```

**OpenWrt 25.12.x** (`apk`):

```sh
scp luci-app-fwlive-*.apk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 apk add --allow-untrusted /tmp/luci-app-fwlive-*.apk
```

Installing the app APK alone uses shell for Poll, Rules, and reverse DNS. Logging Status and supported WAN logging changes use ucode. To enable the full native path manually, download both the app APK and the `fwlive-poll-runtime-*.apk` ending in your APK architecture from the same release, then pass both files to the same `apk add --allow-untrusted` command. Keep the matching OpenWrt base repositories enabled for the runtime dependencies. The signed feed above handles package pairing and signature verification.

### Optional locale packages

On releases that publish locale assets, GitHub Releases also attach:

| LuCI language | Package |
|---------------|---------|
| German | `luci-i18n-fwlive-de` |
| Russian | `luci-i18n-fwlive-ru` |
| Simplified Chinese | `luci-i18n-fwlive-zh-cn` (`po/zh_Hans` maps to package language `zh-cn`) |

Install only the package that matches the LuCI language you use, with the same OpenWrt line as the app (`.ipk` with `_23.05` or `_24.10`, or `.apk` for 25.12). Example for German:

**OpenWrt 23.05 / 24.10** (`opkg`):

```sh
scp luci-i18n-fwlive-de_*_all.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 opkg install /tmp/luci-i18n-fwlive-de_*_all.ipk
```

**OpenWrt 25.12.x** (`apk`):

```sh
scp luci-i18n-fwlive-de-*.apk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 apk add --allow-untrusted /tmp/luci-i18n-fwlive-de-*.apk
```

Replace `de` with `ru` or `zh-cn` for the other languages. Feed names for the same packages: [Binary feed](../binary-feed.md).

Refresh LuCI in the browser. The menu appears under **Status → Firewall Live View**.

## 3. Feed via src-link (builders)

Use when you compile firmware or run the official OpenWrt SDK and want `luci-app-fwlive` in your tree.

1. Clone this repository on your build machine:

   ```sh
   git clone https://github.com/lucas-albers-lz4/fwlive.git
   ```

2. Register the feed with an **absolute path** to `openwrt-feed/`:

   ```sh
   test -f feeds.conf || cp feeds.conf.default feeds.conf
   echo "src-link fwlive /absolute/path/to/fwlive/openwrt-feed" >> feeds.conf
   ./scripts/feeds update luci packages fwlive
   ./scripts/feeds install luci-base luci-app-fwlive
   ```

   Template: [`feeds.conf.example`](../../feeds.conf.example)

   **Note:** Do **not** use `src-git` pointing at the main `fwlive` repo. OpenWrt expects packages at the feed checkout root; this monorepo keeps the feed under `openwrt-feed/`. Use `src-link` after clone.

3. Enable in `menuconfig`: **LuCI → Applications → luci-app-fwlive**

4. Build:

   ```sh
   make package/luci-app-fwlive/compile V=s
   ```

   Install the generated app package from `bin/packages/`. For the
   native 25.12 profile, also register and select `fwlive-poll-runtime` in
   menuconfig for the same target and build it with the app.

   ```sh
   ./scripts/feeds install fwlive-poll-runtime
   make menuconfig
   make package/luci-app-fwlive/compile package/fwlive-poll-runtime/compile V=s
   ```

   Install both resulting APKs together to activate the native profile.

## 4. Docker SDK (developers / lab)

On **Linux x86_64**:

```sh
./scripts/docker-sdk.sh build --target armsr-armv8 --version 24.10
# or for x86 router / QEMU lab:
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
```

Packages land under `out/<arch>/<version-label>/fwlive/` (e.g.
`out/aarch64_generic/24.10.8/fwlive/` or `out/aarch64_generic/snapshot/fwlive/`;
`--version 24.10` resolves to `24.10.8` via `sdk_matrix_version_label`).
Deploy with `scp` + `opkg`/`apk` as in [section 2](#2-github-release-manual-download).

For a full QEMU lab loop (build → boot → install), see [Developer: QEMU lab](../developer/qemu-lab.md).

</details>

## After install

1. Make sure that the menu shows: **Status → Firewall Live View**
2. **[Enable logging — quick start](enabling-firewall-logs.md#quick-start-after-install)** — the table is empty on stock configurations until you turn logging on. Run the WAN zone one-liner there to see real drop/reject traffic, or the ping test for a quick firewall row.
3. Read [Using the UI](using-the-ui.md)

## Upgrading

Re-install the new version over the existing one. No LuCI configuration migration is needed.

If you used **Enable logging**, WAN zone `log` stays on across upgrades until you turn it off or uninstall the package (see below).

**opkg (23.05 / 24.10):**
```sh
opkg update && opkg install luci-app-fwlive
```

**apk (25.12.x):**
```sh
apk update && apk upgrade luci-app-fwlive
```

If you installed from a **GitHub Release `.apk` file**, that install pins the
package identity in `world`. When `apk upgrade luci-app-fwlive` does not move you
to the feed version, reset versioned pins with:

```sh
apk update && apk upgrade --available
```

**Warning:** `apk upgrade --available` resets **all** installed packages to the
versions available from your configured repositories. It can replace or downgrade
packages system-wide — not only `luci-app-fwlive`. Use it when you need to clear
a release-file pin, not as a routine single-package upgrade.

After upgrade, refresh the LuCI page in your browser (may need a cache-busting hard refresh: Ctrl+Shift+R / Cmd+Shift+R).

## Uninstall

```sh
opkg remove luci-app-fwlive    # 23.05 / 24.10
apk del luci-app-fwlive        # 25.12.x
```

**Enable logging** changes the WAN firewall zone in `/etc/config/firewall` (same as **Network → Firewall**). On uninstall, the package tries to restore the saved baseline for the original WAN zone. On the first enable, when the filter-log bit was off, that baseline is the current `log` value. If you use **Enable logging** while logging is already enabled and no baseline exists, fwlive reconstructs a baseline by clearing only its filter-log bit from the then-current mask; this is not a historical pre-fwlive snapshot. If you never used **Enable logging**, there is no baseline file and uninstall does not change firewall UCI.

For the already-enabled/missing-baseline case, unrelated `log` bits are preserved: an existing `log=3` produces a baseline of `2` and uninstall restores `2`. If the only bit was the filter-log bit (`log=1`), the baseline records an unset value and uninstall removes the zone's `log` option; you may need to re-enable it under Network → Firewall. The behavior is covered in `tests/fwlive-logging.test.sh`. Baseline saving is best effort; if fwlive cannot save it, uninstall does not change the zone's `log` option.

A new baseline in `/etc/fwlive/wan-log-baseline-v2` records the zone name,
configured network and device bindings, and the UCI section ID for a named
zone. An identity mismatch detected before the write leaves UCI unchanged.
A mismatch detected after commit keeps the marker for recovery, and UCI may
already contain the restored log value.

Before deleting and recreating a WAN zone, review its saved baseline and move
the file to a safe location for manual recovery. A replacement anonymous zone
can match the saved identity if its name, network and device bindings match.
A replacement named zone must also reuse the saved UCI section ID. A matching
stale baseline can make uninstall change the replacement zone's logging.
Verify the new zone's logging settings under **Network → Firewall** after
replacing it.

If you already replaced the zone, review any saved baseline before uninstall.
If it belongs to the previous zone, move it to a safe location before
uninstalling. Check the replacement zone's logging settings again after uninstall.

If Enable would change logging and fwlive detects that the selected WAN zone
does not match the saved identity, LuCI identifies
`/etc/fwlive/wan-log-baseline-v2` and leaves logging unchanged.
Review the saved zone and value and move the file to a safe location for manual
recovery before retrying Enable. Keep the saved file if you may need to restore
the previous zone's logging settings.

Older versions used `/etc/fwlive/wan-log-baseline` for a single log value.
An older package ignores the versioned marker after a downgrade, so it remains
available for manual recovery or for a later version that can read it.
Uninstall and Disable preserve legacy markers for manual recovery. A legacy
marker blocks automatic restoration and an Enable that would change UCI, even
when a versioned record also exists. LuCI identifies the legacy file when it
blocks Enable. Review the saved value and the zone it belonged to, then move
the file to a safe location for manual recovery before retrying Enable.

The baseline file stays and a `fwlive` syslog notice is logged if restore cannot
complete or be confirmed. This can happen when there is no WAN zone, the initial
logging lock is unavailable, firewall changes are already pending, the UCI
commit does not verify, the firewall reload fails, the lock cannot be
reacquired after reload, or the value after reload does not match the baseline.

A firewall reload can fail after fwlive commits the baseline to UCI, so the
live firewall may keep using its previous value. If the lock cannot be
reacquired after a successful reload or post-reload verification differs, the
baseline file stays because fwlive cannot safely confirm completion. Check
`logread` for `WAN log baseline restore` and turn logging off under **Network
→ Firewall** (or edit the zone) if the bit is still set.
