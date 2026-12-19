# C1 polling and package comparison for #1667

**Hold qualification.** No median exceeded the approved elapsed or RSS
limits. Both packages together shrank by about 28% on each target.
One of 18 comparisons remains inconclusive. Another required a worker
overlap retry, which needs review before accepting the result.
See the [log analysis and proposed controls](controls.md).

## What ran

The maintainer approved the [#1662 comparison rules](../issue-1662/baseline.md#proposed-comparison-rules)
in [#1667](https://github.com/lucas-albers-lz4/fwlive/issues/1667) before measurement.
The original [54 batches](../issue-1662/poll.csv) at fwlive `8a57433e`
measure LuCI `689efddd`. The C1 candidate uses the private local-native
pair from #1675. A fresh `scripts/upstream-cut.sh --local-native` at
`1766dc2f` matched its application and library source trees, excluding
the separately staged Spanish catalog.

The host, kernel, QEMU, KVM, image, sampler and [workload](../issue-1662/baseline.md#poll-workload)
matched the reference. Each boot got a clean overlay. All installs verified
both signed indexes offline. No source overlays were applied to installed
files. The tests exercised authorized loopback polls with no external NIC.
Summed RSS includes shared mappings and can miss short peaks.

## Matched medians

Read each pair as reference → C1. The [new observations](poll.csv) include
54 initial C1 batches, 36 repeat batches per build and one extra attempt.
Combine these with the original CSV. For each build, group by workload,
memory, vCPUs, rows and clients. Use the median of six matched observations
for short records and three for padded (long) records. Convert elapsed
centiseconds to milliseconds. The final column identifies triplets that
triggered the noise rule, with r for reference, c for candidate and 1 or 2
for the round.

| Records | MiB | vCPUs | Rows | Clients | Elapsed ms | Peak summed RSS KiB | Noise |
|---|---:|---:|---:|---:|---:|---:|---|
| short | 128 | 1 | 50 | 1 | 40 → 30 | 6100 → 6316 | c1 |
| short | 128 | 1 | 50 | 2 | 55 → 50 | 8792 → 8966 | c1 |
| short | 128 | 1 | 500 | 1 | 90 → 85 | 6970 → 7230 | — |
| short | 128 | 1 | 500 | 2 | 160 → 140 | 10430 → 10942 | — |
| short | 128 | 1 | 2000 | 1 | 250 → 240 | 9970 → 10222 | — |
| short | 128 | 1 | 2000 | 2 | 495 → 470 | 16562 → 17058 | — |
| short | 512 | 2 | 50 | 1 | 20 → 20 | 6304 → 6298 | r1, r2, c2 |
| short | 512 | 2 | 50 | 2 | 40 → 35 | 8766 → 8804 | c1 |
| short | 512 | 2 | 500 | 1 | 70 → 60 | 6972 → 7228 | — |
| short | 512 | 2 | 500 | 2 | 100 → 90 | 10432 → 10944 | — |
| short | 512 | 2 | 2000 | 1 | 220 → 210 | 10362 → 10224 | — |
| short | 512 | 2 | 2000 | 2 | 270 → 260 | 16546 → 17062 | — |
| long | 128 | 1 | 50 | 1 | 40 → 30 | 7188 → 7416 | — |
| long | 128 | 1 | 50 | 2 | 60 → 60 | 10228 → 10152 | — |
| long | 128 | 1 | 500 | 1 | 110 → 100 | 8208 → 8444 | — |
| long | 128 | 1 | 500 | 2 | 210 → 200 | 11908 → 12424 | — |
| long | 128 | 1 | 2000 | 1 | 380 → 350 | 13612 → 12924 | — |
| long | 128 | 1 | 2000 | 2 | 680 → 670 | 20452 → 19684 | — |

- The 128 MiB short 50-row cells triggered on C1 RSS spread for one
  client and partial samples for two. Both repeats stabilized.
- **Inconclusive.** At 512 MiB, 50 rows and one client, the reference
  again exceeded 5% partial samples (1/11). C1 also did so (1/9).
  The pooled 20 ms medians are descriptive only. No further retries.
- **Overlap exception.** At 512 MiB, 50 rows and two clients, C1 had
  1/15 partial samples in trial one. In trial two the sampler saw only
  one worker on attempt one. The unchanged harness automatically
  retried within the trial and saw two. The CSV retains both attempts.
  Only rows with `max_workers == lanes` enter the table. The repeat
  stabilized, but the initial miss prevents claiming first-attempt
  parity. No other attempt missed the requested overlap.
- All seven new boots completed the guest checks for response contents,
  unchanged windows, sampling and cleanup. The logged byte counts for
  matched windows and responses agree with the submitted reference.

## Package bytes

| Architecture | Submitted app + runtime | C1 app + library | Change |
|---|---:|---:|---:|
| x86_64 | 131,048 + 19,668 = 150,716 | 88,990 + 19,807 = 108,797 | −27.8% |
| aarch64_generic | 131,048 + 19,972 = 151,020 | 88,990 + 20,118 = 109,108 | −27.8% |

Both totals exclude separate translations and system dependencies. The
[ARM pins](pair-arm.sha256) identify the second build. Comparing extracted
x86 packages showed the stock companion, shell admission and peer dispatch,
adaptive cap, log filter and shell/AWK classifier removed. C1 adds
`admission.uc`, `policy.uc`, `wan.sh` and the library's `hot.uc`. The rpcd
entry, dispatcher, UI and package lists changed too.

## Replay notes

Use the [reference procedure](../issue-1662/baseline.md#repeating-the-measurements)
with the archived private feeds. The reference repeats used the unchanged
runner at `1766dc2f`. For C1 the local copy of the [runner](../../../scripts/qemu-installed-native-smoke.py)
used the following staging changes for the x86 poll mode only.

- Stage `0.1.67-r1` and `1-r6` on separate lines in `versions`, with a
  trailing newline. Select `luci-lib-fwlive-1-r6-x86_64.apk`. Pin the
  disposable public key and compare the sorted package fixture against
  the first seven entries of the [C1 manifest](poll-x86.sha256).
  The unused smoke script `guest.sh` was outside that comparison.
- In [the poll setup](../../../experiments/ucode-rpcd-poll/guest/baseline-1662.sh),
  insert `absent luci-lib-fwlive` immediately after `absent fwlive-poll-runtime`
  and change only the package name in `revision fwlive-poll-runtime` to
  `luci-lib-fwlive`. Keep the runtime paths. Check the resulting script,
  sampler and unchanged measurement script against the last three pins.
- Keep the original Q35 KVM boot and trial order. Run C1 short-128,
  short-512 and long-128. Then repeat short-128 and short-512 first on
  the reference and then on C1, three trials per boot.

Startup, process counts beyond direct workers, unrelated RPC latency,
forwarding impact and the remaining integration checks require separate
evidence before a release decision.
