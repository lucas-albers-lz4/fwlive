# Independent maintenance exercises · 2026-12-29

[Tracking issue #1759](https://github.com/lucas-albers-lz4/fwlive/issues/1759) covers contributor onboarding, an architecture assessment and release continuity.
Two independent Codex agents worked in fresh Git clones with no remote configured.
Neither received the earlier assessments or used another worktree.
These exercises give an initial result for a second maintainer. A first-time human contributor has yet to repeat the exercise.

## M35 · First contribution

The contributor started with the [proposed guide at e4e1a1d1](https://github.com/lucas-albers-lz4/fwlive/blob/e4e1a1d19c8d65eca7bcaf4f41bba7d91d345eb5/MAINTAINERS.md).
The task was to trace a request, make a small UI change, choose checks and reproduce the submitted package layout.
The contributor chose to underline the collapsed Help control on keyboard focus.
The change stayed in the disposable clone.

**Elapsed time was 1 minute 58 seconds**, from 22:42:25 to 22:44:23 UTC.
Timing started after clone preparation. The Linux x86-64 host already had tools and cached Chromium.
No maintainer hints were needed. This timing cannot predict setup on a clean machine.
The task excluded release sign-off and hardware testing.

| Step | Evidence |
| --- | --- |
| Find the request | The contributor followed the README, developer guide, maintainer map and architecture guide to the source. |
| Prepare the browser | `npm ci --no-audit --no-fund` took 1.246 seconds. `npm run doctor` passed. |
| Establish the change | A temporary Playwright check used Tab to focus Help. The underline was absent. |
| Edit the source | Add `#fwlive-help-toggle:focus-visible` to the existing underline rule in `fwlive.css`. Run `node scripts/embed-fwlive-css.js`. |
| Check the result | The keyboard check passed. `npm run test:frontend` took 18.561 seconds. Lint, six UI unit files and mocked Chromium passed. |
| Export the commit | The contributor committed the two files locally as `415e5fde`. `./scripts/upstream-cut.sh --local-native "$work/pair"` took 10.932 seconds with a new output directory. |
| Inspect the export | The contributor checked the source marker, library dependency and embedded stylesheet. Chromium displayed the underline with the exported module. |

### Request trace

The poll coordinator calls into the view. The view sends the requested line count with `fwlive.poll`.
The rpcd launcher starts the compiled guard. The guard transfers control to the ucode entry point and dispatcher.
The policy checks the separate app and system-log grants. The dispatcher checks admission and the runtime fingerprint.
The poll owner coordinates the log source, filter and reply workers.

The view rejects obsolete replies, normalizes events and merges retained rows. The scheduler queues a paint.
The table renderer updates rows by key.

### Where the contributor had to look twice

- The generic cut command produces a different layout. The maintainer map led to the two-package `--local-native` example.
- The cut replaces a comment in `css.js` and omits `fwlive.css`. Compare the embedded `styleText` when checking the source against the export.
- For the next trial, ask a human contributor to repeat the exercise with an empty browser cache. Record any help and the time spent on prerequisites.

A separate replay exported the same local commit and compared it with LuCI revision `eb7c4746`.
Only `css.js` differed among 68 shared files. All executable bits matched.
Only LuCI had the Spanish catalog. Only the export had the `LOCAL-ONLY` marker.
The replay was outside the timed exercise.

### Broader checks outside the timed task

The [contributor checklist](../developer/contributing.md#change-workflow) lists both the host test and the baseline script.
[Baseline validation](../../scripts/validate-baseline.sh) already calls the host test.
Running both commands separately repeats that work.

The baseline run overlapped the frontend checks and stopped after 3 minutes 17 seconds.
ShellCheck 0.12.0 reported SC2337 on lines 107–108 of the unchanged `scripts/qemu-forwarding-slo-traffic.sh`.
The [proposed test guide](https://github.com/lucas-albers-lz4/fwlive/blob/e4e1a1d19c8d65eca7bcaf4f41bba7d91d345eb5/docs/developer/build-and-test.md) identifies this version difference.
The first clone also lacked the LuCI translation scanner and optional native test tools.
See [#1759](https://github.com/lucas-albers-lz4/fwlive/issues/1759) for the separate validation run.

## M36 · Independent architecture assessment

The assessor started from [v0.1.75](https://github.com/lucas-albers-lz4/fwlive/tree/v0.1.75) at `13c09672`.
The assessment used a freshly generated local pair with 48 app files and 20 library files.
The proposed onboarding branch changes no shipped source or export logic at this revision.

**Keep the split.** The architecture-independent app depends on `luci-lib-fwlive >=1-r9`.
The library builds three target executables and requires PID namespaces.
The C code bounds worker lifetime and data size. Ucode owns method policy and transactions.
The main maintenance cost is knowing which parts of both packages must change together.

| Priority | Assessment and suggested next check |
| --- | --- |
| 1. Package compatibility | Trace the dependency floor, `abi-1`, `peers-1` and both `poll-native-1` markers together. Check the 2,000-line limit across browser constants, app poll window, library rows and C guard. |
| 2. WAN outcomes | Keep one live writer and independent removal recovery. Trace a refusal, a failed write and a lost reply through the dispatcher and UI. Never replay a possible commit. |
| 3. Process boundary | Retain the guard and bounded readers. Check compact reply framing between `poll-filter.uc` and `poll-owner.uc` when changing either side. |
| 4. Browser state | Keep the coordinator and render scheduler. If reply handling changes, test normalization, cadence, summary mode, buffer retention and pause transitions before splitting `applyPollReply()`. |

**A concrete compatibility trap.** The [exporter](../../scripts/upstream-cut.sh) checks both fingerprints against the generated `classify-spec.uc` before replacing its header comment.
That comment changes the file digest. Both markers matched the source digest in this exercise.
Hashing the exported file again gave a different result.
Use the [classifier procedure](../developer/contributing.md#parser-sync--codegen) for changes.
The same reviewer also needed the [stylesheet source](../developer/build-and-test.md#live-view-css-fwlivecss--cssjs) outside the exported tree.

### Follow a change from the submitted pair

The assessor recommended a change map for maintainers starting in LuCI.
The following cross-check maps that recommendation to the source and tests at this revision.

| Starting point | Related sources in fwlive | Existing evidence to inspect |
| --- | --- | --- |
| Library dependency or marker | [Launcher](../../experiments/ucode-rpcd/c1/fwlive), [dispatcher](../../native/luci-app-fwlive/root/usr/libexec/fwlive-poll/dispatcher.uc) and [exporter](../../scripts/upstream-cut.sh) | [Export tests](../../tests/fwlive-upstream-cut.test.sh) check the dependency floor, marker locations and fingerprint agreement. |
| Maximum poll window | [Browser constants](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/constants.js), [app window](../../openwrt-feed/luci-app-fwlive/current/poll-window.uc), [row validation](../../openwrt-feed/fwlive-poll-runtime/files/poll-rows.uc) and [guard](../../openwrt-feed/fwlive-poll-runtime/src/guard.c) | Compare [browser fetch budgets](../../tests/fwlive-view-fetch-budget.test.js) with [worker contracts](../../experiments/ucode-rpcd-poll/test-contract.sh). |
| WAN transaction result | [Owner and reply handling](../../native/luci-app-fwlive/root/usr/libexec/fwlive-wan-native/), [shared lifecycle](../../openwrt-feed/luci-app-fwlive/current/wan/lifecycle.uc) and the view | Trace one result through the [dispatcher cases](../../experiments/wan-contract/dispatcher/test-integration.py) and [toggle tests](../../tests/fwlive-view-logging-toggle.test.js). |

Check [installed payloads](../../tests/fwlive-ucode-payload.test.py) and [native contracts](../developer/build-and-test.md#required-native-host-contracts) before proposing more tests.
The source map relies on the fwlive checkout. The exported pair alone lacks the generators.

### Assessment limits

The assessor ran 12 selected Node suites against the exported app with a temporary harness.
All passed. The three host C builds, four shell syntax checks, classifier corpus and generated-file comparisons also passed.
Host compilation cannot establish target kernel behavior. The assessor ran no installed image, live RPC or device workload.

## M39 · Release handoff rehearsal

The [read-only exercise](../developer/maintenance-handoff.md#practice-without-publishing) reproduced the following public release record.

| Field | Verified result |
| --- | --- |
| Tag and commit | The annotated tag [v0.1.75](https://github.com/lucas-albers-lz4/fwlive/releases/tag/v0.1.75) points to `13c096723868b3f1235f373c345f9c5d73360bb5`. |
| Publication | [Run 52031934258](https://github.com/lucas-albers-lz4/fwlive/actions/runs/52031934258) used that commit. Both `build-publish` and `smoke-from-feed` passed. |
| Feed | [Manifest at 90f2a594](https://github.com/lucas-albers-lz4/fwlive-packages/blob/90f2a5944f8343cc69ac19b24d41cb281b289552/manifest.json) identifies the same tag. It lists four packages each for 23.05 and 24.10, and six for 25.12. |
| Assets | All 14 downloaded packages matched the GitHub asset digests and the corresponding manifest SHA-256 values. The release asset guard returned `published`. |

The exercise verified publication evidence. It did not repeat pre-tag sign-off, build packages, test signing access or publish anything.
Backup coverage remains unassigned in this record.
Physical-router measurements for M37 and M38 remain deferred in [#1700](https://github.com/lucas-albers-lz4/fwlive/issues/1700).
