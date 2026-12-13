# Direct libuci transaction experiment (#1505)

This host experiment checks one part of the WAN writer. It sets or clears
bit zero in the two-zone named fixture from [the WAN contract](README.md).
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
   with no parsed records. Require the named sections `wide` and `local`
   in order, with the fixture's WAN name, network and device. Only decimal
   masks 2 through 7 are supported. Clearing the bit always leaves a
   positive mask in this range.
2. Stage through `cursor.set` and `cursor.save` in a separate, exclusive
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
All 15 cases passed under dash and BusyBox ash with host libuci. These
include repeated requests, prior staging, interleaved foreign edits to
another option or the same mask, a committed device or mask change, and
refusal of unsupported masks, stale writer state and unparsed staging.
Removing the post-stage pending check or the binding and configuration
check separately caused the corresponding interleaving test to fail.

## Lock, reload and restore

The lifecycle suite precreates a private lock file. Both writers use
the same inode, generation counter and six-line V2 marker. The direct
writer tries the lock once by default. It rejects malformed and
legacy state, including on repeated requests. It reserves a generation
for every toggle and every restore with a marker, even when the mask
is unchanged. A later
failure may therefore leave an advanced counter or a saved marker.

Enable saves the mask with bit zero cleared, including when rebuilding
a lost marker on an already-enabled zone. Disable clears only bit zero.
Restore requires the remaining bits to match the saved value. The writer
releases the lock before calling the reload stub. On a failed toggle
reload it can reverse a committed change only after reacquiring the lock
and checking generation, identity, mask, marker and clean staging. This restores
configuration only. A failed removal reload leaves the off mask and marker
for retry. Successful cleanup checks ownership again before unlinking
the matching marker.

The host run passed 12 lifecycle cases, a state-file suite and 15 overlap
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

## Controlled lock retry

The lifecycle suite also runs fourteen lock cases per shell. A caller can
request zero through five retries per acquisition on the same file
description, with one second between attempts. A callback without an
explicit budget requests one retry. This includes taking the lock
again after reload. Selection starts under the acquired lock. Setup
errors and transaction errors never trigger another attempt.

A second open description holds the real lock. The callback verifies
that the committed file, both savedirs, generation and marker are
unchanged before releasing the peer or keeping it locked. The tests
cover timeout and handoff for each action, rollback and cleanup handoff,
an intervening generation change and replacement of the lock inode.
A monotonic lower bound checks that the sleep ran. These tests do not
bound scheduler delay or measure throughput.

Four cases use the shell's full five-retry budget. They hold through
timeout, release before the final Enable attempt, supersede rollback and
hand off restore cleanup. The host and 25.12.5 x86/64 guest both reported
`Resource temporarily unavailable` on lock contention. The fs module
provides error text only. The fixture stops on any other message, so
localization or other libc wording can cause an early refusal. This
remains a portability gate before packaging.

On a disposable OpenWrt 25.12.5 x86/64 Q35 guest, the same four modes
of `test-lock-retry.uc` with argument `5` ran against the private named
fixture. Timeout left mask 2 with zero reloads. Handoff committed 3,
a newer generation prevented rollback of 3, and restore cleanup left 2.
The guest used ucode 2026.01.16~85922056-r2 and stub reloads.

## Limits

The separate savedirs isolate writes in this fixture. They do not prove
that a live system can isolate its default staging path. The last check
and package commit are not atomic. The harness controls the order of
operations and assumes one writer owns the scratch directory. It does
not simulate all interleavings or an interrupted process.

General WAN selection, anonymous zones, unset masks and deletion still
need coverage before this can run the full `native.sh` contract. Real reloads, interrupted writes, package transitions and timing
on an installed device remain unverified for this writer.
