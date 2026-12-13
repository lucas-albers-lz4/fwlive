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
