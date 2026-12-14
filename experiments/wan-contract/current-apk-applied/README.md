# Staged fwlive APK with private applied fw4

This combines the staged current-package hook fixture with the isolated
[applied-fw4 worker](../guest-applied-rpc.md). The actual staged fwlive APKs
keep their stock guards and ACL, and their fixed lab hook calls the same native
transaction against a root-owned private UCI fixture. The worker's private
mount, network and PID namespaces have no external interfaces or live ubus
socket. It checks and applies the fixture using fw4 and verifies the canary and
WAN log-rule count in the private nft chains before acknowledging a change.
The additional `snapshot` control reads those chains independently.

The first Enable is interrupted after its private UCI commit. The staged
adapter retries the reload against the same committed configuration. A
private nft snapshot records the log rule absent before the retry and
present afterward.

The real APK upgrade and downgrade each preserve the private marker. The
private nft state is sampled before the pair and after the downgrade. A
real pre-deinstall restores the private baseline and off-state. A second removal
uses the existing controlled `fail` reload stub, then checks that the retry
marker remains and the private nft rule is still on. A later real removal calls
the writer once again using the applied callback, clears the marker and verifies
the off-state. The failure is deliberately injected at the stub; it is not a
proof of real fw4 failure handling. The package hook remains best-effort.

Use the [current-package build and guest setup](../current-apk-lab/README.md),
but stage the archive from this directory's `guest-bundle.sh` in the same
root-owned `/tmp/fw1505-hook-lab` directory. The recorded guest used host-built
static x86/64 binaries, built from the repository root with Ubuntu GCC
13.3.0 (`13.3.0-6ubuntu2~24.04.1`) and its host static libraries:

```sh
cc -static -Os -Wall -Wextra -Werror -std=c11 \
  '-DNFT_PATH="/tmp/fw1505-rpc/applied-ns"' -DDEADLINE_MS=60000 -DMAX_BYTES=65536 \
  experiments/ucode-rpcd-pidns/read-nft.c -o applied-reader
cc -static -Os -Wall -Wextra -Werror -std=c11 \
  experiments/wan-contract/guest-applied-ns.c -o applied-ns
sha256sum applied-reader applied-ns
```

The required hashes, checked by the guest, are
`d1c6213c72a54e3150ffe081c3e7b0c8ad6aaa2b054f0b50ea02b366a4379ccc`
and `eda0adbfbce6f0e170e330010bb06808b5f45f92d166953fa7203eddc4c6da9c`,
respectively. A different compiler or static library may produce different
hashes; the SDK build documented for the related fixture is not the pinned
binary used here. Put the matching root-owned binaries alongside the archive
contents, mode 0700, then run this directory's `guest-run.sh` with the same
three APK hash arguments. The harness refuses pre-existing private namespace
paths. It checks the stock package,
ACL, RPC status/signatures, configurations, marker and initial namespace nft
ruleset after restoring r2. A failed run preserves its private fixture and the
guest must be discarded. This is a networkless disposable Q35-only experiment;
packet delivery, host-namespace firewall reload, production package integration,
power-loss recovery and other releases remain unproven.

## Original staged-package observation

A fresh networkless 25.12.5 Q35 guest passed with the hardened staged r1505
and r1506 APKs from the preceding fixture. It observed private WAN log-rule
counts 0 → 1 before the package transition pair, 1 after the pair, 0 after
removal, then
1 → 1 across the injected stub failure, and 0 after the retry. Each snapshot
also checked and recorded the private named canary. Three package removals
made three native restore calls; the reload record count was five, including
both enables, one successful restore, the stub failure and the retry. Stock
checks matched and the guest exited zero and powered down.

The archive was extracted and all nine inputs compared byte for byte with the
rebased sources. Its SHA-256 was
`3ed935487aaa7b6890693a35f2ef003a696710953cbea7ed25ce6f55fa99e315`;
the mounted fixture image SHA-256 was
`801d8029c26923ea13dbe4143b7286f0efec6d041b8ed721bf3b16062a5ce961`,
and the guest serial SHA-256 was
`4087ec5e99f1f77bc4eef5f0fbb429d77f96f7e3514336e0bf9303e9d24ae9d1`.
The r1505/r1506 APK and baseline r2 hashes are recorded in the preceding
fixture. The host serial contains the actual nft chain snapshots.

## Reload-intent replay observation, 2026-12-14

The staged APK run observed the private WAN log-rule count at zero after
the interrupted UCI commit and at one after the installed adapter retried.
The config and baseline hashes matched across that retry. Actual package
removal retired the baseline and reload intent after successful restore.
The injected failure preserved the baseline and reload intent while the private nft log rule
was present. A second removal applied the off state and retired both
files. The guest restored the stock r2 owner, signatures, status, ACL,
firewall, network, markers and package world before powering down.

The replay image SHA-256 was `594131bab69a9e321dd005f34b5d9ea64482f8ee791180347d8d874eb82fd15b`.
The serial transcript SHA-256 was `8a71d2d16bb099f1109c1e49240b2f3cbb154c40084e684f2232033802fcfea2`.
