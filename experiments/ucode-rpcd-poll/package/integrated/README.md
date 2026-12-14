# Integrated read-side lab APK

The private `luci-app-fwlive-0.1.61-r1504.apk` targets OpenWrt 25.12.5
x86/64 or armsr/armv8. Its single installed rpcd executable retains the six
existing method names and stock grants. The serialized poll collector and
its two slots are staged from the r1503 lab recipe. A separate two-slot
pool serves the installed Rules and PTR readers. The outer guard covers
all three read owners, and the two peer readers retain their PID namespace
supervision and existing caps.

Everything under `/usr/libexec/fwlive-poll-lab` is private to root. The
installed Rules reader has a five-second budget and a 64 KiB reply cap.
The PTR reader has a three-second budget and a 16 KiB reply cap. The
installed Rules method propagates a full reader deadline without a
payload. Its staged LuCI declaration alone uses `reject: true`, so the
existing view retains the prior snapshot on that ubus error. Completed
ordinary or UCI partial replies retain their existing typed body.

The candidate carries the same eight APK dependencies as r1503. Native
PTR is optional on this target. A normal authorized request returns
`no_resolver` when the module is absent. The lab enables it using the
signed stock index and `ucode-mod-resolv-2026.07.09~b885dd0f-r5` from the
[pinned resolver fixture](../../../ucode-rpcd-pidns/native-resolver-deadline.md).
The DNS and nft test switches live in the root-only package directory and
are used only by the networkless harness.

## Build and verify

The regular [private APK recipe](../README.md) builds r1503 by default.
Add `--integrated-reads` to build r1504 with the pinned SDK and local
feeds/download cache. The SDK container has no
network connection and the artifact remains unsigned and local. The
r1504 stage uses the same worker sources and fixed deadlines as the
[shared admission build](../../../ucode-rpcd-pidns/shared-admission/README.md)
with package-owned paths.

On a disposable networkless OpenWrt Q35 guest with stock r2 installed,
extract the regular poll fixture in `/tmp/fw1502`. Place the r1504
integrated `guest-check.sh` there as `integrated-reads.sh`. Present the
baseline and candidate APKs, the signed optional module feed, and the
existing `fixture` DNS receiver as `read-sink` on a read-only fixture
volume. If the disposable image already has the resolver module, setup
removes it before taking the baseline snapshot. The fixture restores this
prepared module-absent baseline. Run the regular
package `guest-check.sh --disposable-qemu BASELINE_APK CANDIDATE_APK` from
`/tmp/fw1502`. It calls `integrated-reads.sh` during the installed r1504
phase, then checks the downgrade and restored files and configuration.

### ARM64 smoke

Add `--target armsr-armv8` after `--integrated-reads` and select a warm
25.12.5 armsr/armv8 SDK volume. The build checks the target and APK mode
in the SDK config and the target architecture in the finished archive.
Keep the output directories for the two architectures separate.

Boot a fresh disposable `virt` guest with the [25.12.5 ARM64 ext4 EFI
image](https://downloads.openwrt.org/releases/25.12.5/targets/armsr/armv8/)
and no network adapter. Mount a read-only fixture volume at `/mnt/fixture`
with the r1504 ARM64 APK, the noarch r2 APK, `guest-arm64-smoke.sh` and the
stock [ARM64 base feed](https://downloads.openwrt.org/releases/25.12.5/packages/aarch64_generic/base/)
`packages.adb` and matching resolver APK under `feed/`. Put the hashes of
the fixture inputs in `SHA256SUMS`. From that mount run
`sh guest-arm64-smoke.sh --disposable-qemu`. Power down the guest and
discard its writable overlay. It uses temporary trusted ubus sessions to
exercise Poll with and without the separate System Log grant on the local
HTTP endpoint. The full role matrix and deadline tests use the Q35 fixture.

The one-CPU, 256 MiB ARM virt guest passed baseline install, candidate
upgrade, stock signatures and configuration checks, Rules, and typed PTR
fallback without the optional module. After verification of the signed
feed, IPv4 and IPv6 loopback PTR succeeded. The Poll smoke denied an
app-only session and returned a controlled firewall log row with both
grants. Downgrade removed the lab reader paths and restored the original
owner, view, configuration, ACL and signatures. The guest exited zero and
powered down.

The exact ARM APK was 120,778 bytes compressed and 612,082 bytes installed
according to the APK metadata. Its eight hard dependencies match x86/64.
The owner and two peer readers were inspected as AArch64 ELF64. The x86/64
recipe also rebuilt with matching tested file hashes and dependencies.

| ARM64 evidence | SHA-256 |
| --- | --- |
| r1504 APK | `acc2b7ce3fffff495b4245e3b3de5e11a47250be26701b419df49169c392aa5c` |
| Read-only fixture image | `f504c0a40f476ee89fc3d44462c0ebc2a47432e1bc685735da302ed4a8b8dabe` |
| Guest smoke script | `b25193af7128c322878a4ac0227bf88dc66e8e01b4a1ef1aae006530a77825bb` |
| Guest serial transcript | `3ab081054b642fff9ba10b37e943aa24f0f4c56d6805c1c9a814644d59257e36` |

## Observed x86/64 package and guest result

The unsigned APK tested had SHA-256
`a1053e345546c4de09a647434a0c3dc8eb2a860495598ff0b9aaf5c363ccada8`.
It was 116,872 bytes compressed and 452,266 bytes installed. The r1503
baseline measured 108,658 and 411,093 bytes respectively. Both APKs list
`libc`, `luci-base`, `logd`, `jsonfilter`, `ucode`, `ucode-mod-fs`,
`ucode-mod-ubus`, and `ucode-mod-uci` as hard dependencies. The optional
signed-feed PTR module APK was 8,360 bytes.

The one-CPU, 128 MiB Q35 run upgraded from stock r2 and exercised all
five installed poll/WAN roles. It passed authorized poll source failure,
owner cleanup, and separate poll admission and recovery. The integrated
Rules and PTR checks passed stock HTTP denial for a log-only role,
completed UCI partial results, typed `no_resolver` before module install,
and IPv4/IPv6 loopback PTR after the signed module install. Full Rules
expiry produced wire status 5 at 502 centiseconds. The installed Rules
view declaration selected rejection, which the separate private LuCI
status fixture verified against the actual status-5 response. With Rules and PTR held in
their private fixtures, stock rpcd stop cleared both chains, both PID
namespaces, and the package slots in 5 centiseconds. Fresh HTTP login
recovered the two ordinary replies. The fixture removed the optional
module, downgraded to r2, and verified the original rpcd executable, LuCI
view, six signatures, WAN status, ACL and configuration hashes. The guest
powered down after fixture exit zero.

## Drained upgrade and rollback between lab APKs

From a disposable networkless OpenWrt 25.12.5 x86/64 Q35 guest with r2
installed, mount a read-only fixture volume at `/mnt/fixture`. Place the
two lab APKs, r2 APK, `guest-transition.sh` and the [poll admission
check](../../guest/admission-check.sh) at the fixture root. Record their
checksums in `SHA256SUMS`. From the fixture root run
`sh ./guest-transition.sh --disposable-qemu` and power down the guest.

The fixture installs r1503. On both r1503 and r1504, it admits two real
same-session Poll calls and verifies the third returns `poll_busy`. A
stock rpcd stop removes both pinned worker chains and releases the original
slots before replacement. The harness resumes the pinned logd, confirms
that the interrupted calls completed without successful replies, and
replaces the APK. After restart, a fresh authorized session reads a real
firewall log row through the installed owner. The reverse transition uses
the same procedure. The checks compare the stock ACL and configuration
through both APK actions, verify that peer files match the installed
version, and restore the exact r2 owner and UI bytes at the end.

The one-CPU 128 MiB guest drained both workers in one centisecond in each
direction before running the package action. Both transitions and final
r2 restoration passed. The networkless guest exited zero and powered down.

| Evidence | SHA-256 |
| --- | --- |
| r1503 APK | `47149d07abf9afc1446163ca4bf799a236a3d19718ecbb77c756f068009edcf6` |
| r1504 APK | `a1053e345546c4de09a647434a0c3dc8eb2a860495598ff0b9aaf5c363ccada8` |
| r2 APK | `9af4b7dca443443cbedb5a571edca46ef58a2a938568f150195428cbef1e39a2` |
| Fixture image | `dcfe33a339d907922321ae740b6b9f194b22d8bd82d97b62f0d83233c9b643ea` |
| Guest transcript | `92b7dc38566c3570d6caf27cd437e856a838ccd15be5c15e843469bc7bd7704b` |

Public activation still needs a package-managed drain or an alternative
upgrade design, browser acceptance of a typed admission miss, and resource
sizing on representative devices. This observation uses an explicit
service stop before both package replacements.

For the package-manager limits, see the [incoming APK hook
probe](../upgrade-hooks/README.md). It records what happens when a pre-upgrade
script returns an error and when rollback selects an APK without that script.
