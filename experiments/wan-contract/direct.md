# Direct libuci transaction experiment (#1505)

This host experiment checks one part of the WAN writer. It sets or clears
bit zero in the two-zone fixtures from [the WAN contract](README.md).
The lifecycle suite also sources the shipped helper with private paths and
a stub reload. Neither suite reloads a firewall or installs a package.
Keep the shipped shell writer as the sole owner of the live transaction.

## Run the fixture

Use an isolated host with jq, flock, a native UCI CLI and a matching native ucode
build with the fs and uci modules. If the shared libraries are outside the
loader's search path, set `LD_LIBRARY_PATH` to their directory.

```sh
export FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci \
UCODE_BIN=/absolute/path/to/ucode \
UCODE_MODULE_DIR=/absolute/path/to/modules
experiments/wan-contract/test-direct.sh
experiments/wan-contract/test-lifecycle.sh
```

The native logging-status lane in `scripts/fwlive-test.sh` runs both
fixtures under dash and BusyBox sh using its `FWLIVE_NATIVE_UCI` CLI.

The harness creates a fresh private directory under `/tmp` and deletes it
on exit. Use only this generated fixture. Some libuci builds retain the
default delta search path even with an explicit savedir. The harness
refuses an existing `/tmp/.uci/firewall` or `/var/run/uci/firewall`.
The host must have no concurrent writers to these paths.

## Transaction boundary

1. Load the operator view from private `config`, `overrides` and `delta`
   directories. Refuse pending changes, including non-empty delta files
   with no parsed records. Require either the named sections `wide` and
   `local` or two anonymous zones, in either order. Require exactly one
   WAN and one LAN with the fixture bindings. Accept an
   absent log option or a scalar of one to ten decimal digits. Reject
   lists and malformed effective values. Host libuci discarded a quoted
   empty option on load, so both CLI and cursor saw it as absent.
2. Use `cursor.set` or `cursor.delete`, then `cursor.save` in an exclusive
   `writer` savedir. A second operator cursor can stage its own changes
   without seeing this delta. The callback runs synchronously after save.
3. Open fresh cursors. Check the single expected writer delta in both
   parsed and serialized form. Refuse a pending operator edit or a changed
   configuration, including a new mask or binding. On these refusals,
   revert only the writer's private package delta. Never revert the
   operator view. An unexpected writer delta stops the transaction without
   committing or reverting it.
4. Commit with libuci and verify through another freshly loaded operator
   view. A verification error means the commit may have taken effect.
   A libuci exception or fixture I/O failure stops the harness.

The CLI independently inspects the committed values and pending changes.
All 21 cases passed under dash and BusyBox ash with host libuci. These
include repeated requests, prior staging, interleaved foreign edits to
another option or the same mask, a committed device or mask change, and
refusal of unsupported masks, stale writer state and unparsed staging.
Removing the post-stage pending check or the binding and configuration
check separately caused the corresponding interleaving test to fail.

## Identity across reorders

A new operation can find the WAN after the zones swap positions. The
six-line marker stores `wide` for the named WAN and `-` for the anonymous
one. The two forms cannot use each other's markers. Both shell and ucode
restored a padded mask saved by the other after an anonymous reorder.

Within an operation, the direct writer pins the current section ID,
position and non-log fields. A generated UCI ID can refer to the LAN
after a reorder. Both set and delete tests swap zones with equal masks
after saving a private delta and check the reordered file byte for byte.
During an unlocked reload, a reorder or a changed WAN input policy blocks
compensation. A raced restore retains the marker for a fresh operation.

## Lock, reload and restore

The lifecycle suite precreates a private lock file. Both writers use
the same inode, generation counter and six-line V2 marker. The direct
writer takes one nonblocking lock attempt. It rejects malformed and
legacy state, including on repeated requests. It reserves a generation
for every toggle and every restore with a marker, even when the mask
is unchanged. A later failure may therefore leave an advanced counter or a saved marker.

Enable saves the original off value verbatim. An empty marker field means
the option was absent. Explicit `0` and padded values such as `08` survive
restore and failed-toggle rollback. Rebuilding a lost marker on an enabled
zone clears bit zero to derive its baseline. Disable deletes the option
when clearing the last set bit. An already-off mask keeps its spelling.
A restore retry accepts an equivalent off value, but rollback requires
the exact committed spelling so a later edit from `3` to `003` wins.

Restore requires the remaining bits to match the saved value. The writer
releases the lock before calling the reload stub. On a failed toggle
reload it can reverse a committed change only after reacquiring the lock
and checking generation, identity, mask, marker and clean staging. This restores
configuration only. A failed removal reload leaves the off mask and marker
for retry. Successful cleanup checks ownership again before unlinking
the matching marker.

The host run passed 41 lifecycle cases, a state-file suite and 19 overlap
cases per shell. These include restoring in both directions between shell
and ucode, lock contention and a second client acting while the first
waits at reload. Removing the generation check let the older failed
Enable undo a later Disable and Enable. Removing the restore mask check
allowed restore after an operator edit. Both changes failed the suite.
An additional regression case caught a failed Disable undoing a later
already-off restore. A shell restore can retire the marker without
advancing the generation, so both rollback and successful cleanup check marker
ownership. If the shell already removed the marker during a successful
Disable, the older client reports success with no marker retained.

## Limits

The separate savedirs isolate writes in this fixture. They do not prove
that a live system can isolate its default staging path. The last check
and package commit are not atomic. The harness controls the order of
operations and assumes one writer owns the scratch directory. It does
not simulate all interleavings or an interrupted process.

Mixed layouts, extra sections and general WAN selection need coverage
before this can run the full `native.sh` contract. Lock
retries, real reloads, interrupted writes, package transitions and timing
on an installed device remain unverified for this writer.
