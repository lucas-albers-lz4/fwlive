# C1 package checks after discovery hardening

This private test combines the PID namespace dependency from #1692
with #1693 at `0ea10c7`, #1694 at `f19959b` and #1695 at `933283b`.
The app and library come from the same local integration tree. The
[earlier optimized pair](optimized.md) used a different launcher and
package versions. Keep the two sets of measurements separate.

## Package identity

The offline OpenWrt 25.12.5 SDKs built the local native cut, with
the separate Spanish catalog staged for this lab. The disposable index
signature verified using the lab public key. Verification with no trusted
key failed. All four records matched a regenerated unsigned index. The
private key was discarded. These checks cover the private index only.

| Target | App 0.1.68-r1 bytes | Library 1-r7 bytes | Total bytes | Submitted bytes |
|---|---:|---:|---:|---:|
| [x86_64](candidate-x86.sha256) | 89,337 | 19,962 | 109,299 | 150,716 |
| [aarch64_generic](candidate-arm.sha256) | 89,337 | 20,261 | 109,598 | 151,020 |

The extracted launcher, ucode entry, dispatcher, policy, admission,
WAN adapter and load check matched their seven source files on both
targets. The launcher and entry were 0700. The dispatcher was 0600.
The two app archives and extracted LuCI web trees matched.
A fresh run of the [Chromium procedure](browser.md#inputs-and-replay)
passed using app APK SHA-256
`a71e0547693dc04b44454e347c1c1a382fb7c371c813af1b33351befd3443ed0`.
The following command returned
`71d49fbb86f6e7f661d5ce852354ac0aa4f3615c6a95b7c8c54ad38a6ea3a5e7`
from each extracted `www/luci-static` directory and from the
`htdocs/luci-static` directory used by `npm run test:view`.

```sh
find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum
```

The linked procedure records an earlier package run separately.
The manual contrast and accessible-name checks remain open.

## Installed tests

The private copy of the [guest runner](../../../experiments/ucode-rpcd/c1/smoke.py)
used the candidate pins above. It combined service and fingerprint probes
with the discovery tests on the installed files. The migration runner
kept the public 0.1.67 app and 1-r5 optional runtime pins for the return
journey. The drivers checked all seven installed files against source.
Forty altered input cases were rejected during staging across both targets.
No guest used an application overlay.

The hashes below identify private lab scripts only. The committed
helpers retain the older package pins. The lab adapted
`--rebuilt --skew --services` by replacing the launcher digest with
seven file checks, inserting the discovery probes after service recovery
and verifying the repaired files before removal. The migration copy
used the new private versions, compared simulated and applied transactions,
waited for the live WAN chain and verified those files across reboot.

| Generated guest script | SHA-256 |
|---|---|
| Services, skew and discovery | `2157ee35694441099fda99c0eefdb8123080bbcb1f27eac977f8af50ddbab082` |
| Migration and reboot | `d6c71897268f3f9b5aa095c2aa58ea1c8921f9b177fff3aea29235b9f8e234cd` |

Both x86_64 and ARM64 passed the full service, fingerprint and discovery
checks on OpenWrt 25.12.5. Cached requests failed after removal. The
missing entry, empty dispatcher and invalid policy each permitted a new
login after rpcd restart with fwlive absent. Repair restored the schema,
nft Rules and original file hashes. The original Enable worker
completed one reload after rpcd stopped. A fresh Disable restored the
mask. Both guests restored helpers, configuration and APK world state.

Both architectures also passed the public → private → public migration.
The guest rebooted with active WAN logging, then restored the mask during
removal and preserved unrelated packages. The separate in-place
[transition tests](https://github.com/lucas-albers-lz4/fwlive/pull/1694) use the same WAN
code and an earlier dispatcher.

## Stock-kernel Poll observations

Follow the [reference procedure](../issue-1662/baseline.md#repeating-the-measurements)
on x86 KVM. Keep the reference at 0.1.67-r1 with runtime 1-r5. Stage the
candidate using the manifest above, its public key, library name and
versions. The sampler and reply checks are unchanged. The Poll driver
uses the private library name. Keep all attempts and enforce the original
first-attempt and noise requirements.

| Long records on 128 MiB | Clients | Median elapsed ms, submitted → C1 | Median peak summed RSS KiB, submitted → C1 |
|---:|---:|---:|---:|
| 50 | 1 | 40 → 30 | 7,400 → 7,432 |
| 50 | 2 | 60 → 50 | 9,776 → 9,484 |
| 500 | 1 | 110 → 100 | 8,200 → 8,452 |
| 500 | 2 | 210 → 180 | 11,904 → 12,432 |
| 2,000 | 1 | 340 → 330 | 11,952 → 13,208 |
| 2,000 | 2 | 670 → 620 | 19,456 → 20,808 |

The [first triplets](candidate-poll.csv) passed reply, cleanup and worker
checks without a repeat trigger. The single-client 2,000-row peak rose
10.51%. It exceeded the 13,147.2 KiB ceiling by 60.8 KiB. Submitted
peaks were 11,704, 11,952 and 12,540 KiB. Candidate peaks were 13,208,
13,440 and 12,104 KiB. The reply size was identical at 873,603 bytes.
The sampler sums resident memory across rpcd, its descendants and logd.
Shared mappings can appear more than once. No repeat was taken.
