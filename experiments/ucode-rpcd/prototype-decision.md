# Read-only ucode prototype recommendation

[Tracking issue #1496](https://github.com/lucas-albers-lz4/fwlive/issues/1496)

**Keep one owner of the six-method `fwlive` object. Retain the existing
executable plugin and the packaged logging-status path. Advance the
bounded serialized Poll reader as the first activation candidate on
OpenWrt 25.12.5.** Keep Rules and PTR in the lab. Keep WAN writes and
uninstall together in the existing helper while qualifying a native writer.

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

Keep mixed-workload measurements under #1496 and WAN lock duration under
#1507.

## Installed prototype evidence

The lifecycle checks below are merged, including the legacy x86/64
Rules and PTR stop replay and the legacy ARM64 Poll recovery replay.

| OpenWrt target | Verified private Poll candidate | Rules and PTR coverage |
| --- | --- | --- |
| 25.12.5 x86/64 | The current APK verifies stock HTTP roles, bounded capture, admission, service stop and rollback. The r1503 and r1504 upgrade and rollback wait for an explicit rpcd stop and worker drain before package replacement. [Integrated APK](https://github.com/lucas-albers-lz4/fwlive/pull/1585), [drained transitions](https://github.com/lucas-albers-lz4/fwlive/pull/1590) | Installed peers verify ordinary and partial Rules replies, optional PTR, independent deadlines and recovery after service stop. [Installed deadlines](https://github.com/lucas-albers-lz4/fwlive/pull/1578), [peer stop](https://github.com/lucas-albers-lz4/fwlive/pull/1581) |
| 25.12.5 armsr/armv8 | The integrated APK verifies installation, same-session Poll authorization and rollback on ARM virt. [ARM64 smoke](https://github.com/lucas-albers-lz4/fwlive/pull/1589) | Local HTTP smoke covers Rules and verifies PTR in both optional resolver states. The full in-flight peer lifecycle evidence is from x86/64 Q35. [ARM64 smoke](../ucode-rpcd-poll/package/integrated/README.md#arm64-smoke) |
| 23.05.5 and 24.10.8 x86/64 | The legacy IPKs preserve stock source grants and verify service-stop cleanup and rollback. The configured-file fixture is on 24.10.8. A separate installed overlay verifies live source deadlines on both releases. [Legacy IPKs](https://github.com/lucas-albers-lz4/fwlive/pull/1580), [live source deadlines](https://github.com/lucas-albers-lz4/fwlive/pull/1574) | Private overlays verify role denial, deadline cleanup and same-session recovery. The service-stop follow-up verifies release of the original slots and fresh-session recovery on both releases. [Installed peers](https://github.com/lucas-albers-lz4/fwlive/pull/1592), [service-stop check](https://github.com/lucas-albers-lz4/fwlive/pull/1594) |
| 23.05.5 and 24.10.8 armsr/armv8 | Private IPKs verify live Poll through each release's stock legacy source grants. Follow-up guest runs verify live worker cleanup on service stop, fresh-session recovery and the 24.10.8 configured-file lifecycle. [Live Poll](https://github.com/lucas-albers-lz4/fwlive/pull/1591), [lifecycle check](https://github.com/lucas-albers-lz4/fwlive/pull/1595) | The installed legacy peer overlays were tested on x86/64. |

Playwright verifies that the staged Rules declaration retains the visible
snapshot after status 5 and applies the partial reply on retry. A separate
Playwright test models `poll_busy`, verifies the rows survive the busy
reply and observes recovery through the normal poll timer. [Rules expiry](https://github.com/lucas-albers-lz4/fwlive/pull/1587) · [Busy recovery](https://github.com/lucas-albers-lz4/fwlive/pull/1593)

For WAN writes, the private native writer verifies real staged fwlive APK
pre-deinstall dispatch, applied nft state and retry after a controlled
stub failure. The shipped shell writer keeps ownership of both mutation
and uninstall. [Package hook](https://github.com/lucas-albers-lz4/fwlive/pull/1586) · [Applied rules and retry](https://github.com/lucas-albers-lz4/fwlive/pull/1588)

## Public package qualification

1. Qualify the current serialized Poll reader in the actual feed recipe.
   Compare all six RPC signatures, split session grants, source routing
   and exact rollback across supported package targets. Establish how
   the production package drains active work when replacing files.
2. Measure CPU, peak memory, latency and forwarding on disposable QEMU
   guests. Reuse the one-vCPU 96 MiB and 128 MiB profiles from the
   mixed-workload tests and compare the installed candidate with stock
   under the same load. Legacy targets keep their current source selection.
3. Keep Rules and PTR activation under #1496 until the installed reader
   and resource budget pass the intended package targets. Qualify the
   WAN writer and uninstall as one change under #1505. The WAN lock and
   reload timing matrix is tracked in #1507.
