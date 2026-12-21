# WAN reload admission and application order (#1726)

From the repository root run
`TLA2TOOLS_JAR=/path/to/tla2tools.jar bash experiments/wan-contract/formal/check.sh`.
Use the same TLC 1.7.4 jar as scripts/formal-tlc.sh. The runner verifies the
digest and checks the exit code and diagnostic for every negative control.
Run locally on the experiment branch. No package or CI changes.

## Admission

WanReloadLifecycle starts with one live worker. Exit can occur before
spawn, during a wait, while applying, or after completion. A timeout
represents crossing a diagnostic threshold. Time, worker exit and reload
progress have no fairness assumption. Only a continuously available
observation must eventually be recorded. CanRetry checks whether the
next explicit request becomes eligible once both worker and reload are
gone. Oppose tests admission only, with the other slot initially free.

| Policy | TLC result |
| --- | --- |
| slot (also diagnostic-only timeout) | A request can enter after worker exit while the child still waits. This violates the stronger no-overlap goal. |
| expire | A timeout releases admission while the first worker still owns the action. |
| refuse | Permanent refusal loses progress even after completion. |
| worker | If the worker exits first, it cannot report the child's completion. |
| global | One shared slot prevents the opposing action. |
| witness | All checks pass in 52 states assuming reliable independent evidence that the old operation can no longer apply. |

The witness is hypothetical. The directory lock in
[reload-admission.uc](../dispatcher/reload-admission.uc) has close-on-exec
semantics. Its release tells us about the owner alone. The witness also
covers exit before spawn. A worker-written success file cannot do that.

## Does overlapping admission imply a stale write?

WanReloadOrder asks a narrower question. Two different desired rulesets
represent successive intents. The first reload may fail without effect
or succeed. After the newer one succeeds, can a late older operation
replace it? No further writers, compensation, partial changes, asynchronous
hooks or retries are modeled. This checks safety even if either reload stalls.

* Parallel application fails when an old snapshot applies last.
* Serialized application with cached input fails when an old queued
  invocation acquires the lock last and uses stale input.
* Serialized read through application with fresh input passes in 20 states.
  Either the old invocation finishes first or it reads the new intent.

## Decision and guest checks

Keep per-action slots and diagnostic-only deadlines for now. Avoid
reclaiming live slots, automatic retry and rollback on elapsed time.
The existing owner-death guest runs paused nft after input capture.
They exercised a second explicit request while the previous reload still
held the fw4 lock. The second application waited and the latest intent
won for all four action orders with late success and failure on x86-64
and ARM64. That exercises only one ordering.

The worker negative control specifically requires a finished child
(AfterFinish), so exit before spawn cannot satisfy the test on its own.

### Reversing the order on OpenWrt 25.12.5

Use a disposable guest with the [bounded package](../owner-readiness.md).
The first x86-64 probe delayed entry to /sbin/fw4 and terminated the
owning worker. A nonblocking probe of /var/run/fw4.lock succeeded. The
second request still timed out. Tracing showed its init script waiting
in flock 1000. The firewall init script uses procd and rc.common takes
the service lock before invoking fw4. In the guest fw4 start function,
a separate lock surrounds rule generation, nft application and includes.
A free fw4 lock alone cannot establish that the operation is finished.

To exercise the opposite ordering, the lab paused the first firewall
reload at entry to rc.common before either lock, then terminated its
verified ucode owner. The caller reported an unknown outcome with
intent retained. An explicit opposite request completed and retired
the intent. Only then did the lab release the delayed invocation.
The lab captured both nft inputs with a forwarding wrapper and compared
their bytes, checked live forward_wan logging, baseline and intent, and
compared generation and committed configuration before and after release.

Both orders (Enable then Disable and Disable then Enable) produced
byte-identical newer and delayed nft inputs on x86-64 KVM and emulated
ARM64. The live rule, baseline, configuration and generation checks held.
These were local instrumented runs on the private 81,449-byte APK.
The runner here reproduces the models only. Asynchronous hooks and
operator edits require separate coverage. Keep recovery evidence when
the outcome is unknown. Neither model establishes wall-clock bounds,
protection against repeated owner deaths or equivalence to OpenWrt.
Existing rollback proofs remain separate.
