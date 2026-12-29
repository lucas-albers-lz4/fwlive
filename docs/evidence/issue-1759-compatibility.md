# App and library compatibility coverage

On 2026-12-29, selected host checks caught **14 of 19** deliberate changes to the
package pair or its exporter. Both changes to the shipped C guard's line limit
and three changes to marker names read by the app passed. These five cases are
gaps in the selected host checks. The unmodified pair passed.

This follows the M36 assessment in [issue #1759](https://github.com/lucas-albers-lz4/fwlive/issues/1759).
The cases target maintenance risks identified there. The count measures this
sample only. It gives neither a repository coverage percentage nor evidence
of a defect in the submitted packages.

## What the checks caught

Each direction, package or marker listed together below was a separate run.
The last column names a check that detected the change. A successful export
alone accepted 16 of the 19 changes.

| One change per checkout | Cases | Caught | Evidence |
| --- | ---: | ---: | --- |
| [Browser](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/constants.js) `FETCH_LINES_MAX` to 1,999 or 2,001 | 2 | 2 | [Fetch budget](../../tests/fwlive-view-fetch-budget.test.js) expected an automatic request for exactly 2,000. |
| [App window](../../openwrt-feed/luci-app-fwlive/current/poll-window.uc) `maxLines` to 1,999 or 2,001 | 2 | 2 | [Poll contract](../../experiments/ucode-rpcd-poll/test-contract.sh) expected 2,001 to clamp to 2,000. |
| [Library rows](../../openwrt-feed/fwlive-poll-runtime/files/poll-rows.uc) `MAX_LINES` to 1,999 or 2,001 | 2 | 2 | [Installed filter](../../experiments/ucode-rpcd-poll/test-filter-rows.py) failed with a 2,000-line argument. In the other direction the [filter test](../../experiments/ucode-rpcd-poll/test-filter.sh) unexpectedly accepted 2,001 rows through the shared module. |
| [Shipped guard](../../openwrt-feed/fwlive-poll-runtime/src/guard.c) decimal limit for `argv[3]` to 1,999 or 2,001 | 2 | 0 | The default native run compiled a separate guard. |
| [Exporter](../../scripts/upstream-cut.sh) dependency floor lowered to `1-r8` or frozen at `1-r9` | 2 | 2 | The [export test](../../tests/fwlive-upstream-cut.test.sh) sets the input release to 42 and expects the exported release and dependency to agree at `1-r44`. |
| [Install recipe](../../openwrt-feed/fwlive-poll-runtime/Makefile) changed both creation and mode setting for `abi-1` or `peers-1` to suffix `-2` | 2 | 2 | The export test could no longer find the expected installed marker. |
| [Launcher](../../experiments/ucode-rpcd/c1/fwlive) reads `abi-2`, or [native dispatcher](../../native/luci-app-fwlive/root/usr/libexec/fwlive-poll/dispatcher.uc) reads `peers-2` or runtime `poll-native-2` | 3 | 0 | The library still installed the expected names. Each changed consumer reached the export. |
| First hex digit of the app or runtime `poll-native-1` changed from `3` to `4` | 2 | 2 | [Code generation](../../tests/fwlive-codegen.test.js) rejected each fingerprint. Export also failed. |
| [Generated classifier](../../openwrt-feed/fwlive-poll-runtime/files/classify-spec.uc) changed `dnsmasq` to `dnsmasqx` | 1 | 1 | Code generation detected stale output. Export rejected the source fingerprint. |
| [LuCI mirror](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js) changed action word `ACCEPT` to `ACCEPTX` | 1 | 1 | Code generation detected divergence from core even though the export test passed. |

Two distinctions matter for maintenance. Freezing the dependency at today's
correct value produced identical package files. The alternate release in the
export test exposed the problem. The classifier fingerprint covers the generated
source before the exporter replaces its header. Comparing the fingerprint to
the final exported file would report a false mismatch.

## Two follow-ups worth doing

1. **Exercise the shipped guard at both boundaries.** The [guard test](../../experiments/ucode-rpcd-poll/owner/test-guard.py)
   defaults to [its own C source](../../experiments/ucode-rpcd-poll/owner/guard.c).
   As a diagnostic, setting `FWLIVE_GUARD_TEST_SOURCE` to the shipped source
   passed on the baseline, detected the increase and missed the decrease.
   Keep the experimental coverage. Add a host case for the shipped guard
   that observes a valid 2,000 reaching a stub and 2,001 being rejected before
   that stub runs. Avoid relying on whether the host happens to have ubus.
2. **Exercise successful marker lookups in the exported pair.** The
   [launcher fixture](../../tests/qemu-acl-session-harness.test.sh) checks missing
   and linked components. A launcher that always refuses can pass those cases.
   Add a successful handoff to its stub guard with the installed ABI marker.
   Exercise the exported dispatcher's peer and fingerprint lookups against the
   installed library with stub workers. Require the three consumer renames
   above to fail independently. Keep the existing installation and digest checks.

[Guest registration](../../experiments/ucode-rpcd/c1/registration.inc) already
exercises removal and repair, and the [skew scenario](../../experiments/ucode-rpcd/c1/fingerprint.inc)
supplies incorrect fingerprints. [Scenario assembly](../../experiments/ucode-rpcd/c1/smoke.py)
varies by mode. Those scripts were inspected only. This audit makes no claim
about which mutations a live guest would detect.

## Reproduction and limits

The baseline was fwlive `13c096723868b3f1235f373c345f9c5d73360bb5`.
All 48 app files and 20 library files in the local export matched LuCI
`eb7c4746dc275a478b5a9f6bedd89c5d1b6b0230` in bytes and executable bits.
LuCI also had the Spanish catalog. The local export had a `LOCAL-ONLY` notice.

Use disposable clones with the same Git tree. Commit one change before each
export because the exporter reads committed sources. Keep output outside the
checkout. Compare successful package exports against the clean control.
Every successful changed run except the frozen dependency changed exactly
one package file.

Run these checks independently on the control and every case, using a fresh
output path and the LuCI scanner with `FWLIVE_I18N_REQUIRE_SCAN=1`.

```sh
node tests/fwlive-view-fetch-budget.test.js
node tests/fwlive-codegen.test.js
./scripts/upstream-cut.sh --local-native "$output"
bash tests/fwlive-upstream-cut.test.sh
```

For the control, both ucode limits, the guard and the marker consumers, run
`native_poll` and `native_request` separately from
[native contracts](../../scripts/lib/native-contracts.sh) with the pinned
[host tool setup](../../scripts/test-native-host.sh). For the control and
the five missed changes, also run the following host checks.

```sh
bash tests/qemu-acl-session-harness.test.sh
python3 -Bu experiments/wan-contract/dispatcher/test-integration.py "$output"
```

The latter runs dispatcher discovery and WAN transactions in isolated host
namespaces. It does not exercise a successful poll and peer lookup through
the installed pair. The export test compared 23 app and 15 runtime ucode
modules against Git on the control. Its optional shell jshn poll-cap probes
skipped. The native ucode window checks ran. No full CI, SDK build, guest,
router run or change to the upstream submission was part of this audit.
