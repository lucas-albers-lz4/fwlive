# Native WAN toggles and independent recovery (#1716)

**Continue investigation on the prototype branch. Keep the current package.**
The shell reduction is substantial. The remaining compatibility decisions
and recovery risks need separate evaluation before a production proposal.

Run `python3 -B experiments/wan-contract/dispatcher/test-native-only.py` with
the same Linux user namespaces, Bubblewrap, strace, BusyBox, dash, native
UCI and ucode prerequisites as `dispatcher/test-dispatch.py`. Set UCODE_BIN,
UCODE_MODULE_DIR and FWLIVE_TEST_UCI_NATIVE to the matching host builds.
The test prepares two private trees, using C1 as the control. It modifies
only the temporary copy of the dispatcher experiment. No build or export
step uses these text substitutions.

The [baseline-only recovery study](recovery-study.md) extends this evidence
with the WAN bugfix stack, a smaller independent helper and real reloads.
The figures below describe the earlier layouts.

## Shell retained

| Private layout | Logging helper | WAN adapters | Total |
| --- | ---: | ---: | ---: |
| Simplified C1 | 2,308 | 65 | 2,373 |
| Previous dispatcher | 2,308 | 81 | 2,389 |
| Native toggles | 1,615 | 13 | 1,628 |

This saves 745 lines (31%) against simplified C1. These are source counts,
not installed bytes. See [earlier package measurements](package-evaluation.md)
for the controls. The experiment keeps global setup and 53 of 74 whole
functions referenced transitively from restore_wan_log_baseline, including
references in comments and dormant branches. This conservative estimate
retains shared commit machinery and the independent recovery writer. It
removes both shell toggle entry points and their compatibility adapter.
Text scanning cannot prove reachability. Any shipped version would require
a manually maintained recovery module and review of every retained branch.

## Host evidence

- Both actions across 17 fixtures each. In 26 comparisons the replies and
  file contents matched, including the v2 marker when present. Ignore only
  empty writer delta files. Eight empty-element cases that C1 accepted were
  refused before mutation, allowing the lock file. Execution traces show
  only ucode and the expected firewall reload on the candidate.
- Four failed reload races retained staged edits and recovery evidence.
  The candidate reports uncertainty while the older control reports false.
- Fourteen independent restore checks use the smaller shell helper alone
  with volatile state removed, across both writers. They cover valid v2,
  legacy, conflicting markers, changed identity or mask, pending changes
  and retry after a failed reload.
- Nine additional recovery checks cover named and anonymous quoted networks
  and a quoted device. Unchanged bindings restore the old mask. Renaming
  or splitting the quoted item preserves the marker and refuses the write.
- A runtime firewall override or input over the combined 256 KiB limit
  returns wan_logging_unavailable without mutation or shell retry. This
  loses the previous fallback route. There is no downgrade or v3 writer.

The candidate shares the status reader's CLI list formatting across capture
and locked verification. The v2 text cannot distinguish all scalar and
list representations with identical CLI output. The split tests only cover
edits whose serialized values differ. Next investigate collisions and
selection parity for unusual names and lists, then decide which preflight
refusals are acceptable. Require installed guest and package-removal tests
before considering promotion. The earlier guest results apply only to the
earlier builds.

## Binding and input boundaries (#1716)

Run `python3 -B experiments/wan-contract/dispatcher/test-boundaries.py`
with the prerequisites above. The harness compares simplified C1, the
native-only tree and a third temporary copy with extra read capacity.
Observations describe the pinned host UCI build. Tests use a reload recorder.

### Binding aliases

For both network and device the six-line v2 record was identical across
both writers for each of these pairs.

| List entries | Scalar text |
| --- | --- |
| `wan` | `wan` |
| `wan`, `lan` | `wan lan` |
| one entry containing `wan lan` | `'wan lan'` including the quotes |

In 24 cases the fixture swapped representations after Enable and removed
the volatile state. Both the original shell recovery and the smaller
standalone helper accepted the corresponding edit, restored mask 2 and
removed the marker. This records an existing limitation. Neither reader
can recover the original type from identical v2 bytes. Keep typed identity
during the transaction and describe v2 recovery as CLI text equality.
Do not reinterpret old records as typed data.

For an earlier zone named backup ahead of a literal wan zone, both paths
selected backup on wan6, a scalar containing lan and wan, and two separate
list items. They selected the later zone on wan60 and a single quoted
list item containing lan and wan. Status and both actions agreed. These
five cases do not establish equivalence for arbitrary inputs.

### Runtime overrides

Keep the native override refusal. In the control, Enable changed only the
runtime firewall file from mask 6 to 7 and recorded 6. After deleting that
file and volatile state, the original helper left persistent mask 2 alone
and kept the marker. With persistent mask 6 it reloaded and retired the
marker. With persistent mask 7 it changed the persistent file to 6, even
though Enable had never modified that file. All three fixtures use the
same zone binding. The marker does not identify the configuration file.
Both native variants refused both actions with the override present and
left the snapshots unchanged. This test simulates loss of the override,
not a router reboot.

### Room for Disable

A compact firewall with 3,800 synthetic rules and comment padding grew
from 262,144 to 277,552 bytes when UCI committed Enable. Both original
status readers then reported no WAN zone. C1 could still disable through
RPC. Native-only refused Disable and independent recovery restored the
mask. Merely raising one shared ceiling moves this boundary.

The third copy retains a 256 KiB Enable limit and allows 512 KiB for status
and Disable. It identified the enabled zone and successfully disabled on
the expanded file. Both native copies refused Enable at 256 KiB plus one.
The third copy could disable at 512 KiB and refused at one byte more.
With pending edits, the combined size at the limit produced the pending
changes error and one byte over produced the unavailable error. The
staged bytes survived both calls.

**Decision:** keep this split as a lab candidate. It provides headroom
for the tested expansion without guaranteeing every possible output fits.
Do not raise router limits until measuring memory and time on a constrained
guest with dense configurations. A status failure above the limit still
looks like a missing zone. Keep independent removal recovery and v2 writes.

## Zone-only transaction scan

Run `python3 -B experiments/wan-contract/dispatcher/test-zone-scan.py`.
This repeats both host matrices with a temporary writer using the cursor's
zone filter instead of materializing every firewall section in ucode. It
still checks the original section indexes, complete selected identity and
duplicate names. The status selector still examines every section. Two
additional fixtures compare named and anonymous targets between unrelated
rules against the unfiltered writer, including snapshots after each action.

### Supplemental guest observations

Three fresh boots per variant on OpenWrt 25.12.5 x86-64 KVM, one vCPU,
128 MiB, no NIC. A disposable installed package received file overlays
from the split-limit tree above, with and without the zone scan. Call the
ucode dispatcher directly with the firewall init script bind-mounted to a
reload recorder. No real firewall application or HTTP timing is measured.

Recreate the input bytes using `padded` in the boundary harness with
(size, count, enabled) of (262144, 3800, False) and (524288, 7000, True).
The first sequence runs Enable, status and Disable. The second runs status
and Disable. Verify mask 3 after Enable, active status, mask 2 after Disable,
marker retirement and respectively two and one recorded reloads.
The overlaid direct.uc SHA-256 values were
`8e7298eee1f5e64b6adfa70acbccc137a538fdc4c571a0888383fb7b6366d68b`
and `11acc7fc1ad9f7194e1698edeb67863ca844bc6aef35173e32493e93b2205872`
respectively for full and filtered scans.

| Operation | Full scan seconds | Filtered seconds | Full scan KiB | Filtered KiB |
| --- | ---: | ---: | ---: | ---: |
| 3,800 rules Enable | 0.46–0.47 | 0.32–0.37 | 13,984–14,040 | 9,768–9,864 |
| 3,800 rules Disable | 0.46–0.47 | 0.31–0.33 | 13,944–14,060 | 9,780–9,892 |
| 7,000 rules Disable | 0.86–0.88 | 0.58–0.61 | 24,596–24,636 | 16,872–16,988 |

Elapsed time brackets each process using guest /proc/uptime and includes
sampling overhead. Memory is the highest observed VmHWM from repeated
/proc/PID/status reads for that process only. Short peaks can be missed.
Runs were sequential by variant, without controlling host load. These
synthetic inputs have many rules and just two zones. The savings may be
much smaller on ordinary routers or configurations dominated by zones.

Prefer the filtered scan for further experiments. The 512 KiB allowance
remains provisional. Neither input length nor the preflight check guarantees
a memory bound on a subsequent locked read. Keep override refusal, v2
writes and the independent recovery helper.

## Concurrent requests and late failure (#1716)

Run `python3 -B experiments/wan-contract/dispatcher/test-overlap.py`
with the Linux prerequisites above. Two independent dispatchers share the
same private configuration, lock and volatile state. Each invocation gets a
separate exec trace. The first reload waits at a gate. Read status and
complete a second toggle before letting the first reload fail.

The full and filtered native-only trees each passed all four ordered pairs
of Enable and Disable. The newer operation advanced the generation, settled
the reload intent and left the expected mask and v2 marker. Repeating the
same action during the outstanding reload issued a second reload with no
second mask change. The older call reported firewall_reload_failed with
changed=null. All sampled file contents after the newer operation stayed
identical across the late failure except the gate and recorder signals.
This checks final state, not the absence of transient file operations.

### Supplemental concurrent guest observations

Three fresh networkless x86-64 guests used the same 128 MiB, one-vCPU
OpenWrt setup and filtered split-limit overlay as the zone scan. Each
fixture started two Disable calls and one status read without waiting
between launches. The small fixture used `padded(tree, 180)`. Small and
expanded fixtures were enabled before the batch. The dense fixture already
had mask 3. Each row covers three batches.

| Input | Batch elapsed seconds | Highest sampled sum of process RSS (KiB) | Lowest sampled guest MemAvailable (KiB) |
| --- | ---: | ---: | ---: |
| Small | 1.02–1.04 | 2,932–4,136 | 30,576–31,136 |
| Expanded, 3,800 rules | 1.27–1.30 | 9,952–11,476 | 24,484–25,444 |
| Dense, 7,000 rules | 1.50–1.58 | 16,036–18,228 | 15,708–16,884 |

Each batch returned one changed and one unchanged success, recorded one
reload, ended at mask 2 and left neither marker nor intent. All nine status
reads observed the earlier enabled state. A concurrent read cannot confirm
the outcome of a write still in progress. In a separate gated test on each
guest, a delayed failed Enable reload after a successful Disable preserved
the newer firewall and generation hashes. The older reply reported null
and the marker and intent stayed absent. The initial trial used fractional
sleep unsupported by guest BusyBox. It was excluded and the three complete
runs used whole-second gate waits.

Elapsed time uses /proc/uptime around launch, sampling and waits. The lock
retry interval is one second. No per-call wait attribution was measured.
The sampler read /proc/meminfo and the three dispatchers’ /proc/PID/status
files in succession. RSS sums can count shared pages twice, omit children
and miss peaks. One small batch sampled only two PIDs together. Reloads
were recorded, not applied. The guest also held the private lab packages.
These measurements do not establish available memory under real firewall
reloads or a safe production input limit.

Keep the filtered candidate for evaluation. Next measure the effect of a
real reload on free memory using valid disposable firewall rules before
choosing any new limit. Track override handling in #1718, diagnostic
accuracy in #1719 and stale UI controls in #1720 separately.

## Private package evaluation (#1716)

Use the unpacked, LOCAL-ONLY simplified C1 pair from 4d10c09 described in
[the package comparison](package-evaluation.md), the host fixture environment
and an unused sibling directory. From the repository root run

```sh
python3 -B experiments/wan-contract/dispatcher/prepare-native-pair.py "$PAIR" "$OUT"
```

This lab helper reproduced the tested source tree including file modes.
It shares the boundary fixture's 256 KiB Enable and 512 KiB status and
Disable limits. It does not modify the exporter or the input tree.
Build only in isolated SDKs and use separate disposable indexes. The lab
packages reuse the control version and must never be published.

Offline OpenWrt 25.12.5 x86-64 and armsr/armv8 SDK builds yielded identical
0.1.69-r1 application APKs (SHA-256
`bf2022b41be583f177e331a13d78586d577e84a2b977eb2df15b015623c5cfe3`).
The app was 82,419 bytes against 87,422 simplified and 89,715 for the
earlier prototype. The architecture-specific 1-r9 libraries were unchanged.
Guests verified private signed indexes, with no individual APK signatures.

All four scenarios passed on both guest architectures.

* Upgrade from 0.1.67-r1 with an active v2 marker, reinstall and reboot.
  Removing the native worker directory before uninstall still allowed
  shell recovery of the original mask and removal of live WAN logging.
* Compare release, simplified and filtered installs with pending edits,
  repeated Enable and Disable cycles, live nft rules and active removal.
* Refuse unsafe recovery with conflicting or legacy markers, staged edits
  and changed masks. Retain evidence for explicit repair.
* Inject failed reloads and concurrent staged edits in both directions,
  including a configuration with an unrelated quoted zone.

On x86-64 the HTTP checks covered read-only and writer sessions, pending
changes and worker removal. Playwright Chromium at 1366×860 and 390×844
passed normal toggles and injected lost replies after commit. Each click
issued one write and refreshed status. The existing login-time uci/get
access denial still appeared. Authenticated actions passed. These are
viewport checks, with no physical mobile or downgrade coverage.

The helper and recovery adapter total 1,628 lines (1,615 + 13), down
745 from simplified. All 53 retained helper functions had lexical
references outside comments. That alone does not prove runtime coverage.
The next candidate is commit_wan_log_change. Its remaining caller,
restore_wan_log_baseline, requests baseline_identity, while the routine
still supports operation_identity. Test independent restoration parity
before specializing it. Preserve locking, file identity, generation,
staging, committed readback and marker retention. These packages exclude
the separate bugfix queue and remain experimental.
