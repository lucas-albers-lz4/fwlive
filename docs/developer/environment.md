# Development environment

Use a **Linux x86_64** host to cross-compile the package for OpenWrt.
Use QEMU to validate the package. Select x86 KVM for fast tests or
armsr for production validation.

## Supported development host

The project supports only **Linux x86_64** for development, builds and
tests. Use Debian, Ubuntu, Mint or an equivalent distribution. This
requirement applies to `./scripts/fwlive-test.sh`, SDK tools, QEMU lab
scripts and local validation that reproduces CI.

The host tests need GNU utilities and Bash 4 or later. Examples include
`stat -c`, `xargs -0 -r` and `mapfile`. The packages below supply these
tools on Debian and related distributions.

You can use macOS to edit files or read documentation. The project does
not support the host tests, Docker SDK helpers or QEMU lab scripts on macOS.

## Roles

| Role | Architecture | Notes |
|------|--------------|-------|
| **Build / test host** | Linux **x86_64** only | The official SDKs use `Linux-x86_64` archives. The host scripts use GNU/Linux. |
| **Package output** | `aarch64_generic`, `x86_64` | Under `out/<arch>/<version-label>/fwlive/` (`sdk_matrix_version_label`, e.g. `24.10.8` or `snapshot`) |
| **Lab guests** | x86_64 KVM, armsr/armv8 TCG | x86 for daily UI work and armsr for production approval |
| **macOS** | — | Editing / docs only — **unsupported** for build, test, or QEMU lab |

## Host packages (Debian / Ubuntu / Mint)

Install Docker Engine (`docker.io`) and Compose v2 on the development
host. The host scripts use `docker compose`. Select the command for your
distribution.

GitHub Actions uses the packages in the `ubuntu-latest` image. The
OpenWrt SDK containers use separate Debian-based images.

| Distribution | Compose v2 (`docker compose` plugin) |
|--------|----------------------------------------|
| Ubuntu, Mint | `docker-compose-v2` |
| Debian (for example, trixie) | `docker-compose` |

```sh
# Ubuntu / Mint
sudo apt install build-essential libncurses-dev gawk docker.io docker-compose-v2 \
  qemu-system-x86 qemu-system-arm curl git nodejs iproute2 busybox binutils tar xz-utils pipx
```

```sh
# Debian (trixie and similar)
sudo apt install build-essential libncurses-dev gawk docker.io docker-compose \
  qemu-system-x86 qemu-system-arm curl git nodejs iproute2 busybox binutils tar xz-utils pipx
```

Use Node.js 22.9.0 or later for `npm ci` and the host tests. If your
distribution supplies an earlier version, install a newer version.

The host suite also needs Ruff (`ruff`).

1. Run `pipx install ruff`.
2. Run `pipx ensurepath`.
3. Before the tests, start a new shell or update `PATH`.

## Minimal loop (x86 lab — ~5 commands)

```sh
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
RELEASE=24.10.8 ./scripts/download-openwrt-x86-64.sh
sudo OWRT_IMG=lab/images/openwrt-x86-64-24.10.8.img ./scripts/qemu-lab-prepare-image.sh
OWRT_RELEASE=24.10.8 ./scripts/run-openwrt-x86-qemu.sh
```

Keep QEMU open. After the guest starts, use a second terminal on the host
for the remaining commands.

```sh
./scripts/qemu-install-fwlive.sh
```

- For LuCI, open http://localhost:8080/cgi-bin/luci/admin/status/fwlive in the browser.
- For SSH access, use `ssh -p 2222 root@localhost`.

## Production-shaped loop (armsr 24.10)

```sh
./scripts/docker-sdk.sh build --target armsr-armv8 --version 24.10
RELEASE=24.10.8 ./scripts/download-openwrt-armsr-armv8.sh
sudo OWRT_IMG=lab/images/openwrt-armsr-armv8-24.10.8.img ./scripts/qemu-lab-prepare-image.sh
OWRT_RELEASE=24.10.8 ./scripts/run-openwrt-armsr-armv8-qemu.sh
```

Keep QEMU open. After the guest starts, use a second terminal on the host
for the remaining commands.

```sh
./scripts/qemu-install-fwlive.sh
./scripts/qemu-smoke-fwlive.sh
```

## OpenWrt versions

| Key | Lab release | Package manager |
|-----|----------|-------------|
| 23.05 | 23.05.5 | opkg / `.ipk` |
| 24.10 | 24.10.8 | opkg / `.ipk` |
| 25.12 | 25.12.5 | apk |
| snapshot | snapshot | apk (build only, no QEMU smoke test) |

Refer to the [SDK build matrix](../sdk-build-matrix.md).

## Theme tint matrix (lab overlay)

Bootstrap and Material must show the row tint and alternating row colors
(issues #14 and #15). This lab test can install `luci-theme-material`
on the guest with `opkg` or `apk`. The smoke test for the published feed
does not include this lab test.

Use a running QEMU guest and a host with Node.js and Playwright.
The first command installs `luci-app-fwlive` on the guest.

```sh
./scripts/qemu-install-fwlive.sh
./scripts/qemu-theme-tint-smoke.sh
```

To change the connection settings, set `OPENWRT_SSH_PORT`,
`OWRT_HOSTFWD_HTTP` or `FWLIVE_URL`.

The test examines the CSS in `css.js` on the guest.

| Feature | Expected values |
| --- | --- |
| Classic tint | Scoped `--fwlive-pass-color` and Material `var(--success-color, …)` |
| Accessible tint | Fixed teal (`#0d9488`) and orange (`#c2410c`) values and the corresponding RGBA bases |
| Alternating rows | `--fwlive-bg-medium` and `var(--white-color-low, …)` |

For both themes, the test compares row backgrounds. With **Row tint**
off, adjacent rows must have different backgrounds. The **Classic** and
**Accessible** modes must each change the background of a non-alternate
row for pass or deny events.

Without a guest, `./scripts/fwlive-test.sh` runs the CSS hardening tests
and unit tests for the tint helpers.

## Live View UI reliability (lab overlay)

Use these commands for the Playwright tests on a QEMU guest (#71).

```sh
./scripts/qemu-install-fwlive.sh
./scripts/qemu-ui-reliability-smoke.sh
```

To change the connection settings, set `OPENWRT_SSH_PORT`,
`OWRT_HOSTFWD_HTTP` or `FWLIVE_URL`.

| Test | Expected result |
| --- | --- |
| Abort `fwlive.poll`. | The UI shows **Connection lost**. The message clears after the route works again. |
| Change the **Show hostnames** checkbox rapidly. | The table keeps its rows. No `pageerror` occurs. |
| Pause the display. Then resume the display. | The table continues to work. The **Connection lost** message does not stay on the screen. |
| Type rapidly in the filter search field. | The delay between input and filtering limits changes to `tbody`. |
| Select an action. | The table updates promptly. |
| Leave Live View. Then open it again. | Poll requests stop when you leave. The poll rate stays under control when you return. |

## Device edge cases (#72)

These optional lab checks do not block a release. Host unit tests cover
most of these cases.

### Reload failure revert (#64)

The script forces `/etc/init.d/firewall reload` to fail. It makes sure that
the WAN log configuration in UCI rolls back with `firewall_reload_failed`.

```sh
./scripts/qemu-reload-revert-smoke.sh
```

### Space-separated logread times (#66)

In CI, `tests/fwlive-parser-sync.test.js` and `tests/fwlive-parser-filter.test.js`
cover parsing and synchronization for `YYYY-MM-DD HH:MM:SS`.
Lab guests usually supply classic syslog timestamps (`Fri Jul 31 …`) or
Unix `time` values through ubus. They cannot reliably supply a sample
with the space separator. Record the unit test coverage. Mark the lab
check as **not applicable**.

### LuCI i18n spot-check (#46)

The test in `tests/fwlive-i18n.test.js` makes sure that the PO files are
complete. For the device UI check, the script uses the guest package
manager for `luci-i18n-base-*`. It reinstalls `luci-i18n-fwlive-*` from
`out/`.

```sh
./scripts/qemu-i18n-spotcheck.sh
```

The build puts translations in separate packages such as
`luci-i18n-fwlive-de`. The `luci-app-fwlive` package excludes them.
Use the `luci.mk` language codes for PO directories. Examples include
`de`, `ru` and `zh_Hans`. The `zh_Hans` directory maps to the `zh-cn`
package suffix.

## Next

- [Build & test](build-and-test.md)
- [QEMU lab details](qemu-lab.md)
