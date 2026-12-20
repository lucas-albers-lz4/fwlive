# WAN logging across private C1 APK transitions

This test covers the [WAN recovery boundary](../../developer/ucode-rpc-validation.md#wan-recovery-boundaries-for-the-next-luci-cut)
in #1664. It exercises the real OpenWrt 25.12.5 package manager, rpcd,
UCI, firewall4 and nftables with two local builds of the mandatory pair.
They use the C1 dispatcher from #1662. The public feed uses different
packaging. This test makes no release or performance qualification decision.

## Inputs and replay

| Private feed | fwlive commit | luci-app-fwlive | luci-lib-fwlive |
| --- | --- | --- | --- |
| Older | `02cd571fb4ff7258fa22e2708774be3ddf734509` | 0.1.67-r1 | 1-r6 |
| Newer | `53d61c493d0f36c52aea1b2d6355ff682d1bd88d` | 0.1.68-r1 | 1-r7 |

The two `scripts/upstream-cut.sh --local-native` exports used the same
Spanish translation source for the SDK builds. A byte comparison found
only the changed source stamp, app version (Makefile and `APP_VERSION`),
library release and minimum dependency version. This tests package
dispatch and marker compatibility across version changes. It cannot
prove compatibility with a different WAN implementation.

Use the [host tools, images and base archives](../issue-1623-installed-rpc.md)
and the archived private feeds. Each feed root contains
`fwlive-feed.rsa.pub` and `25.12/all/` with its signed index and APKs.
The [x86](x86_64.sha256) and [ARM64](aarch64_generic.sha256) manifests
pin the exact inputs staged for each boot. A new signing key or rebuild
requires fresh pins and evidence. Run from the repository root with a
private parent directory for results. Keep raw serial logs private.

```sh
runner=experiments/wan-contract/c1-apk.py
python3 "$runner" --kvm x86_64 "$X86" "$XBASE" "$OLDER" "$NEWER" "$RESULTS/x86"
python3 "$runner" aarch64_generic "$ARM" "$ABASE" "$OLDER" "$NEWER" "$RESULTS/arm"
```

The [driver](../../../experiments/wan-contract/c1-apk.py) checks the
copied image and fixture against the pins before boot. It records the
command, driver and guest hashes, input manifest and serial output.
The [guest](../../../experiments/wan-contract/c1-apk-guest.sh) runs on a
fresh overlay with a read-only fixture and no NIC. It verifies the
OpenWrt base index, rejects each private index before adding its key to
a temporary key directory, then verifies the signed index. Each APK
operation uses local inputs with networking disabled.

Both packages are requested at exact versions so the downgrade also
moves the library. Same-version reinstall targets the app alone.
The guest compares simulated and applied package actions, installed
versions and architectures, APK world and registration after rpcd restart.
Writes use local root ubus. [HTTP grant and refusal checks](../issue-1667/installed.md#functional-observations)
are separate.

## Archive checks

The new SDK builds produced byte-identical noarch apps and Spanish
catalogs across architectures. Both private indexes passed `apk verify`
with their individual keys and failed with an empty key directory.
Regenerating an unsigned index over each archive gave the same four
package records as the signed index. Each index covers the app, both
architecture libraries and the separate Spanish catalog. Catalog hashes
are `c23087708353acfd9cf68a35223c8dc4163725a6b77c21c95e8ec2a6978f3f9b`
(older) and `3bf4154b234233864e6564b01b130acaa22f17110d7690f0b3f55b9707274679`
(newer). The guest receives only the app and matching library from
each private feed.

On both targets, manual negative checks replaced the raw image or
appended a byte to one input at a time. The older key, older library,
newer index, newer app and base resolver each failed the host pin
check before fixture creation. CI checks the path maps and manifest
shape, and rejects synthetic archives without booting QEMU.

## What the guest checks

The saved mask is 2 on the stock anonymous WAN zone. Enabling sets
bit zero, writes a bound v2 marker for mask 2 and adds the forward log
rule. Disabling restores mask 2 and removes the marker and rule.
The guest checks the committed firewall bytes, UCI changes, marker,
generation and the live `forward_wan` chain independently.

| Operation | Required outcome |
| --- | --- |
| Upgrade, reinstall and downgrade with an unrelated staged edit | App post-upgrade runs on each replacement. No pre-deinstall runs. Mask 3, marker, generation, applied rule and pending delta bytes survive. Reverting the fixture edit permits removal to restore mask 2. |
| Upgrade and reinstall without staging, then remove | The newer app restores the older app's baseline. |
| Downgrade without staging, then remove | The older app restores the newer app's baseline. |
| Remove with the staged edit | Keep mask 3, the rule, pending bytes and recovery marker. |
| Remove after committing operator mask 7 | Keep mask 7, the rule and original marker. The saved mask cannot authorize clearing the new operator bits. |
| Remove after undoing the operator edit, with one injected reload failure | Commit mask 2 and keep the live rule, v2 marker and matching restore intent. Advance generation once and attempt just one reload. |
| Install again and explicitly remove | Reload mask 2, remove the live rule, advance generation once and retire both records. |

The failed reload uses a temporary bind mount over the guest's
`/etc/init.d/firewall`. The APK hook and WAN workers run unmodified.
After unmounting, the guest checks the init script hash before retry.
Each refusal or failed reload must produce an uninstall warning.
All removals must run the app's pre-deinstall hook, complete successfully,
remove the registration and helpers and restore the starting package
inventory and APK world. The guest restores its original firewall file
and reloads it before poweroff.

## Runs on 2026-12-19

The first x86 run stopped before installing packages. The session
service was ready while firewall4 had yet to load. The guest now waits
up to 40 attempts for the initial WAN chain before starting. The x86
Q35 KVM rerun with one CPU and 128 MiB completed all checks and shut
down cleanly. The serial log SHA-256 was
`c3b3ccd652b0dfb6ea629dcf6016950cc238519506fc7a7056ef91e69e79602f`.

The ARM64 TCG guest with one CPU and 512 MiB also passed and shut down.
Its serial log SHA-256 was
`95c24c32cd8c8416e7eade40b2fe29f454d46ef56f6996c230f28af196b2e567`.
Both completed runs used guest SHA-256
`4e42e5d1b7a5b91e4aa1893e2db4fe8b4ad74e5ae641ec4a05d3aabcbdd9623c`.

Each guest executed six app post-upgrade hooks and seven app
pre-deinstall hooks. All transitions met the table above. After the
injected failure, mask 2 coexisted with one active forward log rule
and a restore intent recording the move from 3 to 2. The explicit
retry removed that rule and retired both records.
