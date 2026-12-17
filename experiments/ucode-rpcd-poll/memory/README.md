# Poll filter memory experiments

See the [sustained qualification](qualification.md) for the repeated mixed
workloads, late fallback costs, and ARM64 overlay smoke.

The input is a complete, bounded logd reply in the existing private spool.
`row-at-a-time.patch` recognizes the stock `ubus` text layout, validates each
row independently, retains five scalars per row, and emits selected rows to
the existing output spool. Any unexpected layout rewinds to the current
whole-reply parser. Classification and output begin after input validation.

`serialize-in-place.patch` leaves input decoding alone. It releases projected
row objects during output serialization and builds the compact result with
one final join. The patches apply independently to `73e188a`. They are
experiments for disposable worktrees and guests.

## Installed-package measurements

The same signed v0.1.64 app and matching 1-r5 runtime installed in each fresh
OpenWrt 25.12.5 x86-64 Q35 guest. Only the candidate runtime source files were
overlaid in the experimental guests. KVM ran one vCPU with 96 or 128 MiB and
a loopback-only authenticated LuCI RPC session. The fixture reset adaptive
state between bursts and checked row order, counts, summaries and cleanup.
The mixed workload added Rules and PTR to the two Poll calls. All measured
mixed bursts observed four RPC workers and completed without increasing the
guest OOM count.

Medians of three runs at 2,000 rows per Poll. Short and long logd replies had
approximately 0.39 and 0.89 MiB of serialized input respectively.

| Workload | RAM | Published wall time | Row-at-a-time wall time | Published anon RSS increase | Row-at-a-time anon RSS increase |
| --- | ---: | ---: | ---: | ---: | ---: |
| Two Polls, short rows | 96 MiB | 510 ms | 540 ms | 8,952 KiB | 3,740 KiB |
| Two Polls, short rows | 128 MiB | 500 ms | 530 ms | 8,956 KiB | 3,704 KiB |
| Two Polls, long rows | 96 MiB | 740 ms | 730 ms | 9,976 KiB | 4,276 KiB |
| Two Polls, long rows | 128 MiB | 830 ms | 720 ms | 10,592 KiB | 5,288 KiB |
| Two Polls, Rules and PTR | 96 MiB | 520 ms | 550 ms | 8,952 KiB | 4,800 KiB |
| Two Polls, Rules and PTR | 128 MiB | 520 ms | 550 ms | 9,268 KiB | 4,668 KiB |

[Trial data](qemu-samples.csv) includes both RSS measures, guest shared memory
deltas and endpoint `MemAvailable` where the fixture recorded it. Anonymous
RSS increase is the sampled process-tree peak minus its idle baseline. RSS
may count shared pages more than once. Anonymous RSS fell by 4.1–5.6 MiB in
these runs. Guest shared memory rose in several cases, and the 96 MiB mixed
run showed effectively flat summed RSS. Endpoint samples and three per-cell
repetitions give limited evidence about device-wide pressure and timing.

## Other approaches

- The row decoder passed 1,026 output and exit-status comparisons in a
  musl OpenWrt 25.12.6 Docker rootfs, with summaries off and on. Live logd
  output exercised the fast path on 25.12.5 and 25.12.6. Docker measurements
  for 2,000 short rows were 6,164 to 1,440 KiB peak filter RSS and 190 to
  210 ms wall time. The manual scalar parser added another schema parser
  with similar memory and latency, so the row decoder is the stronger
  candidate to maintain.
- In-place serialization showed little change to anonymous RSS on the
  long-row QEMU cells and no meaningful RSS saving with the stock musl
  ucode binary. The larger apparent gain on a glibc host came from a
  different allocator and runtime.
- Stripped bytecode, manual GC, and early disposal of converted JSON-C
  array entries gave little or no sustained improvement in the isolated
  runs. Periodic GC produced output mismatches in the tested configuration.
  An exploratory interpreter build with eight initial hash slots saved
  about 0.5 MiB per busy worker. It would require interpreter-wide validation
  and had variable timing results.
- Moving the typed logd reply directly from libubus into the filter could
  remove the intermediate JSON representation. That redesign would add a
  native data boundary and requires separate parity, lifecycle and upstream
  packaging work. It remains a design comparison.

## Review scope

The row path checks the bounded input size and exact canonical row shape.
It reuses the existing row validator, classifier, summary code and byte
budget. The original guarded owner publishes only after successful worker
completion. The host contract runs exercised reply budget, deadlines and
publication failure. The guest runs exercised the signed runtime, real HTTP
roles, complete replies and normal cleanup. Long-running pressure, signed
ARM64 activation, and fallback costs across supported input producers need
qualification before changing the shipped worker.

To repeat the source-level contract checks, use `git apply --unidiff-zero`
with either patch in a separate worktree at `73e188a` and run `experiments/ucode-rpcd-poll/test-contract.sh`
with the pinned ucode host tools. The installed measurements use the
[QEMU reply memory fixture](../README.md#measure-memory-during-installed-poll-replies-1502)
and an authenticated mixed-burst variant. Use the same signed packages,
fixture input and guest sizes, and overlay the experimental worker only
in disposable guests.
