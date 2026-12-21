# Baseline-only recovery study (#1716)

**Keep the filtered dispatcher as a private candidate.** It can remove the
second toggle writer and still recover the saved filter bit without the
WAN worker. Keep independent shell recovery. The input limits need more
work before shipping, especially on routers with many firewall sections.

The [reload ownership follow-up](reload-ownership.md) evaluates the
open questions below and rules out the in-process writer for promotion.

## What changed

The only caller of commit_wan_log_change in the filtered helper always
requested baseline_identity. Replace that call and function in a private
copy with a four-argument commit_wan_log_baseline. It always rechecks the
baseline identity. Keep the raw mask check, generation bump, checks for
staged changes, option-scoped revert, committed readback and separate
reload result. Clearing the generation output is safe here because the
restore caller never uses a rollback token. The revision still advances
to invalidate a late rollback from an older operation.

Both remaining zone lookups request selection only. Remove diagnostic
collection and unused outputs. Keep the zone limit, canonical section and
binding checks. Remove toggle-only helpers after these changes. This is a
source-size experiment. The transformation depends on the tested source
layout. A production version would use a maintained module with explicit
functions. Never add these substitutions to the exporter or package build.

| Private source | Helper | Adapter | Total |
| --- | ---: | ---: | ---: |
| Simplified C1 at 4d10c09 | 2,308 | 65 | 2,373 |
| Filtered at dc6080e | 1,615 | 13 | 1,628 |
| Same with specialized recovery | 1,289 | 13 | 1,302 |
| Filtered with WAN fixes at 18953c9 | 1,641 | 13 | 1,654 |
| WAN fixes and specialized recovery | 1,315 | 13 | 1,328 |

Specializing recovery removes 326 lines on both inputs. The combined
helper keeps 44 of the updated 76 functions, counting the specialized
commit function as the successor to the shared one. Text references can
overstate runtime reachability. The remaining shell covers file locking
and generations, configuration and identity checks, pending edits,
v2 parsing, restoration and reload. The 13-line adapter can use native
recovery when available and fall back to the standalone helper.

## Host reproduction

Use the [private host prerequisites](native-only.md) and a local Git object
for the independently reviewed WAN stack at
`18953c9f5bade547f02da4db762ed04c5d5889ea`. No script fetches a branch.
The stack supplies seven backend files. The filtered copy uses its updated
reply mapper and detects an existing override before native capture.
Later snapshot and write guards remain in place.

```sh
d=experiments/wan-contract/dispatcher
python3 -B "$d/test-recovery.py"
python3 -B "$d/test-wave3.py"
python3 -B "$d/test-recovery.py" --study
python3 -B "$d/prepare-native-pair.py" --study "$PAIR" "$OUT"
shellcheck -s sh -S warning "$OUT/applications/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh"
```

The first command compares recovery with and without specialization on
the original filtered layout, then repeats the native-only suite. The
second compares updated C1 with the updated filtered layout. The third
compares recovery on that updated layout and reruns the stack tests
against the specialized candidate. Only the fourth command needs the
[marked simplified source pair](native-only.md#private-package-evaluation-1716)
and a fresh output path. It adds the updated logging.js and POT, retaining
the private dispatcher failure notice. The private Spanish catalog is
unchanged. The extra message and shifted source references are absent
from the copied template. This fixture does not qualify translations for
release.

The first and third commands produced 75 and 43 PASS lines respectively.
They include 12 and 14 paired recovery cases. Compare the UCI command
log, files, output and exit status with volatile state removed and only
the helper installed. Exercise set, delete and commit failures, generation
exhaustion, foreign staging, same-option replacement, a competing commit
and failed reload. The updated pair also exercises overrides after stage
and during reload. Preserve the marker on every failed restore.

The combined checks cover lost worker replies (#1713), uncertain rollback
and explicit retry (#1714), visible overrides (#1718) and unavailable
status (#1719). A 262,144-byte input grew to 277,552 bytes on Enable.
Updated C1 reported unavailable status and the filtered reader still saw
logging enabled. Both could Disable in this host fixture. Host reloads use
a recorder. v2 still cannot identify historical list types or reconstruct
a runtime override after it disappears.

## Real reloads on the earlier filtered package

Use the [dc6080e private APK](native-only.md#private-package-evaluation-1716)
before combining the fixes. In a fresh networkless OpenWrt 25.12.5
x86-64 KVM guest with one vCPU, 128 MiB and no swap, start at mask 2.
Append named WAN TCP DROP rules with destination ports starting at 30001.
Require fw4 check and application to succeed. Enable once, then launch
two Disable calls and a status read together through the installed ucode
entry. Check the mask, applied forward logging, rule count, saved marker,
intent and uninstall. Use a monotonic clock from launch to completion.
Sample guest MemAvailable and process status with 5 ms sleeps. Samples
can miss short peaks. This uses the real firewall and bypasses rpcd.

Across 15 boots including the diagnostic prechecks, 33 real overlapping
batches completed. Each returned one change and one unchanged result.
All concurrent reads saw the earlier enabled state. Settled state matched
the live rules and no marker or reload intent remained.

Ranges across three fresh boots per row follow. The last column is the
lowest available memory sampled during each batch, in KiB.

| Added active rules | Initial bytes | Enable (ms) | Batch (ms) | Minimum available (KiB) |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 2,548 | 79–155 | 1,017–1,020 | 35,840–36,256 |
| 100 | 14,640 | 150–152 | 1,028–1,039 | 34,920–35,064 |
| 500 | 63,440 | 632–684 | 1,059–1,064 | 26,864–27,000 |
| 900 | 112,240 | 1,245–1,264 | 2,321–2,481 | 18,360–18,584 |

Another three boots under concurrent lab load took 3,045–3,982 ms per
900-rule batch. The sampler saw both writers launch reloads in all three
of these batches. The evidence supports #1721. A duplicate reload can
cost time even when the mask changes just once. Keep the ability to retry
an interrupted reload until a live owner can be distinguished from stale
intent. A status read racing a write cannot establish its final outcome.

Stress cases add disabled DROP rules to the same active configurations.
The first 1,500 disabled rules include src wan. Pad with one comment.
fw4 emits a warning per disabled rule. The lab recorded stderr in guest
tmpfs. Both that output and host load can affect the measurements.

- 3,800 added rules with 500 active. Enable grew 262,144 bytes to 271,940.
  Three loaded boots took 24.768–27.714 s for Enable and 46.705–51.089 s
  for the batch. The lowest available memory was 24,796–24,864 KiB.
  Both writers launched reloads. Applying the rules without a toggle
  also took 25.663–27.638 s. More memory alone would not address this.
- 7,000 added rules with 900 active. Start enabled and then expand the
  configuration to 524,288 bytes. This bypasses the Enable input limit.
  Initial application took 68.498–74.987 s. The three batches took
  123.445–126.112 s and left 12,716–13,440 KiB available at the sampled
  low point. Both writers launched reloads. Each batch ended at mask 2
  with the expected live rules and no marker or intent. No OOM kills
  were observed in either mixed series.
- The earlier all-active compact synthetic data failed fw4 check under
  the stock file descriptor limit. Exclude these rejected configurations
  from successful reload measurements. Do not increase router limits to
  make this test pass.

The stock rpcd timeout is 30 s on this image. A batch spans multiple
operations. These times do not establish what happens to any one RPC
or its children at timeout. Before raising input limits, exercise the
timeout path on a large valid configuration and verify live rules,
reload intent, recovery and client feedback after the original call ends.

## Installed combined candidate

Offline x86-64 and armsr/armv8 SDKs produced identical 79,511-byte
0.1.69-r1 application APKs with SHA-256
`b53f302b102b21470d0b2dc17e1a30adedaf606c06cb5cb32b4b43f571703c2f`.
The archive is 7,911 bytes smaller than simplified C1 and 2,908 smaller
than the earlier filtered candidate. Its 40 extracted regular files total
288,960 bytes. Both 1-r9 libraries matched the controls. Use the same
private signed-index procedure and separate throwaway guests as in
[the earlier test](package-evaluation.md). Never publish these artifacts.

One extra x86-64 guest used real ubus calls through rpcd with the named
active rules above. After fw4 check and initial load, time one Enable
and one Disable with /proc/uptime around the call and reply assertions.
Verify each mask and live logging rule, all added rules, v2 state after
Enable and absence of the marker after Disable. These are single samples
with 10 ms clock resolution. They exclude HTTP and browser latency.

| Added active rules | Enable (ms) | Disable (ms) |
| ---: | ---: | ---: |
| 0 | 70 | 80 |
| 100 | 160 | 160 |
| 500 | 570 | 590 |
| 900 | 1,460 | 1,300 |

The four installed scenarios passed on x86-64 KVM (128 MiB) and
ARM64 emulation (512 MiB). They covered the same lifecycle checks as
the [earlier pair](native-only.md#private-package-evaluation-1716).
Both architectures passed upgrade, reinstall, reboot and removal
with the native worker absent. The tests checked installed hashes, live
nftables rules and marker cleanup. The two reboot guests also verified
that the boot ID changed. Repeated toggles and
pending-edit refusal passed against release and simplified controls.
The combined candidate refused both actions with an identical runtime
override. An oversized file returned unavailable status. Recovery
refusals preserved evidence until explicit repair. Failed reloads with
new pending edits reported uncertainty and allowed recovery after the
edits were withdrawn.

HTTP reader and writer checks passed in the isolated x86-64 guest.
Chromium passed Enable and Disable at 1366×860 and 390×844, with real
replies and injected lost replies after commit. Each click issued one
write and refreshed status. The existing login-time uci/get denial
remained. Phone coverage uses a Chromium viewport. No physical device
or downgrade test was run.

## Delayed reload through rpcd

In a separate networkless x86-64 guest with the combined pair, bind a
test wrapper over the init script for one call at a time. It records its
PID and start time, sleeps 36 seconds, runs a saved copy of the real
firewall script and records completion. Keep the stock rpcd timeout of
30 seconds. Use a 55-second ubus client deadline. At return and again
40 seconds after launch, read the committed mask, marker, generation,
reload intent, wrapper state and live forward_wan rules. Remove the
wrapper and explicitly request the same action once.

Both calls returned No response after 30.03 seconds. At that instant
the committed mask had changed and the live rule still reflected the
previous setting. The wrapper remained alive. By the second observation
the real reload had finished and live state matched the new mask.
The reload intent and v2 marker remained. One explicit retry reported
success with changed false, advanced the generation and cleared the
intent. The marker stayed after Enable and retired after Disable.
Uninstall restored the initial state.

This bounded delay isolates timeout behavior from configuration size.
The test does not cover a second write while the original reload is
still running. Never infer unchanged state from a transport timeout.
Do not retry writes automatically.

On a fresh guest, repeat the same test with the 87,422-byte simplified
control. Both calls also timed out at 30.03 seconds and live state caught
up by the second observation. The control had already cleared its intent
for both actions and retired the marker after Disable. That bookkeeping
difference matters. Completion of the init script alone does not prove
the dispatcher finished cleanup. These two runs do not identify which
process was signalled or guarantee how another rpcd version behaves.

In a third guest, start enabled and delay Disable the same way on the
combined build. After the delayed reload completed and with intent and
marker still present, explicitly request Enable instead of retrying
Disable. It reported changed true, restored mask 3 and live logging,
cleared the intent and preserved the expected v2 marker. Removal then
restored mask 2 and removed the live logging rule.

## Architecture decision

Keep the simplified C1 implementation for shipping. The smaller private
package warrants further evaluation. Retain the ucode dispatcher for
normal writes, bounded compiled guards, independent v2 restoration and
minimal packaging hooks. Stop trimming the helper for line count alone.

Before considering promotion, establish how to reconcile an outstanding
reload after the owner exits. Compare a delayed successful reload with
an interrupted or failed one. Preserve operator edits, never clear a
newer generation and verify the live rules before declaring recovery.
Coordinate this with the overlapping Disable investigation in #1721.
Keep the 256 KiB Enable and 512 KiB status and Disable split experimental.
The increased allowance helps after UCI expansion but does not bound
the cost of applying a large ruleset. Keep the post-write UI question
in #1720 separate.
