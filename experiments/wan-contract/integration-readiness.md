# Private WAN integration trial (#1716, #1727)

**Keep this package in the lab.** In this private build, removing the
fallback while retaining the 256 KiB limit can prevent Disable after Enable.
The shipped fallback can still disable in the earlier comparison.
The optional `--forecast` build checks the expected commit and rollback
sizes before Enable. The original `--integration` build serves as the control.

## Reproduce

Use the [bounded pair prerequisites](owner-readiness.md#reproduce-the-installed-test).
Start with the clean local export at 18953c9, the host UCI environment
and the LuCI scanner. The assembly script works on an unpacked copy.

```sh
d=experiments/wan-contract/dispatcher
python3 -B "$d/test-integration.py" "$scratch/native"
python3 -B "$d/prepare-native-pair.py" --integration "$scratch/native" "$scratch/integration"
python3 -B "$d/prepare-native-pair.py" --forecast "$scratch/native" "$scratch/forecast"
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

The host test also inserts a comment into the firewall file immediately
after prediction and separately after intent publication. Both calls
return `firewall_commit_raced` and preserve the edit. The early case
creates no records. The late case keeps the generation, baseline and
intent. A Disable retry retires the baseline and intent with the edit intact.

The forecast compares the original bytes after counting and again when
opening the writer. The existing final comparison remains in place.
This cannot exclude an external edit after the last comparison. Changes
in libuci formatting also require rechecking these boundaries.

## Original browser and package checks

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

## Installed forecast comparison

Build the two variants separately with the same offline SDKs and record
the private index key and APK digests as in the guest instructions above.
Run `test-owner-guest.py` with a fresh result directory for each pair.
Use `--budget control` with `--integration` and `--budget forecast` with
`--forecast`. Each mode requires its own evidence in the serial log.
Repeat `--reorder` separately with the forecast package.

The two forecast app builds matched at 82,296 bytes, up 722 bytes.
SHA-256 `53c7e29c371c1ae27a96da26ead376ac4a0231d08c1cbbabddc0a1b7c5e4d71c`.
The count file and operator edit hooks exist only in the host test.
Reordered interruptions passed on both forecast guests.

The exact fixture uses 1,200 inert sections, a list with UTF-8 and an
apostrophe, and retained padding sized by the guest serializer. The
stock and exact fixtures check Enable, status, applied rules and Disable.
The forecast cases additionally check the following outcomes.

* A failed reload restores `0002` at exactly 262,144 bytes. A staged edit
  takes precedence over size refusal. After unstaging, a one-byte excess
  refuses Enable and preserves the firewall, generation, intent and v2
  baseline byte for byte. Returning to the limit lets Disable retire
  the records without another mask change.
* A missing log option needs 16 bytes. With 15 bytes free, Enable refuses
  without publishing new records. With 16 bytes free, it succeeds and
  Disable removes the option.
* A previously enabled file padded beyond the input limit still refuses
  explicit Disable in both packages. Independent removal restores the
  original configuration and applied rules on this fixture.

### Cost observations

One paired run per guest, one vCPU each. Times are elapsed milliseconds
around ubus including service reload for Enable, with 10 ms resolution.
The table reports the lowest guest-wide MemAvailable sample during
the exact Enable. The sampler sleeps 50 ms between reads. Only three
samples landed in each exact x86 call, so transient peaks can be missed.

| Guest | Package | Stock Enable (ms) | Exact Enable (ms) | Exact Disable (ms) | Available (KiB) |
| --- | --- | ---: | ---: | ---: | ---: |
| x86-64 KVM 128 MiB | control | 80 | 110 | 120 | 36,496 |
| x86-64 KVM 128 MiB | forecast | 60 | 130 | 120 | 36,984 |
| ARM64 emulated 512 MiB | control | 2,630 | 2,560 | 2,530 | 427,040 |
| ARM64 emulated 512 MiB | forecast | 2,440 | 2,780 | 2,570 | 426,792 |

Exact Enable took longer with prediction in this run. The stock times
moved the other way. Concurrent guests, emulation and a single pair
limit what we can infer about overhead or physical router performance.

Keep prediction as the preferred experiment for new Enable requests.
It leaves the input cap intact. Before promotion, decide how to handle
already oversized files on explicit Disable and check serializer parity
on each supported libuci version. Removal is a separate recovery test.
