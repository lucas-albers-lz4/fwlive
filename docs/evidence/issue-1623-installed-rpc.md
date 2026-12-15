# Installed RPC smoke on OpenWrt 25.12.5

Run `scripts/qemu-installed-native-smoke.py` on an x86 Linux host with KVM,
QEMU for x86 and ARM64, `qemu-img`, the ARM EFI firmware at
`/usr/share/qemu-efi-aarch64/QEMU_EFI.fd`, `mkfs.ext4`, Bash and Python 3.11+
with pexpect. Use the release checkout's app and runtime recipes. The runner
takes local inputs only and creates a new private results directory per target.

1. Decompress the official OpenWrt 25.12.5 x86/64 generic ext4 combined
   image and armsr/armv8 generic ext4 combined EFI image. The runner pins
   each raw image and the fwlive APK public key by SHA-256.
2. For each architecture, save the OpenWrt base repository's signed
   `packages.adb` and corresponding `ucode-mod-resolv-*.apk` in one directory.
3. Save the [binary feed](../binary-feed.md) with its original layout.
   Include `fwlive-feed.rsa.pub` and the signed index, app and two runtime
   APKs under `25.12/all/`. The guest verifies indexes and installs through
   APK with networking disabled. Keep inputs together when the feed advances.

```sh
python3 scripts/qemu-installed-native-smoke.py x86_64 x86.img base-x86 feed results-x86
python3 scripts/qemu-installed-native-smoke.py aarch64_generic arm.img base-arm feed results-arm
```

Each invocation boots two fresh overlays, with a read-only fixture disk,
no virtual NIC, and no host port forwarding. The first install explicitly
excludes the runtime via an APK world conflict. The second requests just
the app and checks which runtime and resolver the solver installed.
Keep the results directory for the raw image and script hashes, package
manifest, QEMU command and serial logs. A run must complete both boots and
power down cleanly. Temporary disks are discarded even on test failure.

## Published v0.1.63 inputs

The release source was `bfe316bd9a4c5eeaca21121ead14c71869a361ca`.
Both images reported OpenWrt 25.12.5 r33051-f5dae5ece4. The resolver APK
was `ucode-mod-resolv-2026.07.09~b885dd0f-r5.apk` in both base repositories.

| Input | SHA-256 |
| --- | --- |
| x86/64 raw image | `c1b1fd769b8c73562b5a12f14bde1593189035c72ace1a8d949eb155a59c2416` |
| ARM64 raw EFI image | `1ff8d521a6b72a547d5bb1f2ca47c125500f55aa969ed99f514e2b0435489bb8` |
| fwlive APK index | `3241a8e8edc6b49682e9d819a491f4d6baaf6733138a6bbaf3752aa81fb0959c` |
| luci-app-fwlive 0.1.63-r1 noarch | `b2ae566cfee1cc9beaeaf35b8db5d191ea2de2e59abf3a1b07ebff430b576743` |
| fwlive-poll-runtime 1-r5 x86_64 | `47c1f5ca30bb80778dc2ccc5da6609f7656d4006f10b787ca1638bde7de29529` |
| fwlive-poll-runtime 1-r5 aarch64_generic | `fd7d7a54ef703dbdde0d3f85e898f445a5623e0d0b9a2719a2db2626efc193ef` |
| x86_64 base index | `571980a617c4d2ac36fdba2771ceda897f26a8e862692fdd14a9992b167fdc00` |
| x86_64 resolver | `7f701dd61fccf6afbec831b93a851d766303c73964cc85f85cb10256c557876b` |
| aarch64_generic base index | `139bc2f1495ba1780ed4d8e088a24484ef6005d702177d5f3a019a06fabbef99` |
| aarch64_generic resolver | `380aa04045b915298993ea535f5e28ac62f7444be7d5d32b0ce71c822a5ec708` |

## Results on 2026-12-14

All four boots passed. The 128 MiB x86 KVM Q35 and 512 MiB ARM TCG virt
guests each had one CPU. Each installed the noarch app. Only the optional
runs installed the matching runtime and a loadable resolver module.

| HTTP method | Standalone | Optional |
| --- | --- | --- |
| `poll` | Rows and summary, no owner trace | `poll-owner.uc` with a 50-line window, rows and summary |
| `rules` | nft map, no runtime trace | `rules.uc list ruleset` and nft map |
| `resolve` | Both loopback names, no runtime trace | `resolve-stdin.uc` and both loopback names |
| `logging_status` | `fwlive-logging-status-worker.uc`, WAN and blockers | Same |
| `enable_wan_logging` | `preflight-entry.uc enable`, mask 002 → 3, marker and nft prefix present | Same |
| `disable_wan_logging` | `preflight-entry.uc disable`, mask 3 → 2, marker and nft prefix gone | Same |

The reader with both grants could read the system log and poll using
the same session. The fwlive-only login received `poll_access_denied`
and no rows. The System Log-only login received JSON-RPC `-32002` for
Poll. Both write methods returned `-32002` for the reader. With a staged
firewall change, both writer calls returned `firewall_changes_pending`
without changing base or delta bytes or creating the writer directory,
reload intent or backup marker.

The guest temporarily bound a trace over ucode, forwarding arguments to a
copy of the installed interpreter and recording only fixed worker labels.
Each call started with an empty trace. The shell WAN capture function
exited on invocation to rule out a successful fallback. After unmounting,
the guest checked both helper hashes, removed the app, verified runtime
absence and restored the original firewall and rpcd configuration. The APK
world and configuration hashes matched before poweroff.

This checks worker invocation and observable results. It does not trace
every internal call, measure performance, exercise crashes or upgrades, or
qualify physical devices. The legacy IPK checks remain separate.

| Serial log | SHA-256 |
| --- | --- |
| x86 standalone | `8057331f971cd972e2786c16dd025a318b4481b3299aa19b1f9a68c6e1ad6d48` |
| x86 optional | `8081c4f899e9a1f600b54ad6f7ecfeb28d4ad48919705834c4935e2c46186314` |
| ARM standalone | `eb6e89981b8d9656b41c2fd261173878614fe3f6ed86545909701aaa51b342de` |
| ARM optional | `cc3d47db97d89d69d6d04bb9b9ff41fa649d8624a8d89df3fcf5c720c6cc32d6` |
