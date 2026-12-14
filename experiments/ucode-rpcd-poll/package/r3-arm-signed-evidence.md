# Integrated r3 signed ARM package check

This is disposable-guest evidence for source commit
`d0d895457107b921fbf5535df7ad0f2d6efeb4ca`, not a published feed or a
physical-router qualification. The source was archived from that commit. Both
networkless SDK builds used `SOURCE_DATE_EPOCH=1797267991`, the pinned 25.12.5
SDK images and the lab `build-feed.sh --disposable-qemu` helper. Its explicit
trial arguments `3 1` match the checked-out app and runtime recipe revisions;
they changed only copied recipes. The x86/64 invocation used the x86 SDK cache;
the ARM invocation appended `--target armsr-armv8` and used its ARM SDK cache.
The common source cutoff was used for both builds.

| Input or result | SHA-256 |
| --- | --- |
| Both noarch `luci-app-fwlive-0.1.61-r3.apk` | `bc2b9280a2a46cc78a125745aec061ffeb24ee707426a273c0ccafdc6b92a851` |
| x86/64 `fwlive-poll-runtime-1-r1.apk` | `987a06c70b226c0375a45185f29e6daf9d3560ff8670c763d020628e92db1baf` |
| ARM64 `fwlive-poll-runtime-1-r1.apk` | `d00a25178771b52e6a64bb6c30fa040f8525821629f977dfbc9fb0f4733afaea` |
| Noarch German translation, both targets | `9990ddf964e64f5b531b60631bb5bb52f6a35dddc95ae2e36831f3c783aba232` |
| Noarch Russian translation, both targets | `ac59a4b9496788973a7e7b2a4b812100d558c7e921008b0be20cc70a9899b540` |
| Noarch Simplified Chinese translation, both targets | `98a1c52c43bddab16b9dbebd49b193226e9120e70ff07c040e24880af07d1981` |
| [Official v0.1.61 r1 APK](https://github.com/lucas-albers-lz4/fwlive/releases/download/v0.1.61/luci-app-fwlive-0.1.61-r1.apk) | `8327e67516549c3d2c7a37fa34449010833fe6ec8b383927e0a93e01239a1fa8` |
| [Official 25.12.5 ARM64 EFI image, gzip](https://downloads.openwrt.org/releases/25.12.5/targets/armsr/armv8/openwrt-25.12.5-armsr-armv8-generic-ext4-combined-efi.img.gz) | `d7dcf013547e8be28006d83ce2c2232cd065755b803f4a5ee6b2e22391cfbc76` |
| Disposable-key signed index | `988c7ee361ab63800767c6ac6e9525e354e49cd6319ec964ee429650efe74d01` |
| Guest fixture disk | `1215fe381438429f7d4a7ebd05376cd24ffb3a4cd67196c7f9fbd370efc6f404` |
| Raw guest serial log | `4192eee2e5e2c6ef4c3e4077018e95c514d4d4462c3567d0bc6ca1126095df15` |

The six-package local index was signed with a new disposable RSA key, verified
with its public key, and checked against the archive metadata by
`stage-optional-apk-feed.sh`. Before staging, both app metadata records were
checked for `0.1.61-r3`, and both runtime records for `1-r1` and exact
`luci-app-fwlive=0.1.61-r3` install-if. The private key was deleted afterwards.
No release key or deployment was involved.

A one-vCPU QEMU `virt` ARM64 guest, 512 MiB, used the official image through an
owned qcow2 overlay and a read-only ext4 fixture disk, with `-nic none`. It
verified the index signature, installed the official r1 APK, and resolved
`libc` against the signed index without selecting a companion. It then
requested exact app r3 from that index, observed runtime 1-r1 and its
executable guard, and downgraded to the official r1 APK. The runtime was
purged; the guest returned zero and powered down. The guest's
`apk --print-arch` reported `aarch64`; its actual solver selected the
`aarch64_generic` runtime. Baseline APK installation used
`--allow-untrusted`; the signed r3 install did not. All APK commands used
`--no-network` and an empty system repositories file.

The raw log, fixture, unsigned APKs and scratch runner are retained in the
local evidence directory `/home/lalbers/.cache/fwlive/integrated-d0d895-evidence`
and sibling `integrated-d0d895-{x86,arm}` directories. The runner SHA-256 is
`be12a2d159bbf11e1f50db87cbeec7d14a560734e2d83c31dcb7a8936da7f7ff`.
An initial wrong fixture device mount and a subsequent over-restrictive
architecture preflight stopped before package operations; both owned guests
powered down, and their logs remain in that directory. This test does not
establish ARM Poll authorization, workload performance, active package
retirement, production feed signing or physical-device behavior.
