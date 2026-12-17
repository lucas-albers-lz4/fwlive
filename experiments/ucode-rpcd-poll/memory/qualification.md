# Sustained Poll memory qualification

Keep the row-at-a-time decoder experimental. It has a reproducible benefit
for sustained maximum-window Polls on the 96 MiB guest with longer records.
The existing 1,000-row fetch budget is a lower-cost option when that window
is sufficient. The current prototype carries a substantial cost when input
formatting differs near the end of a reply.

## Sustained mixed workload

Each burst issued two authenticated Polls, a Rules request and a loopback
PTR request. The published v0.1.64 app and runtime 1-r5 installed from
verified signed indexes. The candidate boots added only the experimental
worker overlay from `5ea51c0`. Fresh x86-64 Q35 guests used one vCPU. An
approximately 900 ms cadence separated burst starts. Fixed phases reset the
adaptive state before each burst to exercise the full window. Adaptive
phases retained feedback and verified the effective window and row order.
CPU is whole-guest time during the burst, including the observer. The
`MemAvailable` figures are estimated guest headroom sampled during active
RPC workers.

### Short records

At 96 MiB, two independent published/prototype boot pairs ran in opposite
orders. Each boot completed 40 fixed and 40 adaptive bursts. Neither build
had an OOM kill. Median per-burst minimum `MemAvailable` was zero in every
96 MiB phase. Fixed-window bursts dipped below 1 MiB in 80/80 published and
61/80 prototype trials. Adaptive bursts dipped below 1 MiB in 80/80 and
78/80. Across both 96 MiB boots, the published worker incurred 21 allocation
stall events and scanned 1,344 pages in direct reclaim. The prototype had
zero observed direct scans and allocation stalls. Fixed bursts used about
30 ms more median CPU with the prototype.

The 128 MiB pair completed another 160 bursts. Median per-burst minimum
headroom was approximately 22–23 MiB for the published worker and 27 MiB
for the prototype. Median burst CPU increased by 30–40 ms. Both builds
completed this workload without direct reclaim or allocation stalls.

### Longer records on 96 MiB

The 2,000-row logd input was approximately 0.89 MiB. The 4 MiB configured
log ring and longer records are a separate pressure treatment. The initial
2,300-row readiness probe timed out before measurement with either worker.
Both measured runs used the actual 2,000-row readiness window.

| Order and maximum window | Published worker | Row-at-a-time prototype |
| --- | --- | --- |
| Fixed then adaptive, 2,000 | OOM killed a ucode worker in fixed burst 10 | Completed 24 fixed and 24 adaptive bursts |
| Adaptive then fixed, 2,000 | Completed 24 adaptive bursts, then OOM killed a ucode worker in fixed burst 6 | Completed 24 adaptive and 24 fixed bursts |
| Fixed then adaptive, 1,000 | Completed 24 fixed and 24 adaptive bursts | Published worker control only |

The prototype still reached zero median sampled headroom in the longer
runs. Adaptive operation completed with either worker in the adaptive-first
pair. Median adaptive replies held 1,594 rows on the published build and
1,504 on the prototype. Both had a 590 ms median burst. Fixed-window OOMs
occurred in the published guest after nine and five complete bursts. This
experiment establishes feasibility for the candidate under forced maximum
windows on these guests. Device sizing and default rollout need their own
evidence.

For a constrained installation where 1,000 rows suffice, use the existing
[manual fetch budget](../../../docs/user/using-the-ui.md) in Detail view.

## Fallback costs

An offline OpenWrt 25.12.5 x86-64 Docker comparison ran 25 layout and input
cells. Each cell used one warmup and ten measured pairs. All 275 main pairs
matched output bytes and exit status. With 2,000 canonical rows and summaries,
worker peak RSS declined by about 4.5–8.0 MiB, depending on the input. CPU
rose by 4–18%. Early layout mismatches and pipes were within 3.5% of stock.
Changing the last row's field order erased the RSS gain and raised median
worker CPU by 22–29%. These timings cover the filter process.

A bounded suffix check avoided the extra scan for a final-row mismatch or
trailing space. An equivalent penultimate-row mismatch still caused the
rewind and used 37% more CPU than stock. A row size test also ran after the
whole-line allocation. The additional checks therefore leave the material
worst-case fallback cost in place.

## ARM64 compatibility and lifecycle

A networkless OpenWrt 25.12.5 ARM64 TCG guest verified both signed repository
indexes. Installing the app by name selected runtime 1-r5 for
`aarch64_generic`. The published install, prototype overlay and rollback
returned byte-identical authenticated 50-row Poll replies. An untimed trace
confirmed the live fast path and the whitespace fallback. The private-spool
failure check exercised partial worker output followed by a failure. The
owner returned the existing error with zero rows and recovered on the next
call. The check verified restored runtime and ACL files, closed spools,
removed packages and restored configuration. This covers compatibility and
rollback of the overlay. An active package upgrade and hardware performance
remain separate qualification work.
