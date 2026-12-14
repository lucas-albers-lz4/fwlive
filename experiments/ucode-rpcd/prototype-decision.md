# Read-only ucode prototype recommendation

[Tracking issue #1496](https://github.com/lucas-albers-lz4/fwlive/issues/1496) · OpenWrt 25.12.5 x86/64 · 2026-12-12

**Keep one owner of the six-method `fwlive` object. Retain the existing
executable plugin and the packaged logging-status path. Prioritize a
bounded poll adapter for the next package experiment.** Keep the other
readers in the lab and keep WAN writes and uninstall together in the
existing helper.

The poll experiments showed the clearest user-facing benefit. In [five sets of unpaced transfers](https://github.com/lucas-albers-lz4/fwlive/blob/fab9b1f4ea1c70e11ddbc9591ea6f404263c8521/experiments/ucode-rpcd-poll/README.md#repeated-unpaced-transfers) from #1517, the native median HTTP fetch took 20 ms in
every set. The shipped shell median ranged from 100 to 135 ms. Those
measurements include guest client startup and idle periods around each
transfer. The no-viewer controls ranged from 8.263 to 15.293 Gbps.
Repeat on an isolated host before drawing a throughput conclusion.

## What the experiments establish

This records a recommendation against master at `8687f6f`. The linked
drafts supply lab evidence. Require independent final-head
review before merging each PR. None of the temporary objects belongs in the feed.

| Area | Evidence | Decision |
| --- | --- | --- |
| Logging status | The [first package candidate](logging-status.md) exercised real UCI and staged state. The [validation record](logging-status-validation.md) covers host input and resource checks. | Preserve the current version selection and fallback. Keep lock-wait coverage when changing the package. |
| Poll and classification | [#1513](https://github.com/lucas-albers-lz4/fwlive/pull/1513) and [#1514](https://github.com/lucas-albers-lz4/fwlive/pull/1514) exercise separate read grants, projection, summaries and ordered results. | Reject an entire malformed batch, preserve ordering and keep partial results out of successful replies. Never add `log.read` to the application ACL. |
| Adaptive polling | [#1515](https://github.com/lucas-albers-lz4/fwlive/pull/1515) expanded the committed shell comparison from 199 to 232 events in [340d7a3](https://github.com/lucas-albers-lz4/fwlive/commit/340d7a30d3e38d2108f4f1c625e3b0cf9a3570ee). [#1517](https://github.com/lucas-albers-lz4/fwlive/pull/1517) demonstrates 500 → 250 → 277 → 500 recovery with scripted timing and faults. [#1518](https://github.com/lucas-albers-lz4/fwlive/pull/1518) stops logd and verifies three failures and recovery with the same HTTP session. | Keep the real outage and scripted recovery as separate tests. The normal guest window is 50 rows and cannot show large-window recovery. |
| Rules | [Partial UCI comparisons and LuCI host checks](README.md#native-uci-failure-evidence-and-selected-reply-1501) cover label provenance, target replacement and poll retry behavior. [#1516](https://github.com/lucas-albers-lz4/fwlive/pull/1516) checks tree cleanup and exact recovery of 18 labels and targets under a real UCI lock. | For the prototype, discard incomplete UCI evidence and retain independent nft labels with empty target maps. Flag UCI input caps as truncation and preserve nft backend error codes. Installed cancellation remains in #1500. |
| DNS and supervision | [#1511](https://github.com/lucas-albers-lz4/fwlive/pull/1511) bounds native lookups. [#1519](https://github.com/lucas-albers-lz4/fwlive/pull/1519) tests the installed local method, admission, restart and stalled input. | Prefer native PTR over a subprocess per lookup where the module is available. Keep the PID namespace reader as a comparison until its target coverage and cost are known. |
| WAN logging | [#1512](https://github.com/lucas-albers-lz4/fwlive/pull/1512) exercises real UCI and measures Enable timing. The reload used an unchanged stock firewall. | Keep the existing writer. Address #1490 and complete #1505 and #1507 separately from read-path activation. |

## Conditions for a poll package experiment

1. **Preserve the public interface.** Compare all six signatures and
   installed grants against the [RPC contract](../../tests/fwlive-rpc-contract.test.js).
   Require application read and separate System Log read on the same
   trusted session. Check WAN write independently. Repeat the real HTTP
   role matrix and legacy source checks under #1502.
2. **Bound the entire request.** Under #1503, bound incoming bytes before
   decoding, rows, individual fields, the serialized response and elapsed
   time. The host classifier contract
   caps input and reply at 4 MiB each. The disposable guest sample caps
   the encoded payload at 64 KiB, excluding the JSON-RPC envelope. Neither
   check limits the incoming ubus buffer before decoding.
   Demonstrate admission and recovery after in-flight read failure.
3. **Share feedback across requests.** The guest dispatcher keeps state
   in memory. An executable worker needs a shared state owner. Exercise
   overlapping completions, disabled mode, clock failure, restart, hot DNS
   suppression and recovery with the same retained cap. Never count failed
   reads as healthy samples.
4. **Compare the installed candidate.** Repeat CPU, RSS, latency and
   forwarding comparisons on an isolated host and a low-memory target.
   Exercise install, upgrade, restart, downgrade and removal. Check the
   supported feed releases and keep a tested rollback to the current
   owner. Restore and compare the pre-test WAN state on each guest.

## Remaining worker and write decisions

For #1500 and #1504, compare kernel and module availability, installed
size and memory cost. The [lifetime experiment](../ucode-rpcd-pidns/ucode-lifetime.md)
shows that a client timeout alone can leave work running. Keep an outer
deadline and bounded admission even when restart cleanup succeeds. The
DNS fixture has its own two slots and an injected hot flag. Verify shared
capacity, real load feedback and failure replies before activation.

For #1505, replay concurrent staging, zone identity changes, reload
failure and rollback across install, upgrade, downgrade and uninstall.
Preserve the saved marker and later operator edits. Compare the committed
mask, pending delta and restored firewall state after every transition.

## Package prototype decision on 2026-12-13

The prototype now uses the serialized collector and dedicated poll slots in
private current-target APKs. The two older targets use the same capture
budget behind the native guard and stock legacy source selection in
separate private IPKs. All builds retain one executable owner and the
existing grants. These are staging recipes for disposable guests. The
feed and release workflow continue to use their existing package paths.

| Stage | Verified candidate | Activation evidence still needed |
| --- | --- | --- |
| Current poll | The serialized collector and native libubus reader matched stock JSON. The native route adds a target ABI and reply-schema dependency and showed no consistent memory benefit. The serialized APK verified HTTP grants, outage feedback, cleanup and downgrade. A separate installed run held logd paused until the 5.02-second failure and recovered in the same session. The synthetic cap also passed with the dedicated slots in the r1503 APK. [Reader comparison](https://github.com/lucas-albers-lz4/fwlive/pull/1569), [first APK](https://github.com/lucas-albers-lz4/fwlive/pull/1571), [admission](https://github.com/lucas-albers-lz4/fwlive/pull/1572), [byte cap](https://github.com/lucas-albers-lz4/fwlive/pull/1575) | Verify supported architecture builds and resource budgets. Compare the public owner and package paths across upgrade and downgrade. |
| Legacy poll | Installed 23.05.5 and 24.10.8 kept the stock System Log grant and returned the typed live-source error at 5.02 seconds, then recovered in the same session. Guarded lab IPKs passed upgrade, direct-worker cleanup and downgrade, including a bounded regular-file fixture on 24.10.8. [Legacy deadline](https://github.com/lucas-albers-lz4/fwlive/pull/1574), [owner cleanup](https://github.com/lucas-albers-lz4/fwlive/pull/1576), [legacy IPKs](https://github.com/lucas-albers-lz4/fwlive/pull/1580) | Validate the production package recipes and deployed feed dependencies across supported architectures. The regular-file fixture covers a bounded wait. |
| Rules and PTR | The current Q35 fixture uses the stock RPC names and grants. Default replies matched stock, a completed nft failure preserved UCI labels and targets, and both deadlines released pinned namespaces and slots. The opt-in outer guard also cleared both live chains on normal rpcd stop. [Installed deadlines](https://github.com/lucas-albers-lz4/fwlive/pull/1578), [stop and view checks](https://github.com/lucas-albers-lz4/fwlive/pull/1581) | Keep the last Rules snapshot on a full request expiry and preserve successful partial replies. Recheck installed transport behavior before choosing a Rules API for activation. Verify older worker targets and embedded cost. |
| WAN writes and removal | The shown writer uses a single native transaction for private Enable, Disable and Restore. The installed HTTP fixture preserves stock split roles. The applied variant verifies private nft rules before acknowledging, and an actual dedicated test APK dispatches one private restore per removal. Failed stub reload retains the retry marker. [Response parity](https://github.com/lucas-albers-lz4/fwlive/pull/1570), [HTTP fixture](https://github.com/lucas-albers-lz4/fwlive/pull/1573), [applied rules](https://github.com/lucas-albers-lz4/fwlive/pull/1577), [test APK lifecycle](https://github.com/lucas-albers-lz4/fwlive/pull/1579) | The stock shell still owns production mutations and removal. The native writer needs concurrent-operation guarantees, actual fwlive hook integration, marker compatibility and rollback under applied reloads before that changes. |

The 96 MiB and 128 MiB Q35 runs included four observed concurrent workers.
At 64 MiB the prepared guest lost stock services before the workload. The
lab establishes no 64 MiB runtime result. [Mixed-workload runs](https://github.com/lucas-albers-lz4/fwlive/pull/1568)

Keep representative embedded measurements and WAN lock duration under
#1500 and #1507.

## Integrated lab and release scope

[#1585](https://github.com/lucas-albers-lz4/fwlive/pull/1585) verifies the
integrated x86/64 r1504 with one installed owner, separate poll and peer
admission, and an optional resolver module. It verifies the installed
authorization, partial Rules data, peer cleanup and downgrade in a
networkless 25.12.5 guest. [#1583](https://github.com/lucas-albers-lz4/fwlive/pull/1583)
records the captured full-expiry reply and the Rules-only declaration that
preserves the prior snapshot. The [Chromium follow-up](https://github.com/lucas-albers-lz4/fwlive/pull/1587)
tests the rendered label and the timed retry through the exact packaged
view and captured replies. #1500 remains the worker acceptance record.

The [current ARM64 APK](../ucode-rpcd-poll/package/integrated/README.md#arm64-smoke)
uses the same worker sources, grants and package version. A networkless
ARM virt boot verifies install, local HTTP Poll and Rules, both optional
resolver states and downgrade. This extends current target coverage.
The Q35 fixture remains the proof for all installed roles, in-flight
worker lifetimes and deadlines.

[#1586](https://github.com/lucas-albers-lz4/fwlive/pull/1586) verifies actual
staged fwlive APK pre-deinstall dispatch. The [applied fw4 follow-up](https://github.com/lucas-albers-lz4/fwlive/pull/1588)
combines that package path with private nft verification and retry after a
controlled stub failure. #1505 tracks the decision to ship the native WAN
writer and its package lifecycle. #1507 tracks physical lock and reload
timing separately.

The release sequence remains bounded current poll first. Qualify the
actual feed package with its regular install, upgrade, restart and rollback
paths before enabling the reader on a supported target. Measure CPU, peak
memory, latency and forwarding on representative low-memory hardware.
Rules and PTR activation and WAN write activation each need their own
package decision using the corresponding experiment results.
