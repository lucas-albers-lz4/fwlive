# WAN transaction contract

This lab contract exercises the shipped shell writer with a real native UCI
CLI and private config, override, delta and marker directories. It refuses to
run if the host's default firewall delta exists, because libuci may also read
that location. It never intentionally writes the host firewall. Run:

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh
```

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

These tests exercise the hook arguments only. Package-manager dispatch,
real reloads and version transitions still need disposable guests.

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
Respect the isolated UCI and state paths. The race hooks currently intercept
the shell writer's identity read, `uci set` and `flock -n 9` calls. An adapter using direct
libuci will need equivalent hooks at those boundaries. Longer lock waits,
stress under independent clients and actual package installation, upgrade,
downgrade and removal remain open under #1505.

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
