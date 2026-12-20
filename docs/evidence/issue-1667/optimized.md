# C1 qualification after #1689

The maintainer accepted the specific [loaded RPC latency exception](rebuilt.md)
on 2026-12-19 after reviewing the [administration measurements](https://github.com/lucas-albers-lz4/fwlive/issues/1667#issuecomment-7876316005).
The 20.453 ms p95 exceeded its 13.411 ms ceiling. Keep the original
comparison and limits. The decision allows qualification to resume.
The two [50-row observations](controls.md) remain separate. The maintainer
will accept them as measurement limitations if fresh checks pass.

## Private package inputs

Use commit `02cd571fb4ff7258fa22e2708774be3ddf734509` with
`scripts/upstream-cut.sh --local-native`. Only the runtime files
`poll-filter.uc` and `poll-rows.uc` changed from the #1686 package
sources. Both extracted copies matched the merged sources on both targets.
The SDK builds used the same separately staged Spanish catalog source.
The noarch app and catalog matched across targets. The extracted app
tree matched the preceding private build.

The [x86_64](optimized-x86.sha256) and [ARM64](optimized-arm.sha256)
manifests identify this particular 0.1.67-r1 and 1-r6 pair. Verification
accepted the private index with only its disposable public key and
rejected an empty key directory. A regenerated unsigned index matched
all four signed package records. The signing key was discarded.

| Combined download bytes | Submitted | App | Library | Combined | Change |
|---|---:|---:|---:|---:|---:|
| x86_64 | 150,716 | 89,009 | 19,960 | 108,969 | −27.7% |
| aarch64_generic | 151,020 | 89,009 | 20,261 | 109,270 | −27.6% |

## Installed checks

Follow the [installed replay](rebuilt.md#installed-tests) in a disposable
copy of the tree. In both Python runners, select the manifests above
by replacing only the filename pattern `rebuilt-{arch}.sha256` with
`optimized-{arch}.sha256`. Keep `--rebuilt` and use the matching private
feed. All guest scripts remain unchanged. Both runners rejected previous
private feeds and an app with an extra byte on both architectures.

Both networkless guests installed the real packages without an overlay
on the application or runtime. The smoke guest hash on each was
`395d4f62dfdb84252c99ad4db36be14017f6e977bda9301297bac62c03d9fc10`.
Both passed session and method checks, worker saturation and recovery,
WAN operations, missing guard and ABI discovery, and the nft, DNS and
logd interruption tests. Both restored configuration and package state.

The [mocked LuCI checks](browser.md) passed on the feed and extracted app,
including phone and desktop axe cases. Contrast and accessible label
items still need manual review. These checks do not cover live rendering
on router hardware.

Both architectures passed the separate migration test from public 0.1.67
to the private pair, reboot, rollback to the public packages and removal.
The translation scan matched 256 messages and 291 references.

## Matched startup, process and RPC checks

Follow the [matched procedure](rebuilt.md#matched-performance-controls)
with the new manifest. The [input hashes](optimized-inputs.sha256)
pin the snapshots, measurement programs and tracing kernel. The runner
changed only the manifest name. We ran long-128 first to cover the
outstanding group, then short-128 and short-512. The [boot records](optimized-controls.csv)
use the comparator's conventional profile order. Each group used five
alternating boot pairs. All 30 boot IDs were distinct. The traces
accounted for 1,290 workers. All 600 loaded probes completed during
verified first-attempt overlap. No observations were discarded.

Run from the repository root. The comparator returns 1 for the overage.

```sh
python3 experiments/ucode-rpcd/c1/compare-controls.py docs/evidence/issue-1667/optimized-controls.csv
```

| Profile and build | Registration median ms | Dispatch median ms | Births | Peak live | Idle p95 ms | Loaded p95 ms |
|---|---:|---:|---:|---:|---:|---:|
| long-128 submitted | 8.455 | 8.428 | 21 | 4 | 0.330 | 0.763 |
| long-128 C1 | 4.136 | 3.508 | 8 | 4 | 0.315 | 3.043 |
| short-128 submitted | 7.884 | 8.415 | 21 | 4 | 0.332 | 0.904 |
| short-128 C1 | 4.215 | 3.446 | 8 | 4 | 0.302 | 1.720 |
| short-512 submitted | 7.395 | 10.004 | 21 | 4 | 0.472 | 4.150 |
| short-512 C1 | 4.705 | 3.598 | 8 | 4 | 0.492 | 29.597 |

Seventeen comparisons passed. With two synchronized 2,000-row Polls
and the same 10 ms delay, short-512 file.list exceeded its 14.150 ms
ceiling. Its maximum was 39.671 ms. The previous p95 was 20.453 ms.
The [administration diagnostics](https://github.com/lucas-albers-lz4/fwlive/issues/1667#issuecomment-7876316005)
sampled different workloads and timings. Keep these results separate.

### Observed ranges

Times in milliseconds. Overlap includes the count batch.

| Profile and build | Registration | Dispatch | Births | Peak | Execs | Idle | Loaded | Overlap |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| short-128 submitted | 6.612–10.805 | 8.326–9.886 | 21–21 | 4–4 | 35–35 | 0.241463–0.427267 | 0.238063–1.70616 | 381.317–410.436 |
| short-128 c1 | 2.822–4.753 | 3.292–3.533 | 8–8 | 4–4 | 22–22 | 0.240793–0.338169 | 0.239703–10.5962 | 335.585–369.254 |
| short-512 submitted | 6.511–10.425 | 9.465–10.09 | 21–21 | 4–4 | 35–35 | 0.318881–0.6699 | 0.276852–9.79281 | 192.921–210.586 |
| short-512 c1 | 2.859–6.384 | 3.5–3.699 | 8–8 | 4–4 | 22–22 | 0.31929–0.711268 | 0.283362–39.6712 | 172.563–206.772 |
| long-128 submitted | 6.668–11.722 | 8.275–9.483 | 21–21 | 4–4 | 35–35 | 0.246693–0.479516 | 0.238053–1.41632 | 538.517–582.677 |
| long-128 c1 | 2.773–5.031 | 3.42–3.57 | 8–8 | 4–4 | 22–22 | 0.248223–0.443296 | 0.243473–4.54167 | 500.587–533.658 |

The full host regression run passed with ShellCheck 0.11.0 and zero
runner-level gate skips from the physical checkout. Earlier runs with
other ShellCheck versions hit existing lint differences. Running from
a symlink broke the forwarding failure fixture's path comparison.
The isolated test and the complete suite passed from the physical path.

The later [package candidate](candidate.md) changes the discovery loader.
These results apply to the 0.1.67-r1 private pair only. The new 29.597 ms
observation remains over budget and requires a separate disposition.
