# C1 reference measurements for #1662

This is the **submitted** [LuCI pair at 689efddd](https://github.com/openwrt/luci/tree/689efdddab66cf4314970decda367eb0a5ff8cd3)
from fwlive v0.1.67 (`6977ad0`). The executable shell companion still dispatches
to the ucode workers. These observations precede the C1 dispatcher and
the library rename. The proposed budgets below need independent review and
maintainer approval before #1667 uses them.

## Input identities

The SDK source directories matched the submitted app and required
`fwlive-poll-runtime` including the Spanish catalog. Both 25.12.5 SDKs
produced the same app APK. The compressed app is 131,048 bytes. The x86
and ARM runtime APKs are 19,668 and 19,972 bytes respectively.

- [x86 manifest](smoke-x86.sha256) and [ARM manifest](smoke-arm.sha256)
  pin the actual APKs, private APK index, disposable public key, resolver,
  base index, guest code and versions. Do not substitute the optional
  public runtime with the same version. Rebuilding a private index changes
  the signing identity. Record the new key and index hashes separately.
- OpenWrt 25.12.5 uncompressed ext4 images match the [runner pins](../../../scripts/qemu-installed-native-smoke.py).
  x86_64 SHA-256 `c1b1fd769b8c73562b5a12f14bde1593189035c72ace1a8d949eb155a59c2416`,
  aarch64_generic `1ff8d521a6b72a547d5bb1f2ca47c125500f55aa969ed99f514e2b0435489bb8`.
- For the prior installation smoke the local adapter to the runner at
  `6977ad0` selected only the optional-mode test branch, pinned the disposable
  key and kept the base index and resolver checks from #1623. It wrote the
  full new manifests above instead of expecting the historical public APKs.
  The app actually required the runtime. Local runner SHA-256
  `9aa1420917dae9966b98d695853648bb0695ec4d3eb270216217818cf0f804dc`.

## Repeating the installed smoke

Use the [#1623 host prerequisites and image and base inputs](../issue-1623-installed-rpc.md)
with this runner checkout and the 0.1.67-r1 and 1-r5 recipes. Exact replay
requires the archived private feed. Place its public key at
`pair/fwlive-feed.rsa.pub` and its signed index and three APKs under
`pair/25.12/all/`. Use fresh output directories that do not already exist.

```sh
python3 scripts/qemu-installed-native-smoke.py --issue-1662 x86_64 x86.img base-x86 pair smoke-x86
python3 scripts/qemu-installed-native-smoke.py --issue-1662 aarch64_generic arm.img base-arm pair smoke-arm
```

The committed `--issue-1662` profile checks the disposable key and the
entire corresponding manifest above before boot. Without that flag the
runner still enforces the #1623 key and manifests and runs both modes.
For this pair only the guest's `optional` branch applies. It requests
`luci-app-fwlive=0.1.67-r1` alone from the signed local repositories.
APK must install the required runtime and resolver. The `standalone`
branch explicitly forbids the runtime and cannot install this pair.

## Installed behavior

The [guest smoke](../../../scripts/lib/installed-native-guest.sh) passed on
separate networkless x86 Q35 KVM (128 MiB) and ARM virt Cortex-A57 (512 MiB)
overlays with one vCPU. It verified both signed indexes, installed only the
app by request and observed the runtime and resolver. It traced all six
workers via temporary mounts, checked denied permissions, staged edits,
WAN enable/disable and restoration of configuration and package state.
The performance boots below used no trace mounts.

The executable registers `poll` and `resolve` with an addresses array,
plus `rules`, `logging_status`, `enable_wan_logging` and `disable_wan_logging`
with empty argument objects. The [submitted guard](https://github.com/openwrt/luci/blob/689efdddab66cf4314970decda367eb0a5ff8cd3/libs/fwlive-poll-runtime/src/guard.c)
checks the parent, arms parent-death handling for the three expensive
reads and execs the companion. Poll authorization precedes admission.
The owner retains the slot while the bounded source and filter run.
This is a source trace. Malformed-request and unknown-method differential
tests at each transport remain part of #1662.

## Poll workload

[All 54 batches](poll.csv) ran on an AMD Ryzen 7 5800X, Linux 7.0.0-44-generic,
QEMU 8.2.2, Q35 KVM with host CPU, no NIC and a fresh writable overlay
per configuration. Each configuration ran three successive trials in one
boot. No discarded warm-up. Each trial restarted services and exercised
50, 500 then 2,000 rows, one then two simultaneous authenticated loopback
HTTP clients at each size. Each pair reached two direct workers on attempt
one. Every response had the expected rows in order and included a summary.
The raw window was unchanged across each measurement group.

| Records | RAM (MiB) | vCPUs | Two clients × 2,000 rows, seconds | Median peak summed RSS (KiB) |
|---|---:|---:|---|---:|
| Short | 128 | 1 | 0.49, 0.50, 0.50 | 16,552 |
| Short | 512 | 2 | 0.28, 0.27, 0.28 | 16,544 |
| Padded | 128 | 1 | 0.68, 0.68, 0.70 | 20,452 |

The RAM configurations also differ in vCPU count. Compare like for like.
Guest elapsed time runs from opening the client gate to completion of
all clients in centiseconds. The [sampler](../../../experiments/ucode-rpcd-poll/guest/reply-memory-sampler.c)
waits 2 ms between scans of rpcd, its descendants and logd. Summed RSS can
double-count mappings and miss short peaks. Twelve batches had at least
one partial sample. The CSV retains those counts. No sampler reported a
failed run. These observations do not quantify forwarding impact.

## Repeating the measurements

For an exact replay of this historical table, check out `02cd571` before
building the sampler and running the commands below. The current runner
uses the same submitted packages with a [synchronized guest driver](../../../experiments/ucode-rpcd-poll/README.md)
and a new sampler pin. Keep the two series separate.

Use the same x86 inputs as the installed smoke. In the OpenWrt 25.12.5
x86_64 SDK mount `experiments/ucode-rpcd-poll/guest` at `/src` and a writable
output directory at `/out`. Run [`sh /src/build-reply-memory.sh`](../../../experiments/ucode-rpcd-poll/guest/build-reply-memory.sh)
from the SDK root. The historical runner requires the measured sampler SHA-256
`62a34e2c513d2c97139550e3106dab5d5c567f4c27c7de1b6081ae9ba8bb2552`.
From the repository root with the output directory available as `out`, run

```sh
for cell in short-128 short-512 long-128; do
	python3 scripts/qemu-installed-native-smoke.py --issue-1662 x86_64 x86.img base-x86 pair \
		"results-$cell" --poll-cell "$cell" --sampler out/reply-memory-sampler || exit 1
done
```

Each command boots a separate overlay with the RAM and CPU count in the
table. The [poll guest](../../../experiments/ucode-rpcd-poll/guest/baseline-1662.sh)
checks the read-only fixture hashes, verifies both signed indexes offline
and requests the app alone. It checks package revisions, the resolver,
the guard and matching poll fingerprints, restarts rpcd and waits for
`fwlive`. It copies [reply-memory.sh](../../../experiments/ucode-rpcd-poll/guest/reply-memory.sh)
to `/tmp/fw1502` and runs three trials there with `FWLIVE_PERF_WORKLOAD`
set to `short` or `long`, passing `--disposable-qemu stock /mnt/fixture/sampler`.
Check `results-$cell/$cell.log` for three `FIXTURE` lines and 18 successful
`BATCH` records. The runner records the staged scripts and sampler in
`SHA256SUMS` alongside the original pinned inputs.

Here `stock` means use the installed executable with zero replacement
mounts. The installed guard and runtime are active. The fixture emits
2,300 sequenced records. Short uses a 1 MiB ring and long uses 4 MiB
with a space, `PAD=` and 256 zeros appended to each row. Both wait for
the final 2,000 markers (`emitted_rows=2300 probe_rows=2000`).
The measured script had that probe unconditionally
(SHA-256 `a7aa0d694f5ea9fdb0d87e84fe27de9ec871eac9426b2bb664810753533051ba`).
The committed version preserves the original 2,300-row readiness probe
when no workload is requested.

## Proposed comparison rules

- Require the same correctness checks on all 54 batches. Reject missed
  worker overlap, incomplete replies, changed windows, sampler failures,
  cleanup failures or permission regressions.
- Compare each workload, RAM, CPU, row count and concurrency cell separately.
  Median elapsed time across three trials may increase by at most the
  larger of one clock tick (1 centisecond) or 15% of its reference median.
  Median peak summed RSS may increase by at most 10%.
- Repeat a cell on **both** builds if more than 5% of a trial's samples
  are partial, the three-trial elapsed range exceeds the larger of two
  ticks or 25% of its median, or the RSS range exceeds 20% of its median.
  This already calls for a repeat of the short 512 MiB single-client
  50-row reference (1 partial scan out of 17). Retain all observations.
  Repeat the full configuration in the same order with three more trials.
  Compare pooled six-trial medians. If the new triplet triggers a repeat
  again, report the cell as inconclusive. Do not retry a failed correctness
  check or a stable over-budget result into a pass.
- Flag a combined app plus runtime APK size increase above 10% per target.
  Record changes to included files. Require a documented decision on excess.
- Capture matched cold startup, process counts beyond direct workers,
  unrelated RPC latency and forwarding controls separately before
  accepting C1. These require their own agreed limits and fixtures.
  The offline guests have no forwarding traffic. Keep ARM functional
  qualification separate from x86 performance.
