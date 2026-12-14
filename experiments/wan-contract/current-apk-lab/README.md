# Staged fwlive APK private WAN hook

This lab copies the current actual `luci-app-fwlive` recipe into a new scratch
package. It retains the recipe's install contents, ACL, and action guards, and
replaces only the guarded restore dispatch with the fixed private lab hook.
The staged release numbers 1505 and 1506 are unsigned fixture artifacts, not a
feed, release, or production package. The hook checks the disposable Q35 board
and 25.12.5 release, then uses the same root-only private writer and stub reload
as the other WAN fixture. The fixture has no access to a live UCI selection.
The live package recipe and ACL are not edited.

Build with the pinned offline SDK and its warmed cache:

```sh
sh experiments/wan-contract/current-apk-lab/build.sh --disposable-qemu \
  /tmp/new-output-dir /tmp/fwlive-1562-sdk.8dtWbd \
  fwlive-poll-budget-1562_openwrt_sdk_x86_64_25_12_5
```

Record both APK hashes; inspect their `package-*.adb.txt` to verify the actual
pre-deinstall body and package identity. Build output must remain private. On a
fresh networkless 25.12.5 Q35 guest with the verified official r2 APK installed,
create `/tmp/fw1505-hook-lab` root-owned mode 0700, unpack the output of
`guest-bundle.sh` there, set `hook` mode 0700, and place the independently
verified r2, r1505 and r1506 APKs alongside. Run `sh guest-run.sh
--disposable-qemu SHA_R2 SHA_R1505 SHA_R1506` from that directory. Discard the
guest after failure or interruption. The harness pins file ownership, guest
identity, package hashes, original ACL and six signatures. Its private fixture
checks the real APK upgrade, downgrade and pre-deinstall actions and reinstalls
r2 before checking the original files and RPC state.

This proves package dispatch only with a deliberately staged hook and a stub
reload. It does not establish applied nft behavior, packet delivery, real
service reload, operator recovery on a router, or a production integration.

## Disposable observation

A fresh networkless 25.12.5 Q35 guest ran the staged current fwlive APKs
through r2 → r1505 → r1506 → r1505, then removed r1505 and reinstalled r2.
The upgrade and downgrade preserved the private marker, generation, config and
reload record; actual pre-deinstall ran exactly one private native restore.
The original package hashes, ACL, six signatures, status, configurations,
package world and real marker state matched after r2 returned. The guest
exited zero and powered down. The run used a stub reload and did not check nft.

The r2 APK SHA-256 was
`9af4b7dca443443cbedb5a571edca46ef58a2a938568f150195428cbef1e39a2`;
r1505 and r1506 APK SHA-256 values were
`4c4ee7a80e27dfdf97e66dc57d73b244168f0354a0c4d06cb7b441a50be37b49`
and `2ccbb92fa4a962992553f9afc6d5fe965e845f0258c321fdbf3db4710857f45b`.
The serial transcript SHA-256 was
`af2f831beb0c05af155434c8c9208e5abc0ad90b637ddc2e45fdbb770cc42d71`.
