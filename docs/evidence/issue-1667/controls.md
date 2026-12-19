# C1 qualification hold and proposed controls for #1667

**Keep qualification on hold.** The [#1678 results](poll.md) leave one
comparison inconclusive and one overlap requirement unmet. Neither an
automatic retry nor a new diagnostic can clear these results.
The [approved thresholds](https://github.com/lucas-albers-lz4/fwlive/issues/1667#approved-comparison-thresholds)
and [repeat rules](../issue-1662/baseline.md#proposed-comparison-rules) remain unchanged.

## What the short-512 logs show

The [reference CSV](../issue-1662/poll.csv) and [comparison CSV](poll.csv)
match all 181 `BATCH` records across ten boots. For 50 short records,
512 MiB and two vCPUs, fractions show partial scans over total scans
in trial order.

| Build and round | One client | Two clients, first attempts | Peak direct workers for two clients |
|---|---|---|---|
| Submitted 1 | **1/17**, 0/10, 0/11 | 0/25, 0/20, 0/18 | 2, 2, 2 |
| C1 1 | 0/9, 0/9, 0/9 | **1/15**, **1/14**, 0/17 | 2, **1**, 2 |
| Submitted 2 | 0/25, **1/11**, 0/10 | 1/25, 0/19, 0/17 | 2, 2, 2 |
| C1 2 | 0/14, **1/9**, 0/13 | 0/15, 0/14, 0/24 | 2, 2, 2 |

**One client.** Below 20 scans, one partial scan exceeds 5%.
Both builds crossed that limit in trial 2 of the only permitted repeat.
The equal 20 ms pooled medians cannot establish a pass.

**Two clients.** C1 round 1 already exceeded 5% in trial 1.
In trial 2, attempt 1, nine of 14 scans saw one worker. None saw two.
Both 9,093-byte replies passed the row and summary checks.
The [driver](../../../experiments/ucode-rpcd-poll/guest/reply-memory.sh)
printed `RETRY` after that 30 ms batch.
Attempt 2 took 40 ms with two observed workers and 0/15 partial scans.

This was the only miss in 90 first attempts with two clients.
The [descriptive medians](poll.md#matched-medians) use attempt 2 for this
trial. The stable second round cannot satisfy the first-attempt requirement.

<details>
<summary>SHA-256 of the private short-512 serial logs</summary>

```text
1fef79aa14233ae9ee2d423688a3d302d9e04560d7fd4866d8e2c4eccae93512  Submitted round 1
0e2f87d8746c423746b3f1f5821dce71efe223523a93618fde71dbe4502e9e21  C1 round 1
1b4de4af895420d04458b10470f4e89d7672698f0c5403896ee224b55ceb8573  Submitted round 2
0b3a29eaf7bbc6e6d12182499bd76aa26d02e4ce84bcd876f9b936f701f67d0a  C1 round 2
```

</details>

### Why the cause is uncertain

Each client creates a readiness file and polls for the gate file.
The driver checks both readiness files before creating the gate file.
Clients and driver sleep 10 ms between checks.
The driver records batch time in 10 ms ticks without individual send times.

The [sampler](../../../experiments/ucode-rpcd-poll/guest/reply-memory-sampler.c)
waits 2 ms **between** scans. Sampling spans setup through client completion.
Only direct rpcd children with verified memory fields and stable identities
count toward overlap. Any selected descendant can fail revalidation, making
the scan partial. Short processes can escape enumeration altogether.

The logs omit the affected PID and scan time.
Both a missed observation and sequential workers fit the data.

## Proposed diagnosis only

The [process trace preflight](#process-trace-preflight) is blocked on the
pinned stock guest. Resume diagnosis only after the observer can reconstruct
a known test process tree without gaps and report trace loss. Require kernel
events and their loss counters throughout this diagnosis.

Plan three trials in one fresh short-512 boot per build.
Keep the sampler, client gate and workload order. Disable retries.

In a diagnostic copy of the driver, record each overlap miss instead
of exiting on that miss. Continue only if all other checks pass,
including reply validation, fixed windows and cleanup. Emit no acceptance verdict.
Record every attempt with one guest monotonic clock across CPUs.

- Timestamp gate release, each request send and each final response byte.
  Trace kernel fork, exec and exit events through cleanup.
  Retain process identities and executable paths without arguments or payloads.
- Identify both Poll workers directly under the same rpcd.
  Track each PID across execs. Compare the later fork with the earlier exit.
  If the fork comes first, a peak of one means the sampler missed overlap.
  If the exit comes first, the workers ran sequentially.
  Check whether the second client sent its request after that exit.
- Reject ambiguous identities, tied boundaries, unavailable events or trace loss.
  In a separate diagnostic, timestamp each scan and record the failed check
  and PID. Distinguish direct workers from their helpers.

The trace can explain only a reproduced miss. Keep diagnostic observations
out of the acceptance CSVs.

### Process trace preflight

**Blocked on the pinned stock image.** The 2026-12-19 preflight booted
OpenWrt 25.12.5 `r33051-f5dae5ece4`, Linux 6.12.94, using the reference
Q35 KVM short-512 profile with two vCPUs and no NIC. It exposed these interfaces.

| Check | Observation |
|---|---|
| `tracefs` | Absent from `/proc/filesystems`. The read-only mount returned `No such device`. |
| `debugfs` | Registered and mounted read-only. The tracing tree exposed none of the `sched_process_fork`, `sched_process_exec` or `sched_process_exit` event IDs and neither CPU's trace buffer stats. |
| Other indicators | `/proc/config.gz`, `perf` and `trace-cmd` were absent. `/proc/sys/kernel/perf_event_paranoid` was readable. |

The guest ran the stock package set. The probe recorded only interface
availability. Startup and process-count controls that require the trace
stay blocked, and the qualification hold stays in force.

**Replay.** Use the [pinned raw ext4 image](../issue-1662/baseline.md#input-identities),
QEMU/KVM, `qemu-img`, `mkfs.ext4`, Python 3.11 or newer and `pexpect`. From the
repository root, pass the image and a new private results directory. The
[guest script](../../../experiments/ucode-rpcd/c1/trace-preflight.sh) is the
only file staged alongside its checksum.

```sh
python3 - "$IMAGE" "$NEW_RESULTS" <<'PY'
from pathlib import Path
import runpy, shutil, subprocess, sys, tempfile

image, results = map(Path, sys.argv[1:])
runner_path = Path("scripts/qemu-installed-native-smoke.py")
runner = runpy.run_path(runner_path)
digest = runner["digest"]
boot = runner["boot"]
results.mkdir(mode=0o700)
with tempfile.TemporaryDirectory(prefix="fwlive-trace-preflight-") as tmp:
    work = Path(tmp)
    shutil.copyfile(image, work / "base.img")
    image_hash = digest(work / "base.img")
    if image_hash != runner["IMAGES"]["x86_64"]:
        raise SystemExit("unexpected stock image")
    stage = work / "stage"
    stage.mkdir()
    shutil.copyfile("experiments/ucode-rpcd/c1/trace-preflight.sh", stage / "poll.sh")
    manifest = f"{digest(stage / 'poll.sh')}  poll.sh\n"
    (stage / "SHA256SUMS").write_text(manifest)
    (results / "SHA256SUMS").write_text(manifest)
    (results / "inputs.txt").write_text(f"image {image_hash}\nrunner {digest(runner_path)}\n")
    subprocess.run(["mkfs.ext4", "-q", "-d", "stage", "fixture.ext4", "16M"], cwd=work, check=True)
    boot("x86_64", "short-512", work, results)
PY
```

The runner's success line records that the inspection completed and the guest
powered down. The serial log and boot command are retained in the results.

**Offline check.** The image's partition table places the boot filesystem at
sector 512 for 32,768 sectors of 512 bytes. Copy that partition from the pinned
image and extract the stock kernel with read-only `debugfs`. Use
`scripts/extract-vmlinux` from a Linux source tree as `EXTRACT_VMLINUX`.

```sh
(
    set -eu
    printf 'c1b1fd769b8c73562b5a12f14bde1593189035c72ace1a8d949eb155a59c2416  %s\n' "$IMAGE" | sha256sum -c -
    work=$(mktemp -d /tmp/fwlive-stock-kernel.XXXXXX)
    trap 'rm -rf "$work"' EXIT
    dd if="$IMAGE" of="$work/boot.ext4" bs=512 skip=512 count=32768 status=none
    debugfs -R "dump /boot/vmlinuz $work/vmlinuz" "$work/boot.ext4"
    sh "$EXTRACT_VMLINUX" "$work/vmlinuz" > "$work/vmlinux"
    file "$work/vmlinux"
    sha256sum "$work/vmlinuz" "$work/vmlinux"
    grep -acE 'IKCFG_(ST|ED)' "$work/vmlinux" || [ "$?" -eq 1 ]
)
```

The decompressed x86-64 ELF contained neither embedded config marker, so
the exact kernel `.config` could not be recovered from the image.

```text
e440f082d59550072b1421f10d1a83449c6a4cf356eea5bfa9ac1306978d649b  vmlinuz
ea488a2627888b01669a26f8eae2d520d893fe3fa6200d8f0518e4e578d9d3a8  vmlinux
f2d95d6d576edc3bfc2f6f405cbab04efae33d0bf147df17a67e8d2b67a68511  short-512.log
```

**Prerequisite.** Supply a separately pinned, tracing-enabled guest kernel
that exposes all three scheduler events and loss counters for both CPUs.
On a separate diagnostic boot, reconstruct a known fork, exec and exit sequence
and verify the loss counters before collecting any Poll process data. A changed
image used for acceptance requires a matched submitted baseline and renewed
maintainer approval.

## Four proposals for maintainer decision

These are **proposals**. After independent review, obtain maintainer approval
before measuring C1. Record fixture revisions, commands, hashes and the
decision in #1667. If conditions change, repeat the baseline and renew approval.

Use the [reference host](../issue-1662/baseline.md#poll-workload),
[pinned x86 image](../issue-1662/baseline.md#input-identities) and Q35 KVM.
Verify the [submitted](../issue-1662/smoke-x86.sha256) and
[C1](poll-x86.sha256) package hashes and signed indexes offline.
Preinstall each pair offline in its own disposable VM.
Stage identical observers, test accounts and log settings.
Shut down cleanly and pin each disk snapshot by hash.

For each trial, start a new VM with a fresh overlay on its build's snapshot.
Never resume VM memory. Record the guest boot ID.
Alternate build order across five boot pairs per configuration.
Keep the host otherwise idle. Discard no warm-up samples.

Compare the three original networkless profiles separately for controls 1–3.
Retain authorization, fixed windows, adaptive resets, reply and cleanup checks.
Require first-attempt overlap of two 2,000-row Polls per loaded batch.

Record every observation and each metric's range.
Stop for review on missing data, failed checks or excesses.
Do not replace trials.

For startup and RPC latency, use the same tolerance as Poll elapsed time.
Limit each C1 increase to `max(10 ms, 0.15 × submitted statistic)`.
The 10 ms floor prevents small absolute changes from dominating short calls.

### 1. Cold startup

Preflight the process trace and ubus subscription on a separate boot.
Require both observers to be ready before rpcd starts on every measured boot.
Time rpcd exec to the first `fwlive` registration event. Verify all six signatures.

Seed the fixed log window. Issue one authorized 2,000-row Poll before any service restart.
Time its worker fork to the guarded source's `/bin/ubus` exec.
Compare five-boot medians separately for registration and dispatch.

### 2. Process count

Trace one loaded batch per boot. Check for survivors after a three-second drain.
Count both Poll workers and every descendant once per PID lifetime.
Record execs separately. Allow no increase in the median total or
the highest simultaneous count. Require zero survivors and both slots free.

The [dispatcher and Poll owner](../../developer/architecture.md) run in
the same worker process. The owner starts the source, filter and
publication children in sequence.

### 3. Unrelated RPC latency

Use a separate LuCI base session for loopback HTTP
[`file.list` on `/etc/config`](../../../scripts/lib/installed-native-guest.sh).
This exercises rpcd without a Poll grant. Verify the firewall entry.
Time the interval from first byte sent to final byte received.

Run 20 loaded batches per boot. Pair each batch with one idle call.
Send one additional call during verified Poll overlap in each batch.
This gives 20 idle and 20 loaded calls per boot.
Compare idle and loaded p95 separately.
Use rank 95 of each 100 sorted durations to expose stalls hidden by a median.

### 4. Forwarding impact

Use the [routed harness](../../developer/qemu-lab.md#forwarding-slo-topology-306--344)
with isolated LAN and WAN virtio TAPs on both memory and CPU profiles.
Keep management traffic separate. Use console level 4 and an
[nft logging rate limit](../../../scripts/qemu-forwarding-slo-guest.sh)
of 25 packets/s per direction.
Use separate groups for `--adaptive on` and `--adaptive off`.

1. Run the [driver](../../../scripts/qemu-forwarding-slo-run.sh) once per boot with its mode and
   `--pairs 1 --bitrate 100M --streams 1 --duration 10 --ping-count 20`.
   Save each no-viewer and active LuCI viewer pair using a unique `--report-file`.
   Omit `--enforce`. The driver still computes the median checks for
   each single pair. Omitting the flag prevents a failed single-pair
   check from setting a nonzero exit status.
2. Require five distinct boot IDs per build, profile and mode.
   Check each pair for valid traffic, zero ping loss, observed Poll replies and completed drain.
   Flag mismatched viewer cadence or request sizes. Retain every raw report.
3. Pool copies of the ten `samples` records per group.
   Renumber both records from each boot together, from 1 through 5.
   Call `buildReport` with `expectedPairs: 5` and matching settings.
   Require [all aggregate checks](../../developer/qemu-lab.md#reusing-the-harness) before comparing build medians.

| Per-pair measure | [Existing median limit](../../../tests/lib/fwlive-forwarding-slo-report.mjs) on each build | Maximum C1 median increase over submitted |
|---|---|---|
| Receive throughput loss, `100 × (1 − active / no-viewer)` | Below 10% | 5 percentage points |
| Ping RTT standard deviation, `active / no-viewer` | Below 2 | 0.5 |

The added comparisons reserve half the margin from zero loss and a ratio
of one for other variation. This tests one viewer at a fixed offered rate.
Saturated forwarding capacity remains unmeasured.
