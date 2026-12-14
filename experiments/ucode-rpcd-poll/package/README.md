# Installed poll collector APK experiment

This experiment builds a private APK for OpenWrt 25.12.5 x86/64. The staged
package keeps `PKG_VERSION=0.1.61` and uses lab release `1503`. It installs
the guard as the single `/usr/libexec/rpcd/fwlive` executable. The original
shell owner moves under `/usr/libexec/fwlive-poll-lab`, along with the guarded
collector and serialized reply budget module. The staged directory, companion
and guard use mode `0700`. The two ucode files use `0600`.

The lab stage copies the shipped package before applying four substitutions
to the shell owner: the installed helper directory, the fixed path to the
existing status worker, the authorized current-target `log.read` source
invocation, and the admission call after the same-session grants. The guard
and collector take their validated code from the existing owner-overlay lab,
with only the executable and script paths
substituted. The capture limit, read and publication deadlines, and parent
checks follow those sources. The package copy keeps the stock ACL, stock WAN
writer and package hooks, six method signatures, and stock package
dependencies. The `1503` fixture uses the stock BusyBox `flock` command and the
reviewed dedicated admission helper from #1566. Two package-owned
`0600` files under the private directory supply the lock inodes. The
existing modern same-session grants are checked before admission and
before adaptive state or collection. A missing lock command or open
failure returns `poll_admission_unavailable`. Occupied slots return
`poll_busy`. The owner and its children retain the open descriptor until
exit. The shared rules and resolver pool remains separate.

## Build locally

The helper uses the [official
x86/64 SDK](https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/),
pinned to its container digest. It expects a local cache from the matching
SDK build, whose base, packages and LuCI inputs follow the repository's
`25.12.5` feed locks. It reads the SDK warm-cache volume and the feed/download
cache read-only, compiles in a disposable container with networking disabled,
and creates a new private output directory. It does not import signing keys.

From the root of the repository, with the SDK and caches already staged:

```sh
out=$(mktemp -d /tmp/fwlive-lab-apk.XXXXXX)
experiments/ucode-rpcd-poll/package/build.sh --disposable-qemu \
  "$out/out" /tmp/fwlive-1562-sdk.8dtWbd \
  fwlive-poll-budget-1562_openwrt_sdk_x86_64_25_12_5
(cd "$out/out" && sha256sum -c SHA256SUMS)
```

Use `package.adb.txt` and the checksum to verify the exact version,
architecture, package file modes and artifact before use. The unsigned APK
is for a network-isolated disposable Q35 overlay. Record the original
baseline APK and installed stock ACL, signatures, and `logging_status`
reply before installing the local candidate. Compare them after a stock rpcd
restart, exercise the existing HTTP role fixture, and repeat after returning
to the baseline package.

Stage the regular [poll guest bundle](../README.md#installed-poll-owner-loss-check-1502)
in `/tmp/fw1502` on a fresh guest with the stock 0.1.61-r2 APK installed.
Keep both vetted APKs and `guest-check.sh` on a private fixture volume. From
the bundle directory run:

```sh
sh /path/to/guest-check.sh --disposable-qemu \
  /path/to/luci-app-fwlive-0.1.61-r2.apk \
  /path/to/luci-app-fwlive-0.1.61-r1503.apk
```

The runner installs the candidate, verifies its root-only file modes, runs
the stock HTTP role and reply checks and applies the existing owner-loss
fixture to the installed paths. It verifies the original package again
after downgrade, including hashes, signatures and status. The dedicated and
shared slot comparison stays in the separate admission fixture.

The packaged admission fixture runs from the same upgrade/downgrade
check. It verifies two same-session HTTP polls hold different installed
slots, times the third poll's `poll_busy` reply and checks app-only denial
and adaptive state under load. It releases the ordinary local fixture
hold, checks that the same inodes are available, and retries through the
same session. A second pair exercises cleanup through a stock rpcd stop,
with recovery through a fresh session. The downgrade stops rpcd and checks
that the slots are free before the package-owned lock inodes are removed.
Upgrade
between live admission-enabled releases and low-memory production sizing
remain separate.

### Installed admission observations

The pinned SDK built unsigned `luci-app-fwlive-0.1.61-r1503.apk` with
SHA-256 `47149d07abf9afc1446163ca4bf799a236a3d19718ecbb77c756f068009edcf6`.
Disposable networkless Q35 runs used one CPU and independent 128 MiB and
96 MiB overlays. Each used the stock `0.1.61-r2` baseline and 50-line
polls. Across both memory sizes and the exact 128 MiB replay, the third
HTTP response returned `poll_busy` in 1–2 centiseconds. Both original slot inodes returned and a marker poll through
the original session succeeded. A second pair released both slots within
1 centisecond of ordinary rpcd stop while the original logd remained
paused. Each guest recovered through a fresh session, downgraded to `r2`,
restored the original executable and configuration checks, and powered
down with fixture exit zero. These are observations at the guest clock's
resolution for the controlled fixture.
