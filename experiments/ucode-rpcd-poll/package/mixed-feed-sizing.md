# Mixed RPC sizing on 96 and 128 MiB Q35

Published r1 and standard r5 plus runtime 1-r2 from `c65bde457cee839153df84788b188224632f28c5` ran on four fresh, networkless OpenWrt 25.12.5 KVM guests with one vCPU each. Both package versions used the same stock image, official resolver module and fixed log fixture. Each burst released two authenticated Poll requests, one Rules request and one loopback PTR request together through the installed LuCI HTTP RPC path. Each cell ran three bursts at each of 50, 500 and 2,000 rows per Poll.

All 36 bursts sampled four direct rpcd workers and returned complete, ordered Poll rows, a populated nft rules map and both loopback names. At 2,000 rows, each Poll returned 351,603 HTTP bytes from the same 413,316-byte logd reply. No measured burst advanced the guest OOM counter. All four guests restored their fixture state and shut down cleanly.

| RAM | Package | 2,000-row burst ms, median (range) | Guest CPU busy, median | Peak summed RSS / anonymous RSS, KiB | Lowest endpoint MemAvailable, KiB |
| ---: | --- | ---: | ---: | ---: | ---: |
| 96 MiB | r1 | 3,050 (3,030–3,050) | 99.7% | 27,656 / 14,520 | 1,344 |
| 96 MiB | r5 | 3,050 (3,040–3,080) | 99.7% | 21,524 / 11,748 | 2,440 |
| 128 MiB | r1 | 3,050 (3,030–3,080) | 100.0% | 26,328 / 13,180 | 30,316 |
| 128 MiB | r5 | 3,040 (3,030–3,060) | 99.7% | 22,700 / 13,664 | 29,808 |

Median burst times across the four cells were 170–180 ms at 50 rows and 820–860 ms at 500 rows. The 96 MiB guests completed the workload with much less endpoint memory available than the 128 MiB guests. The 128 MiB r5 run had lower peak summed RSS and slightly higher peak anonymous RSS than r1.

Wall time spans the common release gate through all four replies. CPU busy is whole-guest `/proc/stat` activity, including the sampler. RSS sums sampled rpcd, its descendants and logd and can double-count shared pages. It excludes other guest processes and unmapped page cache. Brief peaks can be missed and 35 samples were partial. `MemAvailable` was sampled only before and after bursts. Repeats shared one boot per cell. These observations cover this fixture on local KVM and leave physical-router capacity and longer-lived load open.

The r5 build used source epoch `1797271819`. Fixture SHA-256
`1ba57fbf109a3344a5b3925934adba28756cb10ab16c186e5f4ada66761ca6e7`.
Published r1 APK SHA-256
`8327e67516549c3d2c7a37fa34449010833fe6ec8b383927e0a93e01239a1fa8`.
Candidate app SHA-256
`d49f0955ea02e40b4b0f12b4ab452c0374a0063b54aaab90e27462e487d7efe2`.
x86 runtime SHA-256
`daff72e08619cd9b3cd9443e79bae6bad6ac6f4bf176ac2e668c0ecfec12e10c`.
