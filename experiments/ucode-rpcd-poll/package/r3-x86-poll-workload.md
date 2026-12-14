# Installed r1 and r3 Poll workload on x86 Q35

These are single-batch lab observations, not a hardware benchmark or a
capacity guarantee. Four independent, networkless 25.12.5 Q35 guests used
one vCPU and 96 or 128 MiB. Each installed the official v0.1.61-r1 noarch APK;
the r3 lane upgraded to the exact d0d8954 app and x86 runtime through the
locally signed index documented in [ARM evidence](r3-arm-signed-evidence.md).
The stock lane retained r1 and had no runtime. All four guests powered down
with exit zero.

The existing `reply-memory.sh` created a temporary local login with stock Poll
and System Log read grants, then made authenticated loopback HTTP requests.
It generated the same 2,300 printable log markers with a 1 MiB logd ring and
verified ordered replies and summaries for 50, 500 and 2,000 rows, one and two
concurrent clients. It checked that the sampled workload reached the expected
number of direct rpcd workers, that no response was partial, and that the
original rpcd/System Log configuration, firewall, ACL and six signatures were
restored. The 2,000-row serialized input varied between 413,348 and 413,763
bytes across guests; markers and requested row counts were verified.

The guest `/proc/stat` CPU counters were added to a scratch copy immediately
around each batch. Busy percent in the [full table](r3-x86-poll-workload.csv)
is the delta of user, nice, system, irq, softirq and steal ticks divided by
all recorded CPU ticks; it includes the sampler and all other guest activity.
The sampler tracks rpcd, its current descendants and logd. Its summed RSS may
double-count shared mappings; anonymous RSS excludes unmapped page cache.
Short-lived allocations can be missed, and some samples were partial. These
are observed peaks, not complete system memory use. Timing uses guest
centiseconds, one successful batch per cell.

| RAM | Package | 2,000 rows, 2 clients | Guest busy | Peak summed RSS | Peak anonymous RSS |
| --- | --- | --- | --- | --- | --- |
| 96 MiB | r1 | 314 cs | 99.7% | 20,024 KiB | 11,352 KiB |
| 96 MiB | r3 | 326 cs | 95.7% | 20,584 KiB | 10,416 KiB |
| 128 MiB | r1 | 307 cs | 99.3% | 22,384 KiB | 13,344 KiB |
| 128 MiB | r3 | 307 cs | 100.0% | 21,248 KiB | 11,804 KiB |

The 96 MiB successful pair used scratch harness SHA-256
`0e5f2cc523902f03e152dd758f418e2d46b84fdba251e98b18abd705d79a83de`.
The 128 MiB pair used
`bce84c78d0095e86fb116e51ae3d87520827aafca8febc7b92e2d3c15b8d8477`,
which adds a bounded HTTP login transport retry before the timed section.
The sampler SHA-256 was
`62a34e2c513d2c97139550e3106dab5d5c567f4c27c7de1b6081ae9ba8bb2552`.
The first 96 MiB r1 preflight exited before measurement for an undetermined
reason; the first 128 MiB r1 attempt hit HTTP transport exit 4 at login.
Both restored configuration and powered down. Failed-attempt logs remain with
the successful serial logs and scratch harnesses under
`/home/lalbers/.cache/fwlive/r3-poll-workload`.

Successful raw serial SHA-256 values are:

- 96 MiB r1: `f301466a3711edc7b3cb7c14c0dc47ee34f7ce44d83d7ecc08522eacc8363745`
- 96 MiB r3: `488f3892dc725b2b45f48830606ab9a9ecb4a91d85ad960dd1f024b6df9034a7`
- 128 MiB r1: `7620eb1aeb347ffd4cc0043cf958075d164f36d6507e8ab7a3935f7415cef016`
- 128 MiB r3: `53a9b066230b26e3e31546436d6b30be70f33afe2dca75ef7af48e55229a8b86`

This does not measure real-device CPU, concurrent Rules/PTR traffic,
authorization denials, or the effect of active package retirement.
