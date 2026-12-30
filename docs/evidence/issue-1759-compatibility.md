# App and library compatibility coverage

The selected host checks now catch **19 of 19** deliberate changes to the
package pair or its exporter. They caught **14 of 19** in the original audit
on 2026-12-29. The clean control passed in both runs.

This follows the M36 assessment in [issue #1759](https://github.com/lucas-albers-lz4/fwlive/issues/1759).
The cases target maintenance risks identified there. The count measures this
sample only. It gives neither a repository coverage percentage nor evidence
of a defect in the submitted packages.

## Original audit at `13c09672`

Each direction, package or marker listed together below was a separate run.
The last column identifies the detecting check or explains why the change passed. A successful export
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

## Follow-up verification

The [package compatibility test](../../tests/fwlive-native-pair.test.py) runs in
the [native host job](../developer/build-and-test.md#required-native-host-contracts).
The replay used the Git tree of `0f31ccf1` and repeated the 19 changes in separate
checkouts. The new test caught all five changes that passed the original checks.
The complete `./scripts/test-native-host.sh` run passed on that commit.
The clean control and the five cases below gave the same results with the
freshly built host tools. All 68 package files in the clean export retained
their original contents and executable bits.

| Change | Observed failure in the new test |
| --- | --- |
| Guard limit lowered to 1,999 | The guard refused 2,000 with exit status 125. |
| Guard limit raised to 2,001 | The stub ubus received a request for 2,001. |
| Launcher looked for `abi-2` | Rules stopped at the launcher with status 125. |
| Dispatcher looked for `peers-2` | Rules stopped at the dispatcher with status 124. |
| Dispatcher looked for runtime `poll-native-2` | Poll returned `poll_runtime_mismatch` instead of reaching the worker. |

The existing [guard test](../../experiments/ucode-rpcd-poll/owner/test-guard.py)
defaults to [its own C source](../../experiments/ucode-rpcd-poll/owner/guard.c).
Pointing that test at the shipped source caught only the increase. The new
test uses the library's install recipe and observes both acceptance and
refusal with the compiled guard.

For marker checks the test uses the exported launcher and dispatcher with a
stub guard, synthetic grants and stub workers. With all markers present, Rules
reached its reader and Poll passed a clamped window of 2,000 to its worker.
Removing each marker separately stopped the corresponding handoff.

[Guest registration](../../experiments/ucode-rpcd/c1/registration.inc) already
exercises removal and repair, and the [skew scenario](../../experiments/ucode-rpcd/c1/fingerprint.inc)
supplies incorrect fingerprints. [Scenario assembly](../../experiments/ucode-rpcd/c1/smoke.py)
varies by mode. Those scripts were inspected only. This audit makes no claim
about which mutations a live guest would detect.

## Reproduction and limits

The original baseline was fwlive `13c096723868b3f1235f373c345f9c5d73360bb5`.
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

For the follow-up, run `python3 -Bu tests/fwlive-native-pair.test.py "$output"`
after each successful local export with the native host environment set up.
Use the view, code generation and export checks above for every case. Run the
native poll and request contracts on the control and the four ucode limit
changes. The replay measures detection across these checks together.
