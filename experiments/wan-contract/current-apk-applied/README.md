# Staged fwlive APK with private applied fw4

This combines the staged current-package hook fixture with the isolated
[applied-fw4 worker](../guest-applied-rpc.md). The actual staged fwlive APKs
keep their stock guards and ACL, and their fixed lab hook calls the same native
transaction against a root-owned private UCI fixture. The worker's private
mount, network and PID namespaces have no external interfaces or live ubus
socket. It checks and applies the fixture using fw4 and verifies the canary and
WAN log-rule count in the private nft chains before acknowledging a change.
The additional `snapshot` control reads those chains independently.

The real APK upgrade and downgrade preserve private marker and on-state. A
real pre-deinstall restores the private baseline and off-state. A second removal
uses the existing controlled `fail` reload stub, then checks that the retry
marker remains and the private nft rule is still on. A later real removal calls
the writer once again using the applied callback, clears the marker and verifies
the off-state. The failure is deliberately injected at the stub; it is not a
proof of real fw4 failure handling. The package hook remains best-effort.

Use the [current-package build and guest setup](../current-apk-lab/README.md),
but stage the archive from this directory's `guest-bundle.sh` in the same
root-owned `/tmp/fw1505-hook-lab` directory. Add the two root-owned executable
binaries built using `guest-applied-build.sh` as `applied-reader` and
`applied-ns`, then run this directory's `guest-run.sh` with the same three APK
hash arguments. The harness pins the previously observed binary hashes and
refuses pre-existing private namespace paths. It checks the stock package,
ACL, RPC status/signatures, configurations, marker and initial namespace nft
ruleset after restoring r2. A failed run preserves its private fixture and the
guest must be discarded. This is a networkless disposable Q35-only experiment;
packet delivery, live service reload, production package integration, crash
recovery and other releases remain unproven.

## Disposable observation

A fresh networkless 25.12.5 Q35 guest passed with the hardened staged r1505
and r1506 APKs from the preceding fixture. It observed private WAN log-rule
counts 0 → 1 → 1 across setup and package transitions, 0 after removal, then
1 → 1 across the injected stub failure, and 0 after the retry. Each snapshot
also checked and recorded the private named canary. Three package removals
made three native restore calls; the reload record count was five, including
both enables, one successful restore, the stub failure and the retry. Stock
checks matched and the guest exited zero and powered down.

A matching source archive snapshot SHA-256 was
`4e7ef9f2504b6a2b78e1cde3610a5a3a74715d6d1168c5fe3880978d523013b1`;
the mounted fixture image SHA-256 was
`b75464b81704dedd88fe31acb00a563804138cf519266e8c5d1914edb9373b31`,
and the guest serial SHA-256 was
`cecfd93d808c5f24843159a2c246bf1b2ce940628b8d366537d0d2ea65c3782b`.
The r1505/r1506 APK and baseline r2 hashes are recorded in the preceding
fixture. The host serial contains the actual nft chain snapshots.
