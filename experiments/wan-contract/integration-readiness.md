# Private WAN integration trial (#1716, #1727)

**Keep this package in the lab.** In this private build, removing the
fallback while retaining the 256 KiB limit can prevent Disable after Enable.
The shipped fallback can still disable in the earlier comparison.
The separate host prediction experiment is excluded from both SDK builds.

## Reproduce

Use the [bounded pair prerequisites](owner-readiness.md#reproduce-the-installed-test).
Start with the clean local export at 18953c9, the host UCI environment
and the LuCI scanner. The assembly script works on an unpacked copy.

```sh
d=experiments/wan-contract/dispatcher
python3 -B "$d/test-integration.py" "$scratch/native"
python3 -B "$d/prepare-native-pair.py" --integration "$scratch/native" "$scratch/integration"
node "$d/test-wait-notice.cjs" "$scratch/integration"
```

The integration switch uses one live owner per action and keeps explicit
Disable for empty binding elements. It retains the original 256 KiB
combined input limit for both actions and status. The existing
`--bounded` comparison still allows 512 KiB for Disable and status.
The two layouts use identical independent v2 recovery.

## Host results

The 3,800-rule fixture grew from 262,144 bytes to 277,552 after Enable.
Status reported unavailable and Disable refused in the integration copy.
The configuration and baseline survived refusal. Removal with the worker
and volatile state absent restored the original mask. The split limits
allowed an explicit Disable on this file. Neither example establishes a
universal upper bound for libuci expansion.

The test separately injects a size prediction into a disposable copy
before the generation change, new baseline and intent publication.
It counts the normalized output for the selected mask and reserves space
for a longer rollback value. It runs only on a changing Enable. This
temporary probe records its count in the private namespace. A staged
operator edit stops the request before the probe runs.

The reference uses libuci export without generated section names or the
package header. We checked named and anonymous sections, list values,
apostrophes and UTF-8. With an existing mask, no mask or a zero-padded
mask, the predicted boundary was tested at 262,143, 262,144 and 262,145
bytes. At the larger size the probe refused before writing new recovery
state or launching a reload. At the two smaller sizes we verified Disable
or compensation after a failed reload.

The format calculation depends on libuci. A fresh cursor and a later
external edit can invalidate a prediction. Existing oversized inputs also
need a recovery path. Keep the check experimental until #1727 covers
those cases, preservation of prior evidence and constrained guest costs.

## Browser and package checks

The browser shows a neutral status message after eight seconds without
a toggle reply. This threshold lets the user see feedback before the
30-second rpcd timeout. It measures the client's wait. It cannot tell
whether a worker still runs. The timer ends when the write settles and
never retries the request. A refusal allows for an earlier pending change.

The host test drives the assembled view with a fake timer. It covers
fast, delayed, lost and refused replies plus disposal during a wait.
The private browser lab delayed the worker reply by ten seconds after the
operation or discarded the reply after the operation. These are separate
controls. The Playwright run checks one toggle and one status read per
action, one waiting message and no success styling during the wait.

Both offline 25.12.5 SDKs produced the same 81,574-byte app APK.
SHA-256 `fbdbe88531fb7fdcaef63916fb50b009dbed360ca26464c7e34b70146c582f08`.
Use the [guest runner](owner-readiness.md#reproduce-the-installed-test)
with the new app and index pins and `--reorder`. Both guests passed in both action orders. Chromium passed 12 cases
on x86-64 at 1,366 and 390 pixels. The lab logs an
existing uci/get access denial during page setup. The same error appeared
on the earlier bounded package. No permissions were added.
