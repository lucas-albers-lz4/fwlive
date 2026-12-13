# Direct libuci transaction experiment (#1505)

This host experiment checks one part of the WAN writer. It sets or clears
bit zero in the private fixtures from [the WAN contract](README.md).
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
   with no parsed records. Select the first matching zone in configuration
   order, ignoring other section types. Accept an absent log option or a scalar of one to ten decimal digits. Reject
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

## Selection in mixed configurations

The selector follows the shell's first-match rule. It accepts the effective
name `wan` or a space-delimited network token `wan` or `wan6`. A named
section without a name uses its section ID. An omitted network falls back
to the effective name for selection only. The V2 marker keeps the actual
network and device fields, including empty fields and space-joined lists.

The host cases compare the complete effective firewall configuration via
the CLI before Enable, while enabled and after restore. They include
defaults, a rule named `wan`, forwarding, a `wan60` near miss, an implicit
named WAN, mixed named and anonymous zones, scalar and list networks,
and a renamed `wan6` candidate before a later zone named `wan`. The first
candidate needs a unique effective name. An unnamed anonymous candidate
or a duplicate selected name stops the request. The shell returns
`baseline_snapshot_failed` on Enable for those two layouts and the lab
returns `unsupported_fixture`. Both leave the file, staging, marker,
generation and reload count unchanged. If there is no candidate
the lab returns `unsupported_fixture` and the shell reports `no_wan_zone`.

## Identity across reorders

A new operation can find the WAN after the zones swap positions. The
six-line marker stores the named section ID or `-` for an anonymous
zone. The two forms cannot use each other's markers. Both shell and ucode
restored a padded mask saved by the other after an anonymous reorder.

Within an operation, the direct writer pins the current section ID,
position and non-log fields. A generated UCI ID can refer to the LAN
after a reorder. Both set and delete tests swap zones with equal masks
after saving a private delta and check the reordered file byte for byte.
During an unlocked reload, a reorder or a changed WAN input policy blocks
compensation. Even a named WAN moving to a different position blocks
rollback during reload. A new operation can use that same named WAN at
its new position. The same refusal applies when a different zone becomes the first
match without changing the original WAN. A raced restore retains the marker for a fresh operation.

## Lock, reload and restore

The lifecycle suite precreates a private lock file. Both writers use
the same inode, generation counter and six-line V2 marker. The direct
writer tries the lock once by default. It rejects malformed and
legacy state, including on repeated requests. It reserves a generation
for every toggle and every restore with a marker, even when the mask
is unchanged. A later failure may therefore leave an advanced counter or a saved marker.

Enable saves the original off value verbatim. An empty marker field means
the option was absent. Explicit `0` and padded values such as `00` and `08` survive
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

The host run passed 56 lifecycle cases, a state-file suite and 22 overlap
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

The lifecycle suite also runs sixteen additional lock cases per shell. A caller can
request zero through five retries per acquisition on the same file
description, with one second between attempts. A callback without an
explicit budget requests one retry. This includes taking the lock
again after reload. Selection starts under the acquired lock. Setup
errors and transaction errors never trigger another attempt.

A second open description holds the real lock. The callback verifies
that the committed file, both savedirs, generation and marker are
unchanged. Handoff releases the peer before the sleep. Timeout keeps
it locked through the second attempt, including when rollback or marker
cleanup needs to reacquire it. Both late timeouts preserve the marker
for a subsequent successful restore. The tests
cover timeout and handoff for each action, rollback and cleanup handoff,
an intervening generation change and replacement of the lock inode.
A monotonic lower bound checks that the sleep ran. These tests do not
bound scheduler delay or measure throughput.

Four cases use the shell's full five-retry budget. They hold through
timeout, release before the final Enable attempt, supersede rollback and
hand off restore cleanup. The fs module reports localized error text. When
a lock fails with retries remaining, the writer saves that error before
doing any further file operations. It takes a lock on an unlinked
temporary file in the private directory and opens a second description
through `/proc/self/fd`. The second description must fail while the
first holds the lock and succeed after release. Only a match with this
locally observed error allows a retry. A successful first attempt and a
zero retry budget skip the probe.

An unavailable temporary file or procfs path stops retries. This is
still a text comparison. Distinct errors with identical messages could
cause an extra bounded wait. Only a successful lock on the original
descriptor followed by its identity check can run the transaction.
The state tests simulate different error wording and stop on a changed
error during retry.

### Repeat the lock checks on OpenWrt

Use a disposable Q35 x86/64 overlay with no concurrent firewall writers,
pending firewall changes or runtime override. Copy `guest-lock.sh`,
`lock.uc`, `state.uc`, `test-state.uc`, `direct.uc`, `lifecycle.uc`,
`test-lifecycle.uc` and `test-lock-retry.uc` into a fresh root-owned
mode 0700 directory at `/tmp/fw-probe`. Run as root inside the guest
and discard the overlay after the test.

```sh
cd /tmp/fw-probe
sh guest-lock.sh --disposable-qemu
```

| OpenWrt | Guest ucode | State suite and four five-retry cases |
| --- | --- | --- |
| 23.05.5 | 2024-07-11-1a8a0bcf-3 | Passed |
| 24.10.8 | 2025.07.18~3f64c808-r1 | Passed |
| 25.12.5 | 2026.01.16~85922056-r2 | Passed |

The state suite ran under a 16-descriptor limit and repeated the probe
32 times. The transaction cases used private named fixtures and stubbed
reloads. Timeout left mask 2 with zero reloads. Handoff committed 3,
a newer generation prevented rollback of 3, and restore cleanup left 2.
The live guest configuration remained byte-identical. These runs cover
three builds. Alternate message wording was simulated in the state tests.

## Limits

The separate savedirs isolate writes in this fixture. They do not prove
that a live system can isolate its default staging path. The last check
and package commit are not atomic. The harness controls the order of
operations and assumes one writer owns the scratch directory. It does
not simulate all interleavings or an interrupted process.

The host fixture limits the firewall file to 4096 bytes and refuses
multiline binding fields. It does not reproduce the shell's fallback
scan for unusual CLI output or prove parity on arbitrary files.
The [separate guest test](guest-fw4.md) checks real reloads outside the
writer. Interrupted writes, package transitions and installed method
timing remain unverified for this writer.
