# Private WAN integration trial (#1716, #1727)

**Keep this package in the lab.** See the [integration review](promotion-review.md)
for the current retry behavior, timing and packaging decisions.

**Original control.** In this private build, removing the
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

## Bounded recovery trial

Use `--recovery` in place of `--forecast` when preparing the private pair.
Pass `--budget recovery` to the installed runner, then repeat with a new
result directory and `--reorder-recovery`. The two offline SDKs produced
the same 82,339-byte app, 43 bytes above the forecast build.
SHA-256 `30f8cf88d4f9869b6a376f83eb56d60a742b445a01cbec80971e12cd9358fb24`.

| Operation | Combined base and staged input | Forecast for commit and compensation |
| --- | ---: | ---: |
| Enable | 256 KiB | 256 KiB |
| Disable | 512 KiB | 512 KiB |
| Status | 512 KiB | Read only |

Status needs the extra room because the toolbar returns before rendering
Disable on `wan_status_unavailable`. The old limit hid the control even
when the writer had capacity. No new RPC fields or privileges are required.
The first recovery build still offered Enable after recovery left a file
above 256 KiB. See the updated trial below.

The host comparison used the same 277,552-byte file and recovery records
left by the original failed Disable. Status found the active zone and
explicit Disable restored the mask. The compact Enable that produced
the problem still refused. Separate tests checked both sides of the
512 KiB input and normalized output boundaries. An operator edit after
prediction survived with the existing baseline intact for retry.

The installed test retains a large padding option through commit and
rollback. At exactly 512 KiB a staged edit exceeds the combined budget
and remains intact. After unstaging, a forced reload failure leaves the
enabled mask, baseline and retry intent. A successful Disable retry
restores the applied rules.

An input one byte over the ceiling still
requires separate recovery. Package removal restored the comment-padded
fixture. The worker also refuses a smaller input before changing recovery
state if the normalized output exceeds the limit.

The interruption test uses comment padding instead. It starts Disable
at 512 KiB and interrupts the owner after commit but before the service
lock. The commit drops the comment, so the second owner and opposite
action operate on a small file. The test checks reverse release order
and staged and committed operator edits. It does not demonstrate that
Enable can supersede a Disable while the file remains above 256 KiB.

### Recovery cost observations

One run on each guest with the same 50 ms sampler as above. Elapsed
times include the service call. Memory is the lowest guest-wide
MemAvailable sample during the successful retry.

| Guest | Status at limit (ms) | Failed Disable (ms) | Retry (ms) | Available (KiB) | Retry samples |
| --- | ---: | ---: | ---: | ---: | ---: |
| x86-64 KVM 128 MiB | 10 | 110 | 130 | 35,148 | 3 |
| ARM64 emulated 512 MiB | 530 | 2,420 | 3,100 | 423,608 | 59 |

Neither run establishes a worst case. The padding option consumes
bytes with limited structural complexity. Configurations with many
small sections can have different allocation and parsing costs.

## Recovery controls and serializer checks

The `--recovery` build at 895fd05 retained both byte limits. The status
worker adds `wan_enable_size_limit` to the existing blockers array if
it finds an inactive WAN zone and the combined input exceeds 256 KiB.
The toolbar and empty state then explain the size limit and link to
firewall settings. An active WAN zone still exposes Disable through
512 KiB. Beyond that, status remains unavailable. The write forecast
remains authoritative because normalization can expand a small input.

Both SDKs produced the same 82,521-byte private app.
SHA-256 `e837a16003f2c5e177902dd1fb50afd67b624dead1876a249002ec0a2da1ac23`.
Run the host integration test and installed recovery comparison above.
That host test fed seven actual worker replies into the view harness,
including staged changes exactly at and just above the Enable limit.

In Chromium at 1,366 and 390 pixels, the installed x86-64 guest offered
Disable on an active file above 256 KiB. Clicking it made one write and
one status refresh. The file stayed above the Enable limit. The notice
appeared and the toolbar no longer offered a toggle. The earlier
uci/get denial during page setup was still present.

### Stock serializer matrix

Use an unpacked stock x86-64 image for each pinned release with the
same QEMU prerequisites as the owner tests. Each run creates a fresh
networkless overlay. Supply a new result directory for each run.

```sh
for version in 23.05.5 24.10.8 25.12.5; do
    /usr/bin/python3 -B experiments/wan-contract/dispatcher/test-serializer.py \
        "$version" "$images/openwrt-x86-64-$version.img" "$scratch/serializer-$version"
done
```

The same forecast module ran against the stock ucode UCI binding on
all three images. Each guest used a temporary configuration directory
and compared the forecast with the larger of the actual commit and
rollback lengths. The five transitions covered setting, adding, deleting
and restoring a zero-padded mask. Each matched one byte below, at and
one byte above its target limit, for 45 boundary comparisons in total.

Fixtures include anonymous and named sections, an empty option, lists,
apostrophes and UTF-8. This checks the serializer on those releases.
The full private installation trial targets 25.12.5 only.

### How many rules fit?

The limits count bytes of configuration, including unrelated settings.
A host libuci export with one named WAN zone (56 bytes) gave these
examples. Counts are the first rule count **over** the stated limit.
The rules are repeated examples with fixed-width names where applicable.

| Example rule | Bytes per rule | Over 256 KiB | Over 512 KiB |
| --- | ---: | ---: | ---: |
| WAN source and DROP target | 53 | 4,946 | 9,892 |
| Same with TCP | 73 | 3,591 | 7,182 |
| Named TCP rule with LAN destination and port 443 | 143 | 1,833 | 3,666 |
| Same with IPv4, three source networks and logging | 270 | 971 | 1,942 |

These figures describe UCI file sizes. The number of rules emitted by
fw4 can differ, and large lists can consume the budget in fewer sections.
