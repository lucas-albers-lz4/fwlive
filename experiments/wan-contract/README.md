# WAN transaction contract

This lab contract exercises the shipped shell writer with a real native UCI
CLI and private config, override, delta and marker directories. It refuses to
run if the host's default firewall delta exists, because libuci may also read
that location. It never intentionally writes the host firewall. Run:

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh
```

## Passing transaction cases

The default suite covers 14 cases. Reloads are stubs and uninstall calls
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

## Disable selection regression (#1490)

Run this acceptance check separately from the passing baseline. It exits
nonzero on the shipped helper in repository snapshot `8687f6f`. The last
change to `fwlive-logging.sh` was `4bdefe1` (#1489). Both commits contain
the same helper blob (`4b1b01f82e23d3e2ebf6e5d6d836e525c7d4cd5a`).
Keep that failure visible until the writer is corrected, then include this
case in the passing suite.

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh --disable-reorder
```

Enable first creates the saved marker and changes WAN from 2 to 3. LAN
starts at 5. The fixture moves LAN to the first anonymous zone after
Disable selects WAN but before the lock is acquired. Both zones have
the filter bit set. The expected result is `wan_zone_identity_changed`,
LAN 5, WAN 3, an unchanged post-reorder configuration, marker and generation,
an empty staging area and no reload. The current helper reports success
and changes LAN to 4 while WAN stays at 3.

The host tests use the [documented native UCI build](../../docs/developer/build-and-test.md).
Both dash and BusyBox ash reproduced the failure. A test-only adapter
that refused after the preamble passed the check for unchanged state.
That control only validates the test. The production correction is separate.

## Future adapters

`FWLIVE_WAN_CONTRACT_ADAPTER` may name a shell adapter implementing
`enable_wan_logging`, `disable_wan_logging` and `restore_wan_log_baseline`.
Respect the isolated UCI and state paths. The race hooks currently intercept
the shell writer's `uci set` and `flock -n 9` calls. An adapter using direct
libuci will need equivalent hooks at those boundaries. Timed lock waits,
stress under independent clients and actual package installation, upgrade,
downgrade and removal remain open under #1505.
