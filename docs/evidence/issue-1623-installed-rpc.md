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

Before boot, the runner compares the entire fixture to the committed
[x86](issue-1623/x86_64.sha256) or [ARM](issue-1623/aarch64_generic.sha256)
manifest. These include the guest script, recipe versions, public key,
indexes and package bytes. A changed release or fixture requires reviewed
pins and new guest evidence. CI runs only the host harness contracts.
The four guest boots are an opt-in lab check.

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
| fwlive APK public key | `e614c10edf92a9ae48810e0f90b9735673c8410b751e403756ddf3f2561f95a6` |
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
| `poll` | Shell `fetch_firewall_logs`, injected row and summary | `poll-owner.uc` with a 50-line window, injected row and summary |
| `rules` | Shell `build_rules_map` and nft map | `rules.uc list ruleset` and nft map |
| `resolve` | Shell `resolve_addresses` and both loopback names | `resolve-stdin.uc` and both loopback names |
| `logging_status` | `fwlive-logging-status-worker.uc`, WAN and blockers | Same |
| `enable_wan_logging` | `preflight-entry.uc enable`, mask 002 → 3, marker and nft prefix present | Same |
| `disable_wan_logging` | `preflight-entry.uc disable`, mask 3 → 2, marker and nft prefix gone | Same |

This uses a stock-role subset of the separate ACL session smoke.
The reader with both grants could read the system log and poll using
the same session. The fwlive-only login received `poll_access_denied`
and no rows. The System Log-only and LuCI base-only logins received JSON-RPC
`-32002` for all six fwlive methods. Both write methods also returned
`-32002` for the reader and the fwlive-only login. With a staged
firewall change, both writer calls returned `firewall_changes_pending`
without changing base or delta bytes or creating the writer directory,
reload intent or backup marker.

The guest temporarily bound a trace over ucode, forwarding arguments to a
copy of the installed interpreter and recording only fixed worker labels.
Rules invokes ucode through the installed script's shebang. In standalone
mode a temporary bind mount also marked entry to three shell functions.
Each call started with an empty trace and required the exact expected label.
A guest-only replacement made shell WAN capture fail immediately, so a
successful write could not rely on that fallback. After unmounting,
the guest checked all overlaid file hashes, removed the app, verified runtime
absence and restored the original firewall and rpcd configuration. The APK
world and configuration hashes matched before poweroff.

This checks worker invocation and observable results. It does not trace
every internal call, measure performance, exercise crashes or upgrades, or
qualify physical devices. The legacy IPK checks remain separate.

| Serial log | SHA-256 |
| --- | --- |
| x86 standalone | `5072f787a4ba4dc1d2f8bafede11185fc9127a99c679bc8b4b95b2a5e774a753` |
| x86 optional | `32efa99c67982788bb290a0b615cb3a97193b7c2f5394f375ab7f62668543d91` |
| ARM standalone | `8bcc306033a9d3c6348c87080f9acd808f72e908f556326a61de47e0561e97c8` |
| ARM optional | `4bfc22217ca9c9b8c0649641d92ba15197d5f7d9d5b5984c057d1b56238c8302` |
