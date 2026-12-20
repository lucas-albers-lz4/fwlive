# WAN helper reduction (#1701)

The first experiment is archived in #1702. The production change in #1707
includes the subsequent readiness and selection work. The final comparison
below uses v0.1.69. Short hashes in this record identify private experiments.
#1708 tracks the separate evaluation of transaction ownership.

## Reachability before extraction

Audited feed a5f88fa and the native C1 layout for the 2,620-line helper.
The boundary is the dispatcher and its installed callers.

| Caller | Required paths |
| --- | --- |
| C1 logging_status | ucode status worker only |
| Feed and ordinary export | Shell status on older targets and fallback, plus RPC self-test |
| Enable | Native preflight or explicit fallback, including logger readiness on shell capture, then locked checks |
| Disable | Same transaction checks without the Enable readiness check |
| Removal | Restore through the adapter or source the helper alone for bound v2 recovery. Preserve manual recovery for unbound markers. |

Only the feed status and self-test use weak_device_detected, logging_blockers_append,
logging_warnings_append, collect_logging_blockers, legacy_iptables_active,
collect_logging_warnings, build_logging_status_json and run_logging_selftest.
Only tests need the value-printing find_wan_zone_section wrapper.

Keep find_wan_zone_section_state and diagnostics for preflight fallback.
The whole-firewall scanner serves uniqueness checks for both writes and restore.
The single-section scanner also serves locked snapshot and non-log comparisons.
Keep JSON escaping and nullable strings for errors and operation replies.
A failed worker never authorizes a retry through another writer.

## Prototype boundary

Start with a source split. Keep status and the self-test in one feed module.
The feed RPC loads it only on those two shell routes. The C1 exporter omits
that file, with no new rewriting of RPC code. The wrapper moves into its test.

Removing the readiness cache flag requires an explicit successful return
from compute_nf_log_state. A negative IPv6 probe must still produce JSON
under strict shell options.

This reduces the native helper from 2,620 lines to 2,341 and its exported
size from 98,586 to 90,758 bytes. The initial 400–550 line estimate counted
more selection code than we can retire independently of protected writes.
Count **279** lines as demonstrated savings.

### Prepared runtimes

Count newline characters and file bytes under root/usr/libexec after
applying the series-specific prepare hooks or staging the cut. Include the
shell RPC entry, sourced shell files and both 25.12 companions. Count C1
fwlive-poll/fwlive.sh as ucode by its interpreter. Package hooks, awk, data
files and binaries are excluded from these script counts. No variant adds
ucode.

| Layout | Shell lines before → after | Shell bytes before → after | ucode bytes |
| --- | ---: | ---: | ---: |
| C1 | 2,707 → 2,428 | 101,379 → 93,551 | 57,152 |
| Ordinary export | 5,029 → 5,031 | 176,105 → 176,335 | 8,075 |
| Generic feed | 5,089 → 5,091 | 178,516 → 178,746 | 8,075 |
| 23.05 | 5,089 → 5,091 | 178,521 → 178,751 | 14,092 |
| 24.10 | 5,089 → 5,091 | 178,521 → 178,751 | 20,784 |
| 25.12 feed | 7,068 → 7,074 | 242,733 → 243,129 | 50,549 |

### Private OpenWrt 25.12.5 builds

Both builds used the same SDK per target and SOURCE_DATE_EPOCH=1797724885.
The [archived C1 control](../issue-1667/candidate.md#package-identity)
matched the [x86-64](../issue-1667/candidate-x86.sha256) and
[ARM64](../issue-1667/candidate-arm.sha256) manifests. A fresh native cut
at `a5f88fa4cf32a4c426e7ee0333d360171e92b38a` reproduced the control
files and modes after staging the same Spanish catalog. The local commit
stamp is excluded from the comparison.

The standalone control is the same a5f88fa checkout. The candidate uses
the runtime files from cded60e. The private packages retain the existing
versions. App and library totals exclude locales and the system resolver.

| Payload | APK bytes before → after | Installed bytes before → after |
| --- | ---: | ---: |
| C1 app (both targets) | 89,337 → 87,558 | 335,330 → 327,502 |
| C1 app and library, x86-64 | 109,299 → 107,520 | 412,255 → 404,427 |
| C1 app and library, ARM64 | 109,598 → 107,819 | 400,479 → 392,651 |
| Feed app, x86-64 | 138,053 → 138,147 | 513,648 → 514,082 |

Both SDKs produced C1 app SHA-256
`ba2be03ce97834585803d72bdfb2057d02270d75aa8ef0812e65b130e2d313a2`.
Only fwlive-logging.sh changed in the extracted native payload.
Both libraries and the app hooks matched their controls byte for byte.

The standalone 25.12 app adds a 0644 module and two source sites in each
of its two companions. The scripts grow by 396 bytes and the package file
list grows by 38 bytes. Together they add 434 installed bytes. Compression
limits the APK increase to 94 bytes. The optional runtime stayed identical.

## Read-only comparison and stopping point

Run experiments/wan-contract/test-preflight.sh under dash and BusyBox
with the native test toolchain. The shell capture and native preflight
use the same private UCI files. Compare selectors and identities for
named and anonymous zones, missing WAN and multiple candidates. Check
delegation on ambiguous identities, staged changes, the eight-zone
fallback limit and rejection on the ninth unframeable zone. Ordinary
nine-zone scans remain supported.

The bounded reader can decide on a 256-byte IPv4 selector. At 257 bytes
it delegates, as it does for an active IPv6 family with an oversized
selector. The shell can still find a usable backend.

An all-space 65,536-byte IPv6 inventory needs no logger. One more space
triggers delegation while the shell still allows Enable. Appending a
loopback row with a missing logger changes the shell result to
nf_log_missing. Disable ignores these readiness probes. Neither a default
success nor a default refusal preserves all these outcomes.

Keep the existing explicit preflight fallback. Replacing the final shell
reader would need another way to handle oversized inputs and prove the
same behavior before locking. Leave transaction and recovery migration
for separate design review. This prototype does not change the submitted
LuCI branch.

## Compatibility checks

Built x86-64 IPKs from a5f88fa and the prototype with the same cached SDK
per release and the same epoch. Only the shell RPC, common helper and new
compatibility file differ. Package hooks are identical.

| Feed | IPK bytes before → after | Extracted regular file bytes before → after |
| --- | ---: | ---: |
| 23.05.5 | 109,001 → 109,090 | 411,136 → 411,366 |
| 24.10.8 | 111,677 → 111,848 | 417,828 → 418,058 |

Ran each extracted pair in the matching read-only OpenWrt root filesystem
with private temporary files, real UCI and BusyBox ash. Both passed
`__selftest`. Method lists and ten-field status replies matched byte for
byte with both loggers, no IPv6 stack, missing IPv4 and missing IPv6.
This covers extracted payloads only. No legacy opkg transitions were run.

On disposable 25.12.5 x86-64 guests, the standalone app with and without
its optional runtime passed companion self-tests, ubus status, forced
shell status, Enable, Disable and active removal restoring mask 2. Both
controls and candidates restored the prior package inventory.

For C1, repeated the [installed transition suite](../issue-1664/wan-transitions.md)
on x86-64 and ARM64, including upgrade, reinstall, downgrade and removal.
Each guest recorded six post-upgrade and seven pre-deinstall invocations.

A separate recovery run on each architecture compared all ten status
fields six times and verified the installed payload at five checkpoints.
It exercised direct shell toggles, bound v2 recovery, removal with the
worker or adapter missing, conflicting markers and retry. All passed.
The private APK indexes were signed for the lab. No release was produced.

## Follow-up experiment on v0.1.69

The only production caller of the family switch asked about IPv6.
Inline that probe in check_nf_log_ipv6 and exercise the returned readiness
instead of calling the switch in isolation. IPv4 always requires a logger.
Missing, empty or whitespace-only address inventories skip the IPv6
requirement. Loopback alone triggers it. Keep the shell fallback for
inputs beyond the native reader's limits.

The common source now measures 2,322 lines and 90,429 bytes, down another
19 lines and 361 bytes. This brings the C1 shell reduction to 298 lines.
The earlier APK and guest results apply to the first prototype only.

### Reproduce the layout comparison

Use a checkout containing the v0.1.69 commit, the native UCI and ucode
environment from test-preflight.sh, dash, BusyBox, jq and Python 3.10 or later.
Run from the repository root on a host without ambient UCI firewall deltas.

```sh
experiments/wan-contract/test-layout-parity.sh
experiments/wan-contract/test-layout-parity.sh --readiness
```

The default sample uses 100 deterministic layouts. Add `--full` to run
all 13,608. The test compares both shells against the released helper
and checks native status and both native toggle captures. It checks for
residual configuration, staging and state changes after each reader.
Preflight delegation is counted separately from matches. The deliberate
mix of ambiguous and ordinary layouts cannot predict router usage.

The sample matched all 100 status replies. For each toggle 60 captures
matched and 40 delegated. The separate readiness run compares both
helpers under both shells with an independent expectation for 11 IPv4
selectors, 11 IPv6 selectors and 11 inventories. All 1,331 combinations
agreed, including oversized input and mixed-case NONE. The full layout
sweep has not been repeated on this revision.

## Selection and identity follow-up

The whole-firewall scan, per-option fallback and coherent snapshot now
use one WAN predicate. It accepts a literal wan name or a complete wan
or wan6 network token, in configuration order. The effective name fills
in a missing network only for matching. Freshness and identity checks
still compare the raw bindings.

Both uniqueness paths and the coherent snapshot share a separate name
comparison. A named section can supply its own missing name. An anonymous
ordinal cannot. The two helpers use positional arguments only and add
no UCI calls, subprocesses or state. This reduces the common helper by
14 more lines and 288 bytes to 2,308 lines and 90,141 bytes. The total
C1 shell reduction from v0.1.69 is 312 lines and 8,477 bytes. No new
ucode or package dependencies.

### Private 25.12.5 x86-64 comparison

Fresh C1 exports of v0.1.69 and 608db7f differed only in the logging
helper and the local source stamp. Both used the same network-isolated
SDK, SOURCE_DATE_EPOCH=1797724885 and Spanish catalog from e2a58eb3dd.

| C1 package | v0.1.69 bytes | Prototype bytes | Saved |
| --- | ---: | ---: | ---: |
| App APK | 89,347 | 87,422 | 1,925 |
| App installed | 335,330 | 326,853 | 8,477 |
| Library APK | 19,942 | 19,942 | 0 |

The library APKs were byte-identical. Only fwlive-logging.sh changed
in the app file manifest. The separate locale APKs used distinct generated
version stamps and identical file hashes. They are excluded from savings.
These are private builds. Installed guest testing has not been repeated
for this revision.

### Snapshot and selector checks

One internal path changed. The old snapshot pattern matched the combined
selector and name. A name ending in `]:` could look like the delimiter
after an unnamed ordinal. With real UCI, dash and BusyBox ash, a single
anonymous zone named `outside]:` on wan with device `ppp+` and mask 2
passed uniqueness on both revisions. The prior snapshot delegated to the
conservative resolver. The new snapshot returned 2 after two reads.
Adding a second zone with the same name blocked both snapshots. The
configuration stayed unchanged with an empty delta directory. This is a
read-path correction. No claim of an incorrect write in the older code.

The 100-layout sample retained the same results after each change.
Native preflight tests passed under dash and BusyBox ash. The baseline
suite exercises partial network tokens, first-match ordering, unnamed
zones, default-name collisions, raw network changes and punctuated names.
The punctuated-name test fails on c649068 and passes with the new helper.

Keep both readers. The native preflight delegates unsupported input.
Selection also runs under lock and during independent recovery with no
worker available. Further migration of these decisions depends on an
independent recovery design and a separate review of transaction ownership.
