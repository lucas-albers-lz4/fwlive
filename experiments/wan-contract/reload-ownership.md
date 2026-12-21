# Who finishes a slow WAN change? (#1716, #1721)

**Keep simplified C1 for shipping.** If the smaller backend advances,
keep one separate transaction owner for each explicit write. Retain the
independent v2 restore path. Reject the in-process writer and the extra
lock across reload. Neither can compensate for a failed reload after
rpcd loses the dispatcher. These are private experiments on #1711.

The [production readiness evaluation](owner-readiness.md) supersedes
the original reply size and admission decisions below. Earlier results
refer to the specified private builds.

## Why ownership matters

On OpenWrt 25.12.5 x86-64 with 128 MiB, one vCPU and a 30-second rpcd
timeout, a 55-second ubus client reported no response after about 30
seconds. In a disposable guest we delayed the real firewall reload by
36 seconds. In a separate run a replacement init script waited 38 seconds
and exited 17 without applying anything. We tested both directions,
initially with no competing request. We checked committed UCI separately
from the count of WAN forward reject logging rules in nft.

| After the first request timed out | Late success | Late failure |
| --- | --- | --- |
| Simplified C1 | Intent cleared | Compensated |
| In-process [study](recovery-study.md) | Intent remained | Saved mask 3 with logging off after Enable, 2 with logging on after Disable |
| In-process plus an outer lock | Not measured here | Same divergence |
| Separate ucode worker with explicit stop support | Intent cleared | Compensated |

Compensation advanced the generation and restored mask 2 with zero log
rules after failed Enable or 3 with one rule after failed Disable. It
retained the marker and intent. Explicit retry recovered in both directions.
A timeout alone cannot tell the caller which result occurred. Do not
automatically replay the write or infer application from logging_status.

The host interruption test forces exit immediately after reload, before
finish. Success and failure leave byte-identical files in the fixture.
An explicit same or opposite request can recover once pending edits are
cleared. Inferring the outcome from the marker, intent and generation
alone would be unsafe.

## Overlapping requests

For each of simplified C1, the direct study and the separate worker with
explicit stop support, run all four ordered pairs of Enable and Disable.
Start the second after the first client times out but before releasing
the first reload. Test both late success and injected failure at two gates.

* Hold before invoking the saved init script. Check rejection with an
  unrelated staged edit, clear the edit and issue the second action.
* Hold the first rendered nft batch at the nft invocation while fw4 owns
  its lock. Wait for the second generation and committed target. Verify
  that the second batch has not run, then apply or discard the first batch.

All 48 sequences settled at the second target with matching live rules
and recovery state. A transient older ruleset is still possible. This
does not establish a limit on concurrent callers or the cost of redundant
reloads. Keep #1721 open.

In eight more sequences we held the stock fw4 lock externally. The
direct writer allowed a second request to queue. Adding a nonblocking
outer lock rejected the second request without mutation. The firewall,
fw4 and flock processes inherited the descriptor beyond the timeout.
A background sleep from a successful hook kept the lock for another
12 seconds and blocked a legitimate stop. Lock availability cannot
establish reload success.

## Private implementation and checks

Use the [same pinned prerequisites](recovery-study.md#host-reproduction)
and an unpacked private simplified pair. Both output directories must
be new. The default assembler and the earlier --study remain available.

```sh
d=experiments/wan-contract/dispatcher
python3 -B "$d/test-wave3.py"
python3 -B "$d/test-recovery.py" --study
python3 -B "$d/test-reload-interruption.py"
python3 -B "$d/test-owner-pipe.py"
python3 -B "$d/prepare-native-pair.py" --owner "$pair" "$scratch/owner"
python3 -B "$d/prepare-native-pair.py" --stop "$pair" "$scratch/stop"
```

The worker uses the same transaction and finishes before printing its
reply. The dispatcher selects one of two literal commands after request
validation. No request text enters a shell command. A changed host
transaction now has five successful execs instead of three. Missing
modules detected before invocation report unavailable. At 49e1700 the reader checked
exit status, a 4 KiB frame bound and one terminal tab. Lost, truncated,
malformed, duplicate, oversized or nonzero replies in the tests yield
unknown outcome without a second transaction. If the optional list of zone names would overflow a preflight refusal,
omit the list and retain the refusal. With 250 non-WAN zones both actions
still report no_wan_zone and changed false without reloading. A required
field cannot be dropped this way. With a 4,096-character section ID
the worker changed the setting once and the parent reported an unknown
outcome. Account for that limitation before considering production.

The worker and its modules
are trusted package files. There is no new deadline or process-tree
supervision. Killing the worker itself can still interrupt cleanup.
A wedged hook can tie up workers. Resolve lifetime and concurrency limits
before promotion.

The --stop variant allows empty network or device list elements **only
for explicit Disable**. It retains typed identity checks and rejects
new Enable. No change to the v2 format or automatic recovery. Six host
fixtures enabled by the simplified control passed with and without a
saved marker. Changed binding, override and staged-edit checks refused
writes. Separate upgrade checks used 0.1.67-r1 as the starting package
because apk skipped replacement between different builds of 0.1.69-r1.
With an empty network or device element, the older package acknowledged
Enable and saved mask 3 but the guest had zero matching forward log rules.
fw4 warned and skipped the zone for both invalid entries. Disable removed
the saved bit after upgrade, including 7 to 6 after an operator edit.
This demonstrates configuration recovery only. It does not validate
that malformed zones can apply logging.

## Installed evidence

At ab8fab0, private SDK builds for x86-64 and armv8 produced the same 80,163-byte
--stop app APK (SHA-256
`3792d03084cd15127c60ff5a937c0c5ed1a970fd07a0ae93ee4d573a37e374ae`).
That saves 7,259 bytes against simplified C1. Shell remains 1,328 lines
including the adapter. Guest checks used local signed indexes, pinned
package files and disposable overlays. The timing gates above were
guest-only instrumentation. The host tests do not boot these guests.

On x86-64 and ARM64, upgrade, reinstall, reboot and removal without the worker
preserved or restored the expected state. Chromium at 1366 and 390 px
covered both actions with normal and lost replies. The lost reply did
not cause a second write. Keep the separate UI question in #1720.

One x86-64 ubus sample per direction took 70/90, 140/150, 580/580 and
1,200/1,240 ms for Enable/Disable with 0, 100, 500 and 900 additional
active rules. These observations cannot predict tail latency or the
[mixed workload](recovery-study.md#real-reloads-on-the-earlier-filtered-package).
Keep existing production limits and compatibility behavior. The study's
256 KiB Enable and 512 KiB status and Disable split remains experimental.

## Reply size follow-up

At 49e1700, after the optional-list change, both SDKs produced an identical 80,291-byte
app (7,131 bytes below simplified C1, SHA-256
`440e35b90115b4b0ed3d67ab02605ae4378e5bfb35e0d97be3266bf5e06f7bd8`).
The preceding timings refer to the earlier build. The change affects
oversized refusal replies and leaves the worker lifetime unchanged.

## Private per-action admission

With the [same host prerequisites](recovery-study.md#host-reproduction),
run the namespace tests below. For installed checks use the
[reviewed stack export](owner-readiness.md#reproduce-the-installed-test).

```sh
d=experiments/wan-contract/dispatcher
python3 -B "$d/test-reload-admission.py"
```

The bounded variant extends `--stop`. Each transaction owner tries a
nonblocking exclusive flock before loading the writer. Enable and Disable
each have a fixed, root-only directory under /var/run. Keep these inodes
in place. The worker checks the directory ownership, mode and opened inode.
A busy or invalid slot returns wan_logging_unavailable with changed false.
Only the owning process keeps this descriptor through reload and settlement.
The worker opens it with O_CLOEXEC. Poll admission deliberately passes its
descriptor to child processes, which would let a background hook block
later requests. The shared WAN transaction lock remains free during reload.

Host checks used real UCI with a reload recorder. Six simultaneous requests
for the same action produced one transaction in each direction. With an
Enable held in reload, Disable entered and completed. Both duplicates were
refused while both reloads waited. A fresh Enable succeeded after the first
worker returned, for both late success and late failure. A surviving hook
held no slot. Removing O_CLOEXEC in a control copy reproduced the blockage.
The fixture also checks invalid paths and release on early worker exit.

This limits live admitted owners to two. Rejected requests still launch
a short-lived worker. There is no deadline, fairness guarantee or limit on
orphaned reloads if a worker dies. A stuck Disable excludes another
Disable. A busy fw4 lock can still delay both actions. Independent removal
does not use these slots. Keep #1721 open pending lifetime and load testing.
