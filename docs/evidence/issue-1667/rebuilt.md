# C1 package qualification after #1685

**Qualification remains on hold.** The rebuilt pair passed installed checks on
both architectures. Loaded RPC latency exceeded the approved short-512
budget. Stop after 20 of 30 boots and retain every observation.

## Package identity

This private cut uses fwlive `ee65ee754840bba376e7b02023bf81b81256bdfb`.
The application and library still report 0.1.67-r1 and 1-r6. Their hashes
distinguish this rebuild from the [earlier installed pair](installed.md).
Use the [x86](rebuilt-x86.sha256) and [ARM64](rebuilt-arm.sha256) manifests.
The local-native package sources differ from the previous private build
only in the rpcd launcher. No public feed was updated.

The two 25.12.5 SDK builds agreed byte for byte on the noarch app and
the separately staged Spanish catalog. The private index includes both
libraries, the app and the catalog. The catalog SHA-256 is
`0f661f68da22e35f21b50faad5f0812f64d44198e978ecedfadaf4709f9aed36`.
The smoke stages only the app and matching library from that index.
Verification accepted the disposable public key, rejected an empty key
directory and matched all four index records against the rebuilt APKs.
Both runners rejected the archived feed in rebuilt mode, the rebuilt
feed in archived mode and an app with one extra byte on both targets.

| Combined APK bytes | Submitted | Rebuilt | Change |
|---|---:|---:|---:|
| x86_64 | 150,716 | 89,013 + 19,806 = 108,819 | −27.8% |
| aarch64_generic | 151,020 | 89,013 + 20,119 = 109,132 | −27.7% |

These are download sizes for the app plus its required runtime. The
translation and system dependencies are separate.

## Installed tests

Use the [pinned raw images and base inputs](../issue-1623-installed-rpc.md),
the archived public v0.1.67 feed and this private feed. Keep results
outside the repository. From `experiments/ucode-rpcd/c1` run the following
with a fresh directory for each result.

```sh
python3 smoke.py --rebuilt --services x86_64 "$X86" "$XBASE" "$PAIR" "$RESULTS/x86"
python3 smoke.py --rebuilt --services aarch64_generic "$ARM" "$ABASE" "$PAIR" "$RESULTS/arm"
python3 migration.py --rebuilt --kvm x86_64 "$X86" "$XBASE" "$PUBLIC" "$PAIR" "$RESULTS/migrate-x86"
python3 migration.py --rebuilt aarch64_generic "$ARM" "$ABASE" "$PUBLIC" "$PAIR" "$RESULTS/migrate-arm"
```

Each networkless guest installed the app and selected the library and
resolver. The generated smoke guest SHA-256 on both targets was
`395d4f62dfdb84252c99ad4db36be14017f6e977bda9301297bac62c03d9fc10`.
The smoke verified the installed launcher before fault injection.
No replacement launcher or source overlay was used.

- Both guests passed the method, session, worker lifetime, WAN and service
  recovery checks. Neither recorded a failed HTTP login attempt.
- In each guest, missing `abi-1` and missing guard separately gave an
  empty object followed by a newline on discovery and a silent Rules
  refusal, both with exit 125. After each restart the guest obtained
  a fresh session and confirmed fwlive was absent. Repair and restart
  restored the schema and nft Rules. This checks the corrected package.
  The original five-attempt timeout has no historical process trace.
- Both migrations exercised public → private → public. Reboot preserved
  the applied rule and WAN baseline. Removal restored logging, removed
  the registration and kept unrelated packages.

## Matched performance controls

Use the [approved procedure](controls.md#four-proposals-for-maintainer-decision)
and [#1667 fixture decision](https://github.com/lucas-albers-lz4/fwlive/issues/1667).
The private tracing image SHA-256 was
`4dd132bcdecd12a8e3356f70006677d6c712c4e528ff43d721d7e9e3e013114a`.
The [input manifest](rebuilt-inputs.sha256) pins the observer, client and
snapshots. The s3 snapshots are the submitted build. Both measured
profiles used the 1,024 KiB ring. The 4,096 KiB inputs were staged only.

The private runner invoked `python3 match.py 20 PROFILE LABEL BUILD` on
a fresh overlay per boot, alternating which build ran first in each pair.
The [boot records](rebuilt-controls.csv) give the order and SHA-256 of
each private trace and serial log. All 20 boot IDs differed. Both
observers were ready before rpcd started. Registration includes listener
scheduling. Dispatch ends at the guarded source's ubus exec.

The guests checked all six signatures, permissions, the fixed window,
replies, slot release and cleanup. Traces had zero loss and accounted
for 860 Poll workers with guarded sources. All 400 loaded HTTP calls
started and finished during first-attempt overlap of two 2,000-row
Polls. The client scheduled the separate session's file.list request
10 ms after launching both Polls. Measurements include client scheduling
through final receive. No count batch had survivors after three seconds.

Run `python3 experiments/ucode-rpcd/c1/compare-controls.py` at the repository
root. It recomputes the comparisons from the CSV. Exit 1 is expected for
an overage or an incomplete plan. Raw trace validation requires the
private lab archive.

| Profile and build | Registration median (ms) | Dispatch median (ms) | Median births | Peak live | Idle p95 (ms) | Loaded p95 (ms) |
|---|---:|---:|---:|---:|---:|---:|
| short-128 submitted | 11.111 | 8.364 | 21 | 4 | 0.345430 | 0.698489 |
| short-128 C1 | 3.995 | 3.620 | 8 | 4 | 0.320580 | 1.685179 |
| short-512 submitted | 6.614 | 9.787 | 21 | 4 | 0.511374 | 3.411406 |
| short-512 C1 | 5.371 | 3.852 | 8 | 4 | 0.464226 | **20.452962** |

Observed ranges follow. Overlap includes the count batch. Times are in ms.

| Profile and build | Registration | Dispatch | Births | Peak | Execs | Idle | Loaded | Overlap |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| short-128 submitted | 9.349–14.517 | 8.268–9.032 | 21–21 | 4–4 | 35–35 | 0.245842–0.427357 | 0.243473–1.50073 | 380.413–420.201 |
| short-128 c1 | 3.758–4.791 | 3.386–3.836 | 8–8 | 4–4 | 22–22 | 0.248782–0.477285 | 0.244363–9.60247 | 372.674–419.173 |
| short-512 submitted | 6.383–8.963 | 9.639–9.945 | 21–21 | 4–4 | 35–35 | 0.323421–1.03577 | 0.265162–5.17262 | 194.127–215.135 |
| short-512 c1 | 3.418–8.717 | 3.496–3.896 | 8–8 | 4–4 | 22–22 | 0.306821–0.754987 | 0.311541–39.5668 | 189.983–210.004 |

All short-128 comparisons passed. On short-512 the loaded ceiling was
3.411406 + 10 = 13.411406 ms. Rank 95 of 100 exceeded it by 7.041556 ms.
Individual calls above that level numbered 5, 3, 7, 5 and 1 by C1 boot,
versus zero on each submitted boot. Only the pooled p95 determines the
verdict. No trials were replaced. Long-128 and fresh forwarding checks
remain pending. The [two historical Poll exceptions](controls.md) remain open.

## Where the time went

The [timing records](rebuilt-scheduler.csv) join to the boot CSV by trace
hash and batch. For each short-512 call we identified the two non-owner
ucode children lasting over 100 ms. Negative offsets indicate an exec
before the unrelated request. Across the 100 calls per build, median
first and second exec offsets were +7.280 and +11.763 ms on submitted
and +0.063 and +2.171 ms on C1. The same send delay samples different
phases of Poll.

Four extra boots enabled sched_wakeup and sched_switch during loaded
batches. Each used 12 calls with the same checks. These are diagnostics
only. The second pair changed only the client's target delay to 35 ms
relative to the first diagnostic pair.

| Delay | Build | Median (ms) | Maximum (ms) |
|---|---|---:|---:|
| 10 ms | Submitted | 2.033 | 9.546 |
| 10 ms | C1 | 8.966 | 39.600 |
| 35 ms | Submitted | 4.922 | 24.602 |
| 35 ms | C1 | 9.745 | 24.453 |

In C1's 10 ms diagnostic batch 2, the 39.598 ms request included
successive wake-to-run waits of 9.52 ms for uhttpd, 9.90 ms for ubusd,
10.01 ms for rpcd and 9.76 ms for the client. The two ucode children
were running during these waits. Scheduling can account for nearly
the whole delay in this example. The original traces lack wakeup
events, so we cannot assign that cause to every slow call.

Keep the original gate. Before further qualification, test lowering
the CPU priority of the filter children alone in a disposable build.
Check both delays, Poll completion times, deadlines and cleanup to
detect any cost to Poll. Changing the probe delay alone could hide a
delay experienced by other users.
