# Private applied-fw4 check through the installed HTTP owner

This lab-only experiment extends the private installed-owner fixture. It is
not an installed writer, a package hook, or a production applied-state gate.
Use only an isolated 25.12.5 x86/64 Q35 guest with no external network,
console access, the pinned r2 candidate and nft/fw4 available. The initial
guest firewall and its UCI file are not modified. The harness temporarily
bind-mounts the RPC executable and creates two rpcd logins; discard the
guest after a failed or interrupted run.

Build the namespace binaries using the 25.12.5 SDK. Mount `experiments/`
read-only at `/src` and an empty directory at `/out`, then run
`/src/wan-contract/guest-applied-build.sh` with the SDK root as the working
directory. It builds the existing bounded PID-namespace reader with a fixed
path and 60-second lab limit, plus the fixed mount/network namespace launcher.
The prototype also ran with host-built static x86/64 binaries; neither is a
package artifact. Kernel namespace configuration and permissions are required.

Build the fixture archive with `sh experiments/wan-contract/guest-rpc-bundle.sh`,
record its digest and transfer it and the two binaries to the guest. Create
root-owned mode-0700 `/tmp/fw1505-rpc`, extract the archive there, copy the
binaries into it as `applied-reader` and `applied-ns`, make them root-owned
mode 0700, then run:

```sh
cd /tmp/fw1505-rpc
sh guest-rpc-overlay.sh --disposable-qemu --applied
```

The reader starts the fixed worker as PID 1 in a disposable PID namespace.
The launcher creates separate mount and network namespaces and makes mount
propagation private. The worker bind-mounts its own empty runtime directory
and the private UCI fixture in that mount namespace. Because the private
runtime directory hides the guest ubus socket, fw4 reports an unavailable
ubus connection and renders without live interface state. The isolated
network namespace has no external interfaces. Only its nft ruleset changes.

The private fixture has a benign named `fwlive_applied_canary` rule. For
an Enable, Disable or restore that changes UCI, the transaction releases its
lock and waits for the worker. The worker checks and applies the valid fixture,
then verifies both the canary rule and the expected WAN forward log-prefix
count in the actual private nft chains before acknowledging success. The
adapter verifies the same condition for a successful no-op. A controlled
negative case removes the canary from the private nft state, without submitting
malformed firewall input; a no-op Enable must return an error. A later Disable
and Enable restore the canary and verify the expected log-rule counts.

The HTTP calls use the unchanged stock reader and writer ACL roles. Cleanup
checks the original executable, six signatures, native status, live config and
ACL hashes, real WAN marker state and the initial-namespace stateless nft
ruleset. This is structural applied-rule evidence in the private namespace;
it is not packet-delivery proof, a real service reload against the guest's
firewall, actual prerm execution, or package upgrade/uninstall evidence. The original applied callback uses a single request and response file; source
inspection limits its contract to one request at a time. The separate
per-request variant below has no general crash-replay contract. A post-check change can invalidate the observed state; the checked
rule and namespace are not a general verification of all firewall behavior.

A separate future package-hook test should pin the installed package and
intercept only its fixture-owned hook dispatch in a fresh guest, invoke the
same private transaction writer, and verify install/reinstall/upgrade/removal
ordering and marker state. It must not redirect the real package hook to the
live firewall or treat the private restore call here as an uninstall proof.

## Disposable guest observation

A fresh networkless 25.12.5 Q35 guest (one vCPU, 128 MiB) passed the full
applied-mode harness after rebase onto `ca57545`. The fixture archive SHA-256
was `628339a7d175b2e74f64c67582968c365bb0f3b282547b58f71c2d5df53b1738`.
The host-built static reader and namespace launcher used by that run had
SHA-256 `d1c6213c72a54e3150ffe081c3e7b0c8ad6aaa2b054f0b50ea02b366a4379ccc`
and `eda0adbfbce6f0e170e330010bb06808b5f45f92d166953fa7203eddc4c6da9c`,
respectively. Both were built from the sources named above.

The stock read-only role was denied both writes. The writer's private
Enable/Disable/Enable returned only after log counts 1/0/1 with the canary
present. Removing the canary from the private nft chain made a no-op Enable
return an error; subsequent Disable/Enable re-established the expected 0/1
counts and the same transaction restored the private baseline with count 0.
The serial transcript includes the actual nft chain output. The original
guest stateless nft listing and filesystem/configuration checks matched after
cleanup, and the guest powered down cleanly. A fresh ordinary-mode run with
the same archive also passed. These observations have the isolation and
coverage limits described above.

After review hardening, a fresh applied-mode guest and a separate ordinary-mode
guest both passed and powered down. The applied run requires a successful nft
listing before asserting canary absence and publishes the control response by
atomic rename. The SDK compiler selection refuses an ambiguous match. The
ordinary HTTP timeout remains five seconds; the applied-mode timeout is 20
seconds. The retested fixture archive SHA-256 was
`0d5264053be8132ea0badfc584f5605f9e766b83849f9f23267d8ac348fbb4f9`.


## Scoped overlap checks

Two additional modes use the same private guest and stock HTTP authorization
checks. `--concurrent` pauses an authorized Enable after its commit and lock
release, stages an unrelated LAN option in the private UCI delta, and resumes
the applied check. It compares the committed config, baseline, generation and
pending delta byte for byte, verifies the actual private nft canary and WAN
log rule, and removes only its own staged change before the ordinary cleanup.
The test independently acquires the fixture lock at the pause; it does not
measure lock wait or hold duration.

`--writers` selects a fixture-only callback variant whose request and reply
files live in separate private directories. With the first authorized Enable
paused in its applied callback, a second authorized Disable commits a later
generation and queues its own callback. The worker validates the current
private nft state for each request. The earlier Enable reports failure when
its requested applied state is no longer current; the later Disable reports
success only after the canary and off-state rule count are checked. A later
Enable and private restore check recovery. This is one orchestrated ordering,
not proof for every interleaving, worker crash, timeout, or packet path. The
variant is lab-only and does not change the installed package or stock ACL.

Fresh networkless 25.12.5 Q35 guests passed `--concurrent`, `--writers`, and
`--applied`, each exiting zero, restoring the checked stock state, and powering
down. The common fixture archive SHA-256 was
`a3fedf4f0e4149a5e893ca76bf742ee908f720af6e0695dfd1d91d851428f767`.
The respective serial transcript SHA-256 values were
`872570e80ca2199c3200c1b4142fa720a3068ad01c57dbab59db511c1d8a457a`,
`b992e2202ac165428172ff317990dfc11d4a0486024baee4b3d63022b90770c2`, and
`13ed7978b6c29d9f55f0f6f9503e88b90c18246994931f835f003b5766b7231c`.
