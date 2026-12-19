# Poll row processing pilot for #1687

This is a diagnostic on the [#1686 tracing guest](rebuilt.md). Keep
qualification on hold. The reference here is C1 at `3ccf1a9`.
The approved acceptance comparison uses the earlier submitted build.

## Procedure

Use the short-512 networkless x86 snapshot with two vCPUs and 512 MiB.
Boot four fresh overlays in reference, candidate, candidate, reference
order. Bind the corresponding `poll-rows.uc` and `poll-filter.uc` from
the runtime over their installed paths before Poll. Verify guest hashes.
Both versions use the original guard, classifier, normal priority and
adaptive mode. No pauses or shared replies.

Use the [matched controls](controls.md#four-proposals-for-maintainer-decision)
for reply checks, authorization, fixed windows and cleanup. Check scheduler
priority in the count batch only. For each boot run 60 loaded batches
with two 2,000-row Polls. Request file.list with the separate session
after 10, 100 and 35 ms in rotation. Check a paired idle call first.
These are target offsets after launching both requests. The measured
offset from the second send includes any delay in scheduling the client.
Measure HTTP latency from send to final receive. Measure Poll completion
from the first send until both responses arrive.

The [observations](row-cost.csv) label the reference 0 and candidate 1.
The letter identifies the pair. Pool the two boots per variant for
each offset. Use rank 38 of 40 for p95. Each group represents only two
independent boots. Timing variation can affect the upper tail.

## Results in milliseconds

| Variant | Offset | Samples | Median RPC | p95 RPC | Max RPC | Median both Polls | p95 both Polls |
|---|---|---|---|---|---|---|---|
| 0 | 10 | 40 | 9.18 | 19.76 | 29.71 | 213.14 | 223.94 |
| 0 | 35 | 40 | 5.04 | 24.83 | 24.99 | 211.90 | 231.31 |
| 0 | 100 | 40 | 10.33 | 30.23 | 30.26 | 213.02 | 222.02 |
| 1 | 10 | 40 | 9.66 | 20.42 | 29.85 | 194.33 | 209.74 |
| 1 | 35 | 40 | 14.49 | 24.85 | 25.00 | 193.29 | 202.55 |
| 1 | 100 | 40 | 10.32 | 30.23 | 30.27 | 194.33 | 206.74 |

Across all 120 batches per variant, median completion fell from 212.67
to 194.19 ms (8.7%). All 240 loaded RPCs started and finished inside
verified worker overlap. Both slots were released. All count batches
drained. Traces accounted for 492 workers with zero reported losses.

There is no evidence of a general improvement to unrelated RPC latency.
The 10 ms probe still exceeds the earlier 13.41 ms reference ceiling.
The median at 35 ms rose from 5.04 to 14.49 ms in this pilot.
No acceptance verdict can be inferred from the shorter runs.

SHA-256 digests of the private traces and tested modules follow.

```text
3991b6d156ea51df7112351d66b74e911b20ff5f47ca8ca39827b12191855a11  a-0/evidence
2fdf39c4063c1da25d538851095f4f646e82ad377edf64ecfdadeb38d0a792e8  a-1/evidence
f289a8d5169304a0fbd627852283b6cec10114ec879e37ccd817805fac23dca7  b-1/evidence
520d9d3da09a4236391db89ccc44d07c9eae5080d1655a63b1ebd694715cc72d  b-0/evidence
9ef9f52013eb023bc7fedb3ff23952773a81b3fa275f3b543e40a708bb833b81  poll-rows.uc0
e0ba8934d37a6346753163d8e1094251b85281465b5346893a006acb327b22f0  poll-rows.uc1
4bbfea84f54c39f5ad5a3488cf2347e939e2a5e0ec9fb01c7b70a681bb2f695e  poll-filter.uc0
7da150d8b39758db04d8fc6c6fb5fe294c56082000e6410ca54148ca39107c57  poll-filter.uc1
```
