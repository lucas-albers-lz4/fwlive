# WAN transaction contract

This lab contract exercises the shipped shell writer with a real native UCI
CLI and private config, override, delta and marker directories. It refuses to
run if the host's default firewall delta exists, because libuci may also read
that location. It never intentionally writes the host firewall. Run:

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh
```

For the separate [direct libuci experiment](direct.md), see its private
fixture requirements and supported masks.

See the [isolated adapter routing experiment](owner-routing.md) for the
preflight and transaction handoff cases.

## Passing transaction cases

The default suite covers 22 cases. Reloads are stubs and uninstall calls
the restore helper directly. The suite uses a deterministic callback to
place edits at specific transaction boundaries.

- Pre-existing staged changes block Enable, Disable and uninstall restore.
  Compare the committed file, staged delta and original marker.
- Stage an unrelated option immediately after each operation stages its
  log bit. Require the helper to remove only its own delta and skip reload.
- Preserve later operator mask bits during Disable. Repeating Enable must
  leave the original marker intact. Repeating restore must reload only once.
- Refuse Enable when the lock is held. Exercise failed reload and rollback
  for both toggles, including newer masks committed during a failed reload.
- After a failed restore reload, keep the marker and allow a successful
  retry without changing the already restored firewall configuration.

## Enable selection regression (#1530)

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh --enable-reorder
```

The same-name replacement keeps the original ordinal but changes both
network and device. The tests move the replacement into place at the first
identity read or immediately before lock acquisition. A third case puts
an already-enabled replacement in that position. All three must refuse
without staging changes, creating a baseline or generation, or reloading.
A fourth case keeps the identity stable and changes only the log mask
during the lock wait. Enable must use the new mask (6 → 7) and restore 6.

On `3459a06` the replacement changed from 4 to 5 while the original WAN
remained at 2. With the correction, all 22 cases passed under dash and
BusyBox ash and on a disposable OpenWrt 25.12.5 Q35 guest with private UCI
paths and stubbed reloads. Small and quoted 32-LAN fixtures used 72 locked
UCI calls each. This measures calls inside the lock only.

## Disable selection regression (#1490)

All three reorder cases run in the default suite and in the native UCI checks
in `scripts/fwlive-test.sh`. To run them in isolation use the following command.

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh --disable-reorder
```

Enable first creates the saved marker and changes WAN from 2 to 3. LAN
starts at 5. The fixture moves LAN to the first anonymous zone after
Disable selects WAN but before the lock is acquired. Both zones have
the filter bit set. The expected result is `wan_zone_identity_changed`,
LAN 5, WAN 3, an unchanged post-reorder configuration, marker and generation,
an empty staging area and no reload.

Two more cases move a replacement WAN into the same ordinal, keeping
the name `wan` but changing the network and device. One edit occurs at
lock acquisition and the other at the first operation identity read after
selection. Disable must refuse both. The default suite also verifies that a named section
`wan` with no explicit name or network can still be disabled.

Using the [documented native UCI build](../../docs/developer/build-and-test.md),
both dash and BusyBox ash reproduced the original failure on repository
snapshot `8687f6f` (helper revision `4bdefe1`, #1489). The old helper
reported success and changed LAN to 4 while WAN stayed at 3.

## Installed APK transitions (#1505)

Use only a disposable single-user OpenWrt 25.12.5 Q35 guest. This test
changes the real WAN log mask, reloads the firewall, restarts rpcd and
installs and removes packages. Discard the overlay after the test, including
on failure. It does not attempt to reverse a partially completed upgrade.

Start with luci-app-fwlive 0.1.61-r1 installed, no saved markers or pending
firewall changes, and the second zone named `wan` with an explicit `log`
mask of 2. Confirm the installed method reports logging off. Copy
`guest-apk.sh` and both trusted APKs into a private `/tmp/fw1505` directory
on the guest. Verify their hashes before running the script. It accepts
unsigned local packages and disables network and repository access.

```sh
cd /tmp/fw1505
sh guest-apk.sh --disposable-qemu
```

The test enables logging through ubus and stages an unrelated UCI edit.
Upgrade to r2, reinstall r2 and downgrade to r1 must preserve the committed
file, staged changes, marker and generation byte for byte. Each transition
checks the APK action, installed version, status worker presence and live
logging status. Only the fixture edit is reverted before removal.
A separate r2 reinstall with no staged changes verifies preservation even
when a pending edit cannot block restoration. The Q35 runs printed
`Reinstalling`. The harness also accepts the [older APK output](../../docs/evidence/issue-389-2026-09-20.md)
`Replacing` when the old and new versions both match the requested revision.

Removal must restore the original firewall UCI export, leave no pending
edits and retire the marker. Four removals cover both revisions restoring
their own baseline and the other revision’s baseline. The last installation
returns to r1 with logging off. This compares configuration, not packet
behavior or full filesystem rollback.

The 2026-12-13 run passed on x86/64 Q35 KVM, two vCPUs, 512 MiB, revision
`r33051-f5dae5ece4`. The r1 artifact came from the v0.1.61 release. The r2
artifact was built from `53598c8` with the 25.12.5 SDK and pinned base,
packages and LuCI feeds.

| APK | SHA-256 |
| --- | --- |
| `luci-app-fwlive-0.1.61-r1.apk` | `8327e67516549c3d2c7a37fa34449010833fe6ec8b383927e0a93e01239a1fa8` |
| `luci-app-fwlive-0.1.61-r2.apk` | `6d7cded16fb01281dcb60153cd4cef18060d88a0d5dbfae561b1188959ce6eb2` |

## Installed opkg transitions (#1505)

Use a separate disposable x86/64 Q35 VM for each release. Stage all
dependencies and local IPKs first, then disconnect external networking
and run from the guest console to prevent fetching from remote feeds. The test
restarts rpcd, invokes real firewall reloads and replaces and removes
packages. Discard the overlay after testing, including on failure.

Start with the corresponding 0.1.61 release installed, the second zone
named `wan` with log mask 2, no saved WAN marker and no pending firewall
edits. In a private guest directory `/tmp/fw1505`, put `guest-opkg.sh`,
the release IPK as `release.ipk` and the local build as `candidate.ipk`.
For 23.05.5 also provide the v0.1.60 IPK as `older.ipk`.
Use trusted artifacts and verify their hashes before installation.
The script checks the installed logging helper digest for each build,
the expected package version and the legacy poll series.

```sh
cd /tmp/fw1505
sh guest-opkg.sh --disposable-qemu
```

On **24.10.8**, opkg identifies the release and candidate as 0.1.61-r1
and 0.1.61-r2. On **23.05.5**, both report 0.1.61. The harness uses 0.1.60
as the older version on that guest and checks the 0.1.61 release to
candidate replacement separately by comparing installed helper digests.

On each guest, upgrade and forced downgrade must preserve the enabled
firewall, saved marker, generation and an unrelated staged edit byte for
byte. Repeat both transitions without pending changes. Remove each
version with the other version’s marker and compare the restored UCI export.

On **both releases**, forced reinstall removes the old package first.
The old hook restores mask 2 and retires the marker. Test this separately
with each package, then enable logging on the candidate and remove it.
The final release installation must report logging off with the original
firewall export and no staged changes. APK reinstall has different
semantics and keeps logging enabled.

Two runs passed per guest on 2026-12-13 with two vCPUs and 512 MiB of RAM
under KVM. The releases were 24.10.8 r29233-443ec4032a and 23.05.5
r24106-10cc5fcd00. Each candidate was built from `19a780f` with the matching
x86-64 SDK and pinned base, packages and LuCI feeds. These checks cover
the existing shell writer. They do not measure forwarding or exercise a
direct libuci replacement.

| OpenWrt | IPK | SHA-256 |
| --- | --- | --- |
| 24.10.8 | v0.1.61 release | `81c85c0ef39b036a6c644b48a0d2b7d0fdcdd037a6df613a4b8582b6b5dbe3d9` |
| 24.10.8 | candidate | `ad612590657a282a78c2b164b22532b83096b3168975ca29b459eef532fec1fe` |
| 23.05.5 | v0.1.60 release | `15c36037bd3f7050d9c2c8aee7bdc0df375ef38a7c085518f9de4a0d228e6354` |
| 23.05.5 | v0.1.61 release | `e143ca3bc3b532e5386d122cbff82163b9c2f1712c4885dea3f679de56787f87` |
| 23.05.5 | candidate | `23496ce266ea9e37d2b576c55d7dea663442e9a60a242ab1d1acf4b8e48264ac` |

## Package removal hook

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh --prerm
```

These six cases run the Makefile’s removal hook in a subshell. The harness
substitutes the already loaded adapter for the installed helper import so
that UCI stays private and reloads remain stubbed. Unlike the action-only
package tests, the restore function reads and commits a real UCI fixture.

Each case first verifies both upgrade guards leave the enabled firewall,
saved marker, generation and pending edits intact. Successful opkg and APK
removal must restore the original UCI export and reload exactly once.
A foreign delta, a new operator mask or a busy lock must leave the marker
and configuration intact and log a failure while allowing removal to finish.
The lock test disables retries. After a failed reload the marker must survive
so a second invocation can finish restoration.

These tests exercise the hook arguments only. The installed APK and
opkg checks above exercise real package dispatch and reloads.

## Overlapping clients during reload (#1505)

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh --concurrent
```

Four cases pause the older process in its reload stub after commit and
unlock. Separate clients use the same private files and real UCI. In the
first two cases they change the mask and change it back before the older
reload fails. The mask now matches the older commit, but the generation
has advanced. The old rollback must preserve the newer decision.

The other two cases enable logging while Disable or uninstall restore is
reloading. The older process must leave the newer marker usable. Compare
the committed firewall, pending changes, generation and marker after the
older process exits, then restore the original mask where still enabled.
These are controlled overlaps, not a sustained load test or a real reload.

## Future adapters

`FWLIVE_WAN_CONTRACT_ADAPTER` may name a shell adapter implementing
`enable_wan_logging`, `disable_wan_logging` and `restore_wan_log_baseline`.
For a future direct writer, repeat the installed tests with that writer.
Respect the isolated UCI and state paths. The race hooks currently intercept
the shell writer's identity read, `uci set` and `flock -n 9` calls. An adapter using direct
libuci will need equivalent hooks at those boundaries. The remaining #1505 checks
include longer lock waits, sustained concurrent load
and lifecycle coverage for a future direct writer.

## Timed lock contention (#1505)

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh --lock-wait
```

Six host cases exercise Enable, Disable and uninstall restore with a
one-second retry budget. The fixture holds a separate open description
of the real lock file. At the first retry it checks the committed file,
UCI delta, marker, generation and reload count, then sleeps one second.
It either retains the lock through timeout or releases it before the
second attempt. A successful retry must commit the expected mask, leave
no staged edits, update the marker appropriately and reload exactly once.

This tests retry behavior with a controlled handoff. It does not measure
latency, run independent clients or exercise package-manager dispatch.

## Direct writer on an OpenWrt guest (#1505)

For the separate test that changes the **running guest firewall**, see
[fw4 reload and failure recovery](guest-fw4.md). The procedure below
uses a stub reload.

Use only a disposable x86/64 Q35 guest running OpenWrt 25.12.5 with
luci-app-fwlive 0.1.61-r1 installed. The test checks the installed shell
helper digest before sourcing it. Require a clean default UCI staging
area, no firewall writers, a private root-owned working directory and
the lab layout (LAN at zone 0 with input ACCEPT, WAN at zone 1 on
networks wan and wan6, no WAN device). The firewall file must fit the
4096-byte fixture limit. Discard the overlay after testing.

Copy `guest-direct.sh`, `direct.uc`, `state.uc`, `lock.uc`, `lifecycle.uc` and
`test-lifecycle.uc` from this directory into `/tmp/fw-direct` in the
guest. Run from the guest console or the lab management connection.

```sh
cd /tmp/fw-direct
sh guest-direct.sh --disposable-qemu
```

On 25.12.5 r33051-f5dae5ece4, ucode 2026.01.16~85922056-r2 and
libuci20250120 2025.12.02~66127cd7-r1, both writers enabled mask 3
from 002 on a private copy of the guest firewall. Each restored the
other's exact six-line marker to the padded mask. The CLI view of every
section matched the expected configuration after each change. A pending
LAN edit survived refusal byte for byte. Simulated reload failure restored
002 and retained its marker. The guest firewall file was unchanged.

The installed helper uses relocated state, a private UCI wrapper and
stubbed backend and reload functions. This exercises the guest runtime
and file formats. It does not install the experimental writer, mutate
live UCI, reload fw4, exercise rpcd or verify package transitions.

## Shipped response comparison

The [installed writer fixture](installed-writer.md) compares the private native
transaction with the packaged shell helper, including failed reloads and a
restore retry.

## Recover a reload interrupted after commit

The [original fixture](https://github.com/lucas-albers-lz4/fwlive/pull/1598)
showed the native transaction could commit an Enable and then lose its
reload. A retry saw the changed mask and returned unchanged without reload.

The transaction now records the selected zone, masks, baseline, and
generation under the existing lock before committing. A retry can apply
the observed configuration after verifying a matching zone and mask.
The retry preserves the committed bytes and keeps the intent after a
reload failure. Successful completion rechecks ownership under the lock
before retiring the intent and any applicable baseline. An abandoned
regular intent temporary can be replaced under the lock. The finished
intent is the source of recovery state.

The networkless 25.12.5 x86/64 Q35 fixture terminates one private writer
after UCI commit during each of Enable, Disable and Restore. A failed
Enable retry preserves the committed mask and marker. Successful retries
run the stub callback and avoid rewriting UCI, including a Restore of
the original `002` spelling. An interrupted Enable or Disable preserves pending CLI edits and a later
operator mask when retried. The stock config hashes match
on exit. The [staged APK fixture](current-apk-applied/README.md) also
verifies recovery with an independent snapshot of private fw4 rules.

To repeat the stub cases, create a read-only fixture volume containing
`guest-interrupted-enable.sh`, `test-lifecycle.uc`, `lifecycle.uc`, `direct.uc`,
`state.uc` and `lock.uc`, with their hashes in `SHA256SUMS`. Boot a
disposable 25.12.5 x86/64 Q35 guest with no network adapter. Mount the
fixture at `/mnt/fixture` and run
`sh ./guest-interrupted-enable.sh --disposable-qemu` from that directory.
Power down and discard the overlay.

These tests cover process interruption after commit in a private UCI
fixture. Recovery from an interrupted UCI write or a power loss, the
production writer paths and the public package lifecycle still require
qualification.

The replay image SHA-256 was `0afc84734a12d71104924f317ea9e8d4bec56a66c53579640ebd16996442a8f3`.
The serial transcript SHA-256 was `2891e656fc9d1a9456dd16b6f815af9e9206057ac9c553abf1ff7240d5e751e3`.

## Recover after saving the private UCI delta

The transaction can reclaim an interrupted change after the private UCI
save and before commit. Under the logging lock it compares the current
generation and zone with the intent, then compares the native parsed
delta and its bytes with the single intended log change. It discards only
the proven private delta. The next operation re-reads committed UCI and
stages a fresh change. Compensation records its own intent before saving.

A networkless 25.12.5 Q35 guest terminated Enable at the saved-delta
barrier. The first attempt committed nothing. Retry discarded its old
stage, committed one change and ran one reload callback. This also
passed for a valid delta longer than 128 bytes. Separate lanes added an
option or a trailing blank line to the private savedir after interruption.
Retry returned `writer_not_empty` and preserved the committed configuration
and the private staged bytes. The guest verified unchanged
stock configuration and powered down. This covers an interruption at a
completed save. Partial libuci writes and public package integration
remain open.

Fixture image SHA-256 `32de9cfd593a600f025faef4d1c3b0277fcd08246057d251c6c6a5bd7e24d9b2`.
Serial transcript SHA-256 `b0a21b924d93ac6aa2c422a50d30c76dd9a7c7a7845773fab61620eb8b0390a2`.

## Installed WAN state paths

The native transaction accepts an explicit state layout. The installed layout
uses the shell's lock and baseline in `/etc/fwlive` and keeps the generation,
reload intent and private UCI changes under `/var/run/fwlive`. It validates
directory and file ownership and compares the opened lock descriptor with
the stable path. The handoff fixture uses a private UCI configuration and
staging directory.

A fresh networkless OpenWrt 25.12.5 Q35 guest ran the installed shell and
native transaction against the same state paths and private UCI. The shell
restored a native baseline, the native path restored the shell's baseline,
and both preserved the original `002` spelling. The same lock inode rejected
native Disable while an independent descriptor held it. The legacy marker
stayed in place, and the stock firewall, network and rpcd config hashes
matched. The reload callback recorded the operation without applying it.

To repeat, copy `guest-state-layout.sh`, `direct.uc`, `lifecycle.uc`,
`state.uc` and `lock.uc` onto a read-only fixture volume with `SHA256SUMS`.
Boot a disposable networkless Q35 guest with the stock app installed and
its WAN state files absent. From `/mnt/fixture` run
`sh ./guest-state-layout.sh --disposable-qemu`. Verify it exits zero, then
power down and discard the writable overlay.

The recorded handoff run predates the move of reload intent to `/var/run`.
Fixture image SHA-256 `fd95683c0f3f59852ed68ba99a947f6208b2d84222704dbdaefcb11cc7368a30`.
Serial transcript SHA-256 `e78e25e2af73a30159352303153db621211f51c850c8643720b042c07a213fab`.

## Installed UCI and applied firewall state

The installed UCI adapter uses the CLI's default configuration and
observer savedir. It confines staging to the native writer's own root-owned
savedir and checks both the native parsed changes and the raw shared delta.
A configured firewall override still requires the shell path.

A networkless 25.12.5 Q35 guest with KVM, one vCPU and 128 MiB
bind-mounted private config, state and delta directories at the installed
paths. Its separate network namespace started with an empty nft ruleset.
The stock `/etc/init.d/firewall reload` applied Enable and removed the log
rule on Restore. A pending CLI edit, a later committed mask and a configured
firewall override each blocked Restore. In each case the fixture checked
the affected files and the applied nft rules and counted reloads. After
clearing those conditions it restored the original `002` mask and kept
the named nft canary. The stock config, pending changes and stateless rules
outside the namespace matched before and after the test.

Build `applied-reader` and `applied-ns` with the commands in the
[staged APK fixture](current-apk-applied/README.md). Stage them read-only
alongside `guest-installed-uci.sh`, `guest-installed-uci-worker.sh`,
`lifecycle.uc`, `direct.uc`, `lock.uc`, `state.uc` and their
`SHA256SUMS`. After boot has finished, run
`sh ./guest-installed-uci.sh --disposable-qemu` under `/mnt/fixture`.
Discard the writable overlay after a clean shutdown.

This exercises the fixed paths and real fw4 in the isolated namespace.
The [installed APK trial](current-apk-lab/README.md#installed-native-writer-apk)
exercises the normal WAN methods and uninstall hook.

The recorded run predates the move of reload intent to `/var/run` and used
Ubuntu GCC `13.3.0-6ubuntu2~24.04.2`. The fixture's
`applied-reader` SHA-256 was `c38bb271c04240fbf04e2a835d3f8f829a35a582ec5499cc2a0b7154409f1fde`
and `applied-ns` was `b5a86d518897c4c22e7d5f8e182b13f2d2714ca627e34d4fb05a1f1d0b9c8449`.
Fixture image SHA-256 `6bf4daf10dace3668dd144980dfff480310c1d9a89bb35291d8629677dc1e002`.
Serial transcript SHA-256 `8fa90fca90cc919525d1b7d2bd607de7df26592788e0528ed0f9dd0b550e6a1d`.

## Recover across a clean reboot

Only an intent from the current generation can authorize reclaiming a
private UCI stage. A newer shell transaction can advance that generation.
The writer preserves an ambiguous stage and its intent. If a retry advanced
the generation and exited before replacing the intent, the writer can verify
that the committed log mask and baseline still match. It then reloads under
a fresh plan. The host lifecycle suite verifies both cases.

On a networkless 25.12.5 Q35 guest with KVM, one vCPU and 96 MiB, the native
worker exited after committing Enable and before reloading. The rule was
absent from nft and the V2 baseline and volatile intent existed. After a
clean shutdown and a second boot of the same overlay, stock fw4 applied
the committed rule. A new boot ID confirmed the restart. The generation,
intent and private staging directory were absent and the baseline survived.
Native Restore recovered `002`, removed the applied log rule and retired
the marker. The guest then restored the initial firewall config and
compared the complete stateless ruleset before powering down again.

Stage `guest-boot-recovery.sh`, `lifecycle.uc`, `direct.uc`, `state.uc`,
`lock.uc` and their `SHA256SUMS` in a read-only fixture mounted at
`/mnt/fixture`. From there, run `sh guest-boot-recovery.sh --disposable-qemu prepare`
after the first boot, power down and keep the overlay. After the second
boot, remount the fixture and run `sh guest-boot-recovery.sh --disposable-qemu check`.
The package's managed downgrade and unexpected power loss still need
separate qualification.

Fixture image SHA-256 `700b5274f852cdaa9942ece82703b436b5a568d6a873fca56ea4753c65169384`.
First boot serial SHA-256 `6167f1429399f224d9e8d52ca795ebf87fa39b46240672cfd583e49ec9024c3a`.
Second boot serial SHA-256 `8aba099e54f630edcc7ff9feeac61e05dbcb3cbb017c2d3331528dddbaefd55e`.
