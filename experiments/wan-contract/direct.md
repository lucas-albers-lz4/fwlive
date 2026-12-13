# Direct libuci transaction experiment (#1505)

This host experiment checks one part of the WAN writer. It sets or clears
bit zero in the two-zone named fixture from [the WAN contract](README.md).
It never invokes the shipped helper, reloads a firewall or installs a package.
Keep the shipped shell writer as the sole owner of the live transaction.

## Run the fixture

Use an isolated host with jq, a native UCI CLI and a matching native ucode
build with the fs and uci modules. If the shared libraries are outside the
loader's search path, set `LD_LIBRARY_PATH` to their directory.

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci \
UCODE_BIN=/absolute/path/to/ucode \
UCODE_MODULE_DIR=/absolute/path/to/modules \
experiments/wan-contract/test-direct.sh
```

The native logging-status lane in `scripts/fwlive-test.sh` runs the same
fixture under dash and BusyBox sh using its `FWLIVE_NATIVE_UCI` CLI.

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

## Limits

The separate savedirs isolate writes in this fixture. They do not prove
that a live system can isolate its default staging path. The last check
and package commit are not atomic. The harness controls the order of
operations and assumes one writer owns the scratch directory. It does
not simulate all interleavings or an interrupted process.

This is not a drop-in adapter for `native.sh`. General WAN selection,
anonymous zones, unset masks and deletion, locking and generation tracking,
marker ownership, reload, compensation, removal and package lifecycle
remain separate work. No latency or installed-device claim follows from
this run.
