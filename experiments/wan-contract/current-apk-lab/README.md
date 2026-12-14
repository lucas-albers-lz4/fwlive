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
package world and real marker state matched after r2 returned. The run required the private mask and marker assertions, verified two stub
reload records, and exited zero; the guest powered down. The run used a stub reload and did not check nft.

The r2 APK SHA-256 was
`9af4b7dca443443cbedb5a571edca46ef58a2a938568f150195428cbef1e39a2`;
r1505 and r1506 APK SHA-256 values were
`41101861f7d2e4fbddec06c3221b7f238e3b16328b7a4742de062e5441afa1e1`
and `123ed2778e96c9c6532fdef1da35a18688dfd43a171552813d35c833dbf6edab`.
The serial transcript SHA-256 was
`dd7fccc4c8b9cef87b7200b6e94df25c38e7356a3b92ea164e8dec33893104ed`.

## Installed native writer APK

Build the historical `0.1.61-r1610` trial from commit
`0b961ac9f6dcf46dafd88ceb3cd1e0df66710471` with the pinned x86 SDK,
read-only feed cache and SDK volume. That revision predates the regular
feed writer, so its staging script can wire the private entry points:

```sh
sh experiments/wan-contract/current-apk-lab/build.sh --disposable-qemu \
  NEW_OUTPUT_DIR PINNED_FEED_CACHE SDK_VOLUME --installed-layout
```

This staging step changes the copied package's WAN method and pre-deinstall
entry points. It keeps the existing rpcd owner and stock ACLs. Only a
networkless 25.12.5 Q35 guest with the root-owned trial directory can select
the native route. The stock shell captures the selected zone and checks
kernel logging readiness. The native writer revalidates the identity
under its lock before discarding any staged data or committing a change.

Stage `guest-installed.sh`, the r1610 APK and the pinned local r2 app APK
on a read-only fixture volume with `SHA256SUMS`. Mount it at
`/mnt/fixture` in a fresh disposable networkless Q35 guest. After boot,
run `sh guest-installed.sh --disposable-qemu` from that directory and
power down. The test uses local temporary HTTP logins with stock grants.

With KVM, one vCPU and 128 MiB, the guest denied Enable and Disable to
the read-only login. The authorized requests preserved shared UCI staging,
then applied and removed the nft log rule. The package downgrade preserved
the original baseline and the stock package's removal restored it. A
separate r1610 removal invoked native Restore for a named WAN. The final
app, ACL, configuration, APK world and stateless ruleset matched their
initial checks. The guest exited zero and powered down.

The r2 baseline is the pinned local stock variant. The published
`v0.1.61` release uses r1. Package transitions here are between completed
requests. Active native write transitions, unexpected power loss and
public feed activation remain separate checks.

| Artifact | SHA-256 |
| --- | --- |
| r1610 app APK | `3fbcd895b37ef462fcf975380f21082b0493687083c09c871299777d55adbfde` |
| Local r2 app APK | `9af4b7dca443443cbedb5a571edca46ef58a2a938568f150195428cbef1e39a2` |
| Read-only fixture image | `557f27d38049a601e5fe29d9dee5b5f629887969d589577ac87579d4a7b65a43` |
| Guest serial transcript | `50dfe4688cc6e9b63538d9f70d11092d7bad00bd6a22d771741a66f95a518b2d` |

## Check the regular current feed recipe

Build the regular 25.12 package with the pinned SDK. The current recipe
includes the native WAN writer alongside the existing rpcd owner and ACL.
Use the resulting r4 APK and the published v0.1.61-r1 APK in the read-only
Q35 fixture. Run `sh guest-installed.sh --disposable-qemu --feed-package`
from `/mnt/fixture` after the guest exposes the rpcd session object and LuCI
HTTP port. This mode uses the regular package entry points without the
trial's activation directory.

On a one-vCPU, 128 MiB networkless Q35 guest, the regular package passed
the stock HTTP role tests, delegated a legacy marker to the shell, and
refused a change to the selected section between capture and the transaction
lock. Legacy fallback left the native writer directory absent. Native Enable
and Disable created it, preserved shared staging, and applied the expected
rules. The fixture supplied unfinished baseline and generation files, then
verified that Enable removed the temporary records, retained the exact saved
mask, and advanced from the published generation. Downgrade preserved the
baseline, and both stock and native removal restored the saved mask. The
guest restored the published r1 APK, the original
ACL, configuration, package world and stateless rules. It then exited zero
and powered down.

| Artifact | SHA-256 |
| --- | --- |
| Regular x86 noarch r4 APK | `13bebf60cb261fefa3beb22389a68619053a0f145f41a23288dbad0272168d34` |
| Published r1 APK | `8327e67516549c3d2c7a37fa34449010833fe6ec8b383927e0a93e01239a1fa8` |
| Read-only fixture image | `d2249d11b36d87d84dd18d609372a0a9173be6c8f66be998e87553a7d09c2dcb` |
| Guest serial transcript | `447dd162ea6a434d197a255d8a6e543f6f2a67edc2f65275d21e505142a78aef` |

Both SDKs built `c4bfa338aa2fa227457c18e60dba4c2fc847c048` at epoch
`1797272820` and produced the same noarch r4 app and translation APKs. A
one-vCPU, 512 MiB networkless ARM virt guest repeated the eight WAN checks
against published r1, including the stock legacy fallback and the native
pre-deinstall restore. It restored the original app and firewall state
and powered down. This run exercised the WAN writer with the app alone.
The ARM optional Poll runtime was built and inspected separately.

The ARM fixture image SHA-256 was
`8d6376462b194948a857aac1cc2b974effd3fa787b9daa4a638f1597e01fad55`.
The successful serial transcript SHA-256 was
`2c42101d3515f9c7716378a17ab15ca94bc88a75628f91740287aa6b03c66835`.

The regular APK fixture verifies transitions between completed requests.
The active WAN downgrade and removal trials in #1611 used the private APK.
Active upgrade and restart, power loss during a libuci write, and public
feed deployment are outside the regular fixture's scope.

The host lifecycle fixture also commits an operator value before native
read-back. It checks that a successful reload reports a raced commit, that
a failed reload leaves the operator value intact, and that both outcomes
preserve the saved baseline. It checks that the reload runs outside the lock.
