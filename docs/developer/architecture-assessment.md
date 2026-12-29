# Architecture assessment for v0.1.75

**Keep the current package boundaries.** Consider one small change first.
Put the rules for WAN recovery notices in one browser module.
A separate controller could split ownership of requests and their results.
The evidence for changing that ownership is weak.

This assessment covers [M26–M34](https://github.com/lucas-albers-lz4/fwlive/issues/1758).
It evaluates the submitted design. It authorizes no implementation or change to the LuCI submission.
Each implementation needs a separate [scope review](pr-cycle.md#issue-review) for elevated risk.

## Baseline (M26)

The feed revision is `13c09672`. A local export from that revision matched
the bytes and executable bits of all 68 shared files at LuCI commit `eb7c4746`.
Only LuCI had the Spanish Weblate catalog. Only the export had the `LOCAL-ONLY` marker.
The comparison used a local archive of that submission. Later upstream edits are outside this assessment.

Line counts include comments and blank lines. They indicate how much source
a maintainer must inspect. They do not measure runtime cost.

| Source | Feed | Submitted app | Responsibility |
| --- | ---: | ---: | --- |
| [View](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/view/status/fwlive.js) | 3,522 | 3,361 | Owns the page and coordinates requests, controls and rendering |
| [Buffer](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/buffer.js) | 278 | 148 | Orders and retains rows. The feed also tracks file positions. |
| [Logging UI](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/logging.js) | 735 | 735 | Builds controls and notices, preserves focus and stores consent dismissal |
| [Browser log helpers](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js) | 701 | 701 | Classify, parse and filter events |
| Shell logging helper | 2,366 | 1,305 | The feed supports live writes. The submitted helper supports removal recovery. |
| WAN `toggle.sh` | 64 | 13 | The submitted shell adapter selects a restore route only. |

The last two rows compare **different source files**. The exporter selects
complete [native sources](../../native/luci-app-fwlive/root/usr/libexec/) for these roles.

Of the last 100 first-parent commits through `13c09672`, eight changed the view.
Eight changed the logging UI. Four changed both, including
[the recovery guidance change](https://github.com/lucas-albers-lz4/fwlive/commit/df1140e9fc526d3dbc4c204e79295e710bc4705f).
None changed the buffer. Count each path once per commit with
`git log --first-parent -100 --name-only 13c09672`. This sample includes release and documentation commits.

### Local performance

The host ran Linux x86-64 on a Ryzen 7 5800X with Node 26.15.0 and headless Chromium 159.0.8154.6.
Five runs of `npm run bench:parser` took 434–457 ms per 200,000 identical rows.
The median was 449 ms, or about 445,000 rows per second for the Node parser and classifier together.

| Mocked browser measurement | Feed median (range) | Export median (range) |
| --- | ---: | ---: |
| Navigation start to harness ready | 58.45 ms (56.2–60.8) | 58.50 ms (54.8–61.4) |
| Synchronous filter update | 1.19 ms (1.15–1.29) | 1.21 ms (1.12–1.26) |

To repeat the browser measurement, use the [mock harness](../../tests/fixtures/luci-view-harness.html) on a loopback HTTP server.
Serve the same fixtures for both runs. For the second run, serve the exported app at the harness's feed path.
Use `./scripts/upstream-cut.sh --local-native NEW_DIRECTORY` to produce that app under `applications/`.

1. Use a new browser context for each navigation. Discard one warm-up per tree. Measure ten pages per tree.
2. Before navigation, register a listener for `fwlive-harness-ready`. Record `performance.now()` in that listener.
3. On each ready page, call `window.fwliveView.setFilterFieldValue('action', value)` and then `onFilterInput()` on that view.
4. Alternate `'pass'` and `''` for 40 updates in one synchronous loop. Divide elapsed milliseconds by 40.
5. Check the table body before the loop, after the first update and at the end. Both trees showed 6, 3 and 6 rows.

The ranges overlap. The harness uses mock RPC replies. These times exclude frame presentation and sustained traffic.
Use [device evidence](https://github.com/lucas-albers-lz4/fwlive/issues/1700) for CPU, memory, poll latency and reload costs.
Repeat the relevant baseline before any implementation. Compare the same workload on both revisions.

## Who owns the view (M27)

Use these line ranges in the **feed** at `13c09672`. Search by method in the export because line numbers change.
Test names below omit the `tests/fwlive-` prefix and `.test.js` suffix.

| Feed lines | State and operations | Existing checks |
| --- | --- | --- |
| 1–285 | RPC declarations, storage helpers, focus helpers and initial view state | `rpc-contract`, `filter-link-identity` |
| 286–797 | Filter values, URL, fetch preferences, tint, columns and expansion | `chips-hash`, `view-fetch-budget`, `view-tint-persistence` |
| 798–942 | Rules map, request epoch checks and backend diagnostics | `view-rules-diagnostics` |
| 943–1231 | Logging status, read generation, pending write, consent and empty state | `view-logging-toggle` |
| 1232–1672 | Rule labels, normalization, deduplication, poll replies and retention limits | `view-buffer-full`, `view-clear-entries`, `native-file-rpc-view` |
| 1673–1928 | Poll timing, coordinator and scheduler setup, disposal and adaptive feedback | `poll-coordinator`, `render-scheduler`, `view-layer2-backoff` |
| 1929–2194 | Summary, filtered-row cache, staleness and status | `view-filter-cache`, `view-staleness` |
| 2195–2552 | Row limit, pause snapshot, clear history and hostname requests | `pause-resume-buffer`, `view-pause-queued-paint`, `view-clear-entries` |
| 2553–2864 | Filter edits, chips, message layout, row rendering and event handlers | `chips-hash`, `table-keyed`, `view-scroll` |
| 2865–3522 | Poll execution, startup, drawer, help, layout and control restoration | `view-poll-guard`, `npm run test:view` |

Keep the existing [poll lifecycle](architecture.md#poll-lifecycle-ownership).
The coordinator schedules requests. The render scheduler batches paints.
The view owns the data that a reply can change. A second owner of the same state would complicate disposal and late replies.

## Browser decisions

### M28 · Keep preference handling in the view

Eight keys cover fetch mode, manual lines, row limit, view mode, hostnames, tint, palette and message layout.
The logging module stores consent dismissal separately. The view already centralizes storage failures in `storedValue` and `storeValue`.

`load()` calls `resolveRpcPreferences()` before the first poll. Valid URL limits and modes can update storage.
`addFooter()` restores display settings after the controls exist. Moving all reads into either phase changes startup behavior.
A generic settings store would still need these two callers.

If another consumer needs the same defaults, consider extracting only value validation.
Check unavailable storage, invalid values, manual limits in Auto mode and the exact first RPC request.
Compare startup time and request count.

### M29 · Defer a separate URL module

`hashEntries()` decodes ordered pairs twice during startup. The first pass supplies RPC preferences.
The second applies allowed fields, the view mode and session diagnostics to the page.
Six callers use `updateHash()` to replace the current history entry.
Caching the first parse would assume that the URL never changes between those phases.

If a second page needs shareable filters, extract only decoding and serialization.
Keep DOM access, history writes, focus and filter application in the view.
Test malformed escapes, duplicate keys, negation, unknown fields, manual limits and session-only diagnostics.
Check keyboard focus and history replacement in Chromium. Repeat the filter measurement on both trees.

### M30 · Simplify notice decisions first and defer a controller

`loggingStatusNotice()` in the view suppresses a successful toggle message for
`wan_disable_unconfirmed`, `wan_legacy_recovery` and `wan_backup_review`.
The logging module already interprets those codes for the toolbar.
A new recovery state can require coordinated edits in both places.

**First candidate for separate review.** Give the existing logging module a pure predicate for whether recovery guidance supersedes a success notice.
Pass the blocker list to it. Keep the toolbar's priority order separate.
The current notice check considers **any** matching blocker, even when a different blocker has higher display priority.

Keep the write permission check, busy flag, timeout, generation counter, status refresh and weak-device repaint in the view.
Moving them would require a new interface between the request lifecycle and the page.
Check each recovery code alone and with a higher-priority blocker. Preserve failure notices and the last known status.
Run `view-logging-toggle` and the browser smoke test. Compare request counts, focus, live announcements and stale replies.
A notice change should add no RPC calls or timers.

## Router and packaging decisions

### M31 · Keep an independent shell restore path

The [feed adapter](../../openwrt-feed/luci-app-fwlive/current/wan/toggle.sh) can select shell handling before a transaction.
The [submitted dispatcher](../../native/luci-app-fwlive/root/usr/libexec/fwlive-poll/dispatcher.uc) loads the WAN owner for live writes.
A worker can lose its reply after a commit. Retrying through another writer could change the firewall twice.

Removal has a different requirement. The package must attempt recovery when the native modules are unavailable.
The [removal adapter](../../native/luci-app-fwlive/root/usr/libexec/fwlive-wan-native/toggle.sh) selects native restore only when the V2 record exists and the worker accepts the check.
Otherwise, it calls the [shell restore helper](../../native/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh).
The removal hook also calls that helper if the adapter is absent.
A failed native restore ends the attempt. Retain the baseline for manual recovery.

Keep independent checks for zone identity, pending changes, lock ownership, mask restoration and verification.
Share test cases across implementations. Recovery must work even when the native modules fail to load.
Use [route tests](../../tests/fwlive-wan-recovery.test.sh) and [removal tests](../../tests/fwlive-wan-native-prerm.test.sh) for feed and owner layouts.
For future changes, verify interrupted writes, reload failure, retained markers and uninstall on a guest.
Measure lock wait and reload duration separately.

### M32 · Keep the classifier contract

[Core](../../core/fwlive-log.js) owns `CLASSIFY_SPEC`. The LuCI copy is maintained by hand.
The [wrapper check](../../scripts/gen-luci-wrapper.js) rejects drift and emits the existing browser file.
[Generation](../../scripts/gen-all.sh) produces the shell wrapper, AWK program, ucode specification and two matching `poll-native-1` fingerprints.
The library ships the generated specification and a separate [ucode evaluator](../../openwrt-feed/fwlive-poll-runtime/files/classifier.uc).
The native app omits the shell classifier.

Keep the [synchronization procedure](contributing.md#parser-sync--codegen).
Generating the entire browser module would couple presentation code to a build step.
If repeated drift warrants a change, evaluate generating only the literal specification.
Check freshness, fingerprints, the golden corpus and cross-language decisions. Repeat the parser benchmark and measure router filtering separately.

### M33 · Keep complete native modules and defer new browser variants

The [cut script](../../scripts/upstream-cut.sh) has 1,324 lines. Many implement verification, including path checks and translation checks.
The [logd transformation](../../scripts/upstream-logd.py) has 180 lines.
In the native cut, its `view()` uses 11 single-line edits and 9 block replacements.
Its `buffer()` uses 4 edits and 6 replacements. The shell RPC transformation runs only for the other export.

The script locates unique source lines. Renaming an anchor can break the export even if the feed still runs.
It also maps surviving translation references and drops the configured-file warning.
A second complete view would duplicate most of 3,361 lines and require parallel UI fixes.

If another file-specific change needs more rewrite rules, evaluate **only the buffer** first.
Separate file-position handling from shared row ordering. Select complete source files during packaging, as the WAN owner already does.
Reject a design that copies the common retention algorithm or adds a file dependency to the logd export.
Compare the feed's [configured-file behavior](build-and-test.md#native-configured-file-integration), pause, clear and overlap handling.
Run the [export tests](../../tests/fwlive-upstream-cut.test.sh) with a fresh translation scan.
Compare both package trees, modes, translation references and browser measurements. Explain each intentional difference.

### M34 · Defer a separate WAN package

The [ACL](../../openwrt-feed/luci-app-fwlive/root/usr/share/rpcd/acl.d/luci-app-fwlive.json) already separates four read methods from the two WAN writes.
The dispatcher loads toggle dependencies on demand. The view also uses status to adjust its weak-device display.
Removing the entire logging path would affect readers.

Revisit this boundary if maintainers request a read-only installation.
First specify who owns status, consent, saved baselines and uninstall recovery when the writer is absent.
Keep the separate system-log grant. Check app-only, reader and writer sessions with the
[limited-account test](../../tests/fwlive-limited-account.mjs).
Compare package size, polling cost and recovery across install, upgrade and removal orders.

## Evidence and limits

- The focused Node run passed 39 tests. Six additional filter and integration tests passed with the pinned 24.10 host build.
- The [classifier comparison](../../tests/fwlive-ucode-classifier.test.js) passed five tests, including agreement across 2,034 messages from five corpora.
- The shell recovery routes passed under `sh` and BusyBox `ash`. Those fixtures substitute worker and UCI calls.
- `npm run test:view` passed on the feed. Only the timing and filter exercise above ran in Chromium on both trees.
- The [native host suite](build-and-test.md#required-native-host-contracts) passed, including both removal layouts and the dispatcher integration in a local export.
- No new router, SDK, guest or limited-account qualification was performed. The test map describes behavior covered by selected checks.
