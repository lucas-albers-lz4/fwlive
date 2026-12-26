# Installation

Use the **[binary feed](#1-binary-feed-recommended)** for automatic downloads and signature checks.
For a manual installation or a build from source, see **Other installation methods** below.

## Limited LuCI accounts

If you use `luci-app-acl`, open **System → ACL Settings**. Keep the two basic LuCI read groups, `unauthenticated` and `luci-base`. If you configure an account in `/etc/config/rpcd` by hand, include both groups in its read list. LuCI uses them to load the page and check the session. Missing grants can cause a **Session expired** dialog immediately after login.

| What the account needs | Additional grant |
| --- | --- |
| Open Firewall Live View and see WAN logging status | Read `luci-app-fwlive` |
| See live firewall events | Also read `luci-mod-status-logs` (System Log) |
| Enable or disable WAN logging | Write `luci-app-fwlive` in addition to app read access |

System Log grants access to the full system log. Give it only to users who may read that log. The app does not grant it automatically. Sign out and back in after changing permissions. Without System Log, the page explains why live polling is unavailable. Without app write access, the WAN logging status remains visible and the controls for changing it are hidden.

## 1. Binary feed (recommended)

The package manager installs the app from the signed feed on GitHub Pages.

| OpenWrt | Package manager | Feed path |
|---------|-----------------|-----------|
| **23.05** or **24.10** | `opkg` | `…/23.05` or `…/24.10` |
| **25.12.x** | `apk` | `…/25.12/all` |

The project no longer supports OpenWrt **21.02** or **22.03**. The feed has no directories for these releases.

Run these commands on the router.
The script reads `/etc/openwrt_release` to select the feed for your OpenWrt release.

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

On OpenWrt 25.12, `apk` also installs `fwlive-poll-runtime` if the feed has a package for your architecture (`x86_64` or `aarch64_generic`).
The runtime uses `ucode-mod-resolv` from the OpenWrt base feed.
With the correct runtime, all six RPC methods use ucode by default.
See [Feed layout and signing keys](../binary-feed.md#openwrt-2512-runtime).

<details>
<summary>Other installation methods</summary>

## 2. GitHub Release (manual download)

The `luci-app-fwlive` package contains the LuCI page and all six RPC methods.
For each supported OpenWrt series, the same app package works on all router architectures.

| OpenWrt | App package | Package manager |
|---------|-------------|-----------------|
| **23.05** or **24.10** | `luci-app-fwlive_*_all.ipk` | `opkg` |
| **25.12.x** | `luci-app-fwlive-*.apk` | `apk` |

A single release can contain two `.ipk` files for the app.
The file name includes `_23.05` or `_24.10` to identify the OpenWrt series.

1. Download the app package for your OpenWrt series from **[GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases)**.
2. In the applicable example below, replace `192.168.1.1` with the address of your router.
   For the optional 25.12 runtime, read the instructions for both APKs before installation.
3. Use the `scp` command to copy the package to the router.
4. Use the `ssh` command to install the package.

**OpenWrt 23.05 or 24.10 (`opkg`)**

```sh
scp luci-app-fwlive_*.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 opkg install /tmp/luci-app-fwlive_*.ipk
```

**OpenWrt 25.12.x (`apk`)**

```sh
scp luci-app-fwlive-*.apk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 apk add --allow-untrusted /tmp/luci-app-fwlive-*.apk
```

With only the app APK, Poll, Rules, and reverse DNS use the shell.
Logging Status and supported changes to WAN logging use ucode.

To use ucode for all six methods on OpenWrt 25.12, install both APKs together.

1. Run `apk --print-arch` on the router.
2. From the same release as the app, download the `fwlive-poll-runtime-*.apk` file with that architecture suffix (for example, `aarch64_generic`).
3. Copy the runtime APK to the router.
4. Keep the OpenWrt base repositories for your release active for the runtime dependencies.
5. Include both APK files in the same `apk add --allow-untrusted` command.

On `x86_64` and `aarch64_generic`, `apk` selects both packages from the signed feed.
On other 25.12 architectures, the feed supplies only the app.
`apk` verifies the index signature and checks package integrity against the index.

### Optional locale packages

Some releases include separate language packages.

| LuCI language | Package |
|---------------|---------|
| German | `luci-i18n-fwlive-de` |
| Russian | `luci-i18n-fwlive-ru` |
| Simplified Chinese | `luci-i18n-fwlive-zh-cn` (`po/zh_Hans` corresponds to `zh-cn`) |

1. Select only the package for your LuCI language.
2. Make sure that the package matches the OpenWrt series of the app.
   Use `.ipk` with `_23.05` or `_24.10`, or `.apk` for 25.12.
3. For Russian or Simplified Chinese, replace `de` with `ru` or `zh-cn` in the German example.
4. Copy the package to the router with `scp`.
5. Install the package with `ssh`.

**OpenWrt 23.05 or 24.10 (`opkg`)**

```sh
scp luci-i18n-fwlive-de_*_all.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 opkg install /tmp/luci-i18n-fwlive-de_*_all.ipk
```

**OpenWrt 25.12.x (`apk`)**

```sh
scp luci-i18n-fwlive-de-*.apk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 apk add --allow-untrusted /tmp/luci-i18n-fwlive-de-*.apk
```

For the package names in the feed, see [Binary feed](../binary-feed.md).

Refresh LuCI in the browser. The menu shows **Status → Firewall Live View**.

## 3. Feed via src-link (builders)

Use this procedure to add `luci-app-fwlive` to your OpenWrt source tree or the official OpenWrt SDK.

1. Clone this repository on your build computer.

   ```sh
   git clone https://github.com/lucas-albers-lz4/fwlive.git
   ```

2. Go to the root directory of the OpenWrt source tree or SDK.
3. In the commands below, replace `/absolute/path/to/fwlive/openwrt-feed` with the absolute path to your `openwrt-feed/` directory.
   See the [`feeds.conf.example`](../../feeds.conf.example) template.
4. Use `src-link` to register the feed.
   Do not use `src-git` with the root of the `fwlive` repository.
   OpenWrt expects packages in the root of the feed. This repository keeps them in `openwrt-feed/`.

   ```sh
   test -f feeds.conf || cp feeds.conf.default feeds.conf
   echo "src-link fwlive /absolute/path/to/fwlive/openwrt-feed" >> feeds.conf
   ./scripts/feeds update luci packages fwlive
   ./scripts/feeds install luci-base luci-app-fwlive
   ```

5. In `menuconfig`, select **LuCI → Applications → luci-app-fwlive**.
6. Build the app package.

   ```sh
   make package/luci-app-fwlive/compile V=s
   ```

7. For the app alone, install the package from `bin/packages/`.

For the native runtime on 25.12, use these additional steps before installation.

1. Use `./scripts/feeds install` to register `fwlive-poll-runtime`.
2. In `menuconfig`, select `fwlive-poll-runtime` for the same target as the app.
3. Build both packages with the last command.

   ```sh
   ./scripts/feeds install fwlive-poll-runtime
   make menuconfig
   make package/luci-app-fwlive/compile package/fwlive-poll-runtime/compile V=s
   ```

4. Install both APKs together.

## 4. Docker SDK (developers / lab)

On **Linux x86_64**, run the command for your target.

```sh
./scripts/docker-sdk.sh build --target armsr-armv8 --version 24.10
# or for x86 router / QEMU lab:
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
```

The SDK writes packages to `out/<arch>/<version-label>/fwlive/`.
For example, `sdk_matrix_version_label` selects `24.10.8` for `--version 24.10`.
For `aarch64_generic`, the SDK then uses `out/aarch64_generic/24.10.8/fwlive/`.
For a snapshot of the same target, it uses `out/aarch64_generic/snapshot/fwlive/`.

Use the `scp` and `opkg` or `apk` commands in [section 2](#2-github-release-manual-download).
For build, boot, and installation instructions, see [QEMU lab](../developer/qemu-lab.md).

</details>

## After install

The default OpenWrt configuration usually gives you an empty table.

1. Open **Status → Firewall Live View** in LuCI.
2. Follow the [quick start for firewall logging](enabling-firewall-logs.md#quick-start-after-install).
   WAN zone logging shows packets that the firewall drops or rejects. The ping test supplies a test event.
3. Read [Using the UI](using-the-ui.md).

## Upgrading

Install the new version over the current version. You can keep your LuCI configuration.
If you used **Enable logging**, the WAN zone keeps its `log` setting across upgrades.
You can disable logging in LuCI. If you remove the package, fwlive tries to restore the saved setting.
For the conditions that can prevent restoration, see [Uninstall](#uninstall).

**OpenWrt 23.05 or 24.10 (`opkg`)**

```sh
opkg update && opkg install luci-app-fwlive
```

**OpenWrt 25.12.x (`apk`)**

```sh
apk update && apk upgrade luci-app-fwlive
```

If you installed an APK from GitHub Releases, `apk` pins the package identity in `world`.
This pin can prevent `apk upgrade luci-app-fwlive` from selecting the feed version.

**Warning** — Use `apk upgrade --available` only if you must remove a version pin.
The command resets **all installed packages** to versions from your configured repositories.
It can replace packages or install earlier versions throughout the system.

```sh
apk update && apk upgrade --available
```

After the upgrade, refresh the LuCI page.
If the browser still shows the old version, press Ctrl+Shift+R or Cmd+Shift+R.

## Uninstall

**Before you remove the package**, look for a saved WAN logging setting (the baseline).
If you replaced the WAN zone, an old baseline can change logging on the replacement zone.

**What fwlive saves**

**Enable logging** changes the WAN zone in `/etc/config/firewall`, as in **Network → Firewall**.
When you remove the package, fwlive tries to restore the baseline for the original zone.
If you never used **Enable logging**, fwlive has no baseline and leaves the firewall configuration unchanged.
If fwlive cannot save a baseline, it leaves the `log` option unchanged on removal.

| State on the first use of **Enable logging** without a baseline | Baseline and result on removal |
|---|---|
| The filter-log bit (bit 0) is off. | fwlive saves the current `log` value for restoration. |
| The bit is on with other bits, for example `log=3`. | fwlive clears only bit 0 in the saved value. For `log=3`, it saves and restores `2`. |
| Only bit 0 is on (`log=1`). | fwlive records an unset value. On removal, it deletes the `log` option. |

If logging was already on, fwlive calculates the baseline from the current mask.
This value can differ from the original setting. You can enable logging again in **Network → Firewall**.
The tests in `tests/fwlive-logging.test.sh` cover these cases.

**Zone identity and replacement**

The file `/etc/fwlive/wan-log-baseline-v2` contains the zone name and the network and device bindings.
For a named zone, the file also contains the UCI section ID.
An anonymous replacement zone with the same name and bindings can match the saved identity.
A named replacement zone must also have the same UCI section ID.

1. Before you delete and recreate a WAN zone, examine the saved baseline.
2. Move the file to a safe location for manual recovery.
3. After you replace the zone, examine the logging settings in **Network → Firewall**.

If you already replaced the zone, examine the baseline before you remove the package.
If the baseline belongs to the previous zone, move the file to a safe location.
After package removal, examine the logging settings of the replacement zone again.

If fwlive detects a different zone before the write, it leaves UCI unchanged.
If it detects the difference after the commit, it keeps the file for recovery.
UCI can already contain the restored value.

**When a saved file prevents a change**

The WAN zone can differ from the zone in the saved file.
If **Enable logging** must change UCI for that zone, LuCI shows `/etc/fwlive/wan-log-baseline-v2` and leaves logging unchanged.

If fwlive can verify the current WAN, **Disable logging** clears only its filter logging bit.
It keeps the other logging settings and the saved file for the previous zone.

With the native LuCI packages, an interrupted stop needs extra care if the WAN changes again.
If the same WAN is still selected and LuCI offers **Retry Disable**, use it to finish the reload.
If a different WAN is now selected, fwlive refuses to reuse the interrupted stop while the original backup is in place.
Check the current zone and any pending edits in **Network → Firewall**.
Once you confirm that the V2 backup belongs to the original zone, move it to a safe location for manual recovery.
If filter logging is on for the new WAN, request **Disable logging** again.

Do not edit the native worker's temporary record at `/var/run/fwlive/wan-log-reload-intent`.
Even a formatting change can prevent verification.
If someone has already edited the record and verification keeps failing, check the saved firewall settings and pending changes before a planned reboot.
On a standard OpenWrt installation, a reboot clears the temporary record.
Check the current WAN's logging settings again afterwards. Keep the original backup.

Older versions used `/etc/fwlive/wan-log-baseline` for a single `log` value.
After a downgrade, the older package ignores the `-v2` file. You can use that file for manual recovery or with a later version.
If you disable logging or remove the package, fwlive keeps the older file for manual recovery.

The older file prevents automatic restoration, even if the `-v2` file also exists.
It also prevents **Enable logging** from changing UCI. LuCI shows the path of the older file in this case.

1. Examine the saved value and the zone that it belongs to.
2. Move the file that LuCI identifies to a safe location for manual recovery.
3. If logging is still necessary, click **Enable logging** again.

**Package removal**

Run only the command for your OpenWrt release.

```sh
opkg remove luci-app-fwlive    # 23.05 / 24.10
apk del luci-app-fwlive        # 25.12.x
```

**If fwlive cannot restore or verify the baseline**

fwlive keeps the file and writes a `fwlive` notice to the system log if any of these conditions occur.

- The router has no WAN zone.
- fwlive cannot get the logging lock before the change.
- The firewall has pending changes.
- fwlive cannot verify the UCI commit.
- The firewall reload fails.
- fwlive cannot get the lock again after the reload.
- The value after the reload differs from the baseline.

If the reload fails after the UCI commit, the active firewall can still use its previous value.
Even after a successful reload, fwlive must get the lock to verify the result.

1. In the output of `logread`, look for `WAN log baseline restore`.
2. Examine the WAN zone in **Network → Firewall**.
3. If the filter-log bit is still on, disable logging with the control or edit the zone.
