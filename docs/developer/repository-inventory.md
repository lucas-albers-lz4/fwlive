# Repository inventory for maintainers

This is the [milestone 4 inventory](https://github.com/lucas-albers-lz4/fwlive/issues/1757)
at [v0.1.75](https://github.com/lucas-albers-lz4/fwlive/tree/v0.1.75).
Use it to find callers before proposing a move. Counts refer to tracked paths at that revision.
The inventory covers 329 experiment paths, 38 test fixtures and 121 paths under `scripts/`.

**Keep the experiment directories in place.** The submitted LuCI pair takes five files
directly from one experiment. Other experiments exercise feed code through symbolic links.
Some historical builds still supply test inputs.

## Sources of the submitted pair

The [export script](../../scripts/upstream-cut.sh) selects these files from
[`experiments/ucode-rpcd/c1/`](../../experiments/ucode-rpcd/c1/) for `--local-native`.
Paths in the second column are relative to the installed `/usr/libexec/`.

| Source | Installed path | Proposed source under `native/` |
| --- | --- | --- |
| `fwlive` | `rpcd/fwlive` | `luci-app-fwlive/root/usr/libexec/rpcd/fwlive` |
| `entry.uc` | `fwlive-poll/fwlive.uc` | `luci-app-fwlive/root/usr/libexec/fwlive-poll/fwlive.uc` |
| `policy.uc` | `fwlive-poll/policy.uc` | `luci-app-fwlive/root/usr/libexec/fwlive-poll/policy.uc` |
| `admission.uc` | `fwlive-poll/admission.uc` | `luci-app-fwlive/root/usr/libexec/fwlive-poll/admission.uc` |
| `hot.uc` | `fwlive-poll-runtime/hot.uc` | `luci-lib-fwlive/files/hot.uc` |

The [native dispatcher](../../native/luci-app-fwlive/root/usr/libexec/fwlive-poll/dispatcher.uc)
already lives beside the proposed app sources.
The `--wan-shell-control` comparison selects two additional C1 files, `dispatcher.uc` and `wan.sh`.
Keep these two in the lab. The public feed has its own launcher and runtime.

Three sets of callers need separate checks before a move.

1. **Export.** Check the clean-source list, Git archive inputs, renames, file counts and modes in `upstream-cut.sh`.
   Include the proposed library directory in the source checks.
2. **Verification.** [Package payload tests](../../tests/fwlive-ucode-payload.test.py) map four ucode inputs.
   [Export tests](../../tests/fwlive-upstream-cut.test.sh) assemble a scratch tree.
   [Session tests](../../tests/qemu-acl-session-harness.test.sh) also read the launcher.
3. **Replay.** [C1 host tests](../../experiments/ucode-rpcd/c1/test.sh) load files by relative path.
   [Guest smoke](../../experiments/ucode-rpcd/c1/smoke.py) copies seven files for the overlay.
   Keep the pinned guest inputs reproducible.

## Experiments and their consumers

The six counts include subdirectories. A lab can have both maintained tests and archived measurement results.

| Directory under [experiments](../../experiments/) | Paths | Role and consumer |
| --- | ---: | --- |
| [ucode-rpcd](../../experiments/ucode-rpcd/README.md) | 50 | Mixed. See the five inputs above. The [native runner](../../scripts/lib/native-contracts.sh) uses C1 tests and `test-rules-uci.py`. Resolver, classifier and slot tests exercise prototype entry points. `guest-resolve/` is a disposable PTR study. |
| [ucode-rpcd-poll](../../experiments/ucode-rpcd-poll/README.md) | 129 | Maintained host contracts and guest fixtures. `test-contract.sh` uses `guest/bundle.sh`, `owner/test-guard.py` and filter fixtures. `test-policy.sh` checks policy. The [installed smoke runner](../../scripts/qemu-installed-native-smoke.py) takes `guest/reply-memory.sh` and `guest/baseline-1662.sh` for poll cells. |
| [ucode-rpcd-pidns](../../experiments/ucode-rpcd-pidns/README.md) | 39 | Worker lifetime research with shared build inputs. The integrated and split-peer package labs and `wan-contract/guest-applied-build.sh` use `read-nft.c`. The shipped reader is [read-peer.c](../../openwrt-feed/fwlive-poll-runtime/src/read-peer.c). |
| [ucode-rpcd-supervisor](../../experiments/ucode-rpcd-supervisor/README.md) | 3 | Historical process-group comparison. Keep `test-host.py`, the C prototype and [decision evidence](../../experiments/ucode-rpcd/supervisor-comparison.md) together. |
| [wan-contract](../../experiments/wan-contract/README.md) | 98 | Maintained native tests and disposable transition labs. The native runner uses `native.sh`, `test-direct.sh`, `test-preflight.sh` and `test-lifecycle.sh`. [Host integration](../../scripts/test-native-host.sh) runs `dispatcher/test-integration.py` on a fresh export. |
| [wan-enable-timing](../../experiments/wan-enable-timing/README.md) | 10 | Historical timing records and replay scripts. The [guest guard test](../../tests/wan-enable-guest-guard.test.sh) still checks the run, sample and contention scripts. |

### Shared sources behind symbolic links

Thirteen links point **from the experiments into the feed**. Edit the feed targets.
The poll guest bundle follows links when it builds its archive.

| Experiment | Links | Feed directory |
| --- | --- | --- |
| `ucode-rpcd` | `classifier.uc` | [Runtime files](../../openwrt-feed/fwlive-poll-runtime/files/) |
| `ucode-rpcd-poll` | `adaptive-policy.uc`, `classifier.uc`, `poll-filter.uc`, `poll-rows.uc`, `summary.uc` | Same runtime directory |
| `wan-contract` | `direct.uc`, `installed-entry.uc`, `installed-map.uc`, `lifecycle.uc`, `lock.uc`, `state.uc`, `wan-policy.uc` | [Feed WAN modules](../../openwrt-feed/luci-app-fwlive/current/wan/) |

### Research and historical builds

| Area | Retain for |
| --- | --- |
| PID namespace `guest/`, `shared-admission/`, `installed/` and `installed/legacy-x86/` | Worker lifetime, shared slots, installed peers and legacy comparisons. See the [installed experiment](../../experiments/ucode-rpcd-pidns/installed/README.md). |
| Poll `native-reply/` and `static-handoff/` | [Reply bounds](../../experiments/ucode-rpcd-poll/native-reply/README.md) and [worker argument comparisons](../../experiments/ucode-rpcd-poll/static-handoff/README.md). |
| Poll `legacy/` and `legacy/package/` | [Older IPK owner-loss trials](../../experiments/ucode-rpcd-poll/legacy/README.md). |
| Poll `package/`, `integrated/` and its `browser/`, `split-peers/`, `upgrade-hooks/` | [Private APK trials](../../experiments/ucode-rpcd-poll/package/README.md), browser captures, peer staging and package hook ordering. Retain versioned results with their recipes. |
| WAN `apk-hook-lab/` including `files/`, `current-apk-lab/` and `current-apk-applied/` | [Removal hooks](../../experiments/wan-contract/apk-hook-lab/README.md), [staged package](../../experiments/wan-contract/current-apk-lab/README.md) and [applied firewall](../../experiments/wan-contract/current-apk-applied/README.md) comparisons. |
| WAN `dispatcher/` and `c1-apk*` | Host reply replay, guest transaction cases and package changes. The session harness also loads `c1-apk.py` and reads `c1-apk-guest.sh`. |

## Test fixtures

The [general fixtures](../../tests/fixtures/) contain 23 paths. The [CodeQL controls](../../tests/codeql-ucode/fixtures/) contain another 15.

| Group | Paths | Consumers |
| --- | ---: | --- |
| `logread-*.json` | 5 | Parser and filter tests, poll contract and guest workload tools |
| `luci-*` and `rpc-expect.js` | 4 | Browser harness, view smoke and RPC expectation tests |
| Three `fwlive-ucode-*-driver.uc` files and `fwlive-logging-status-large.js` | 4 | Classifier, resolver and status tests. The status tests import the JS helper without its extension. |
| `adaptive-overlap.sh` | 1 | Adaptive trajectory tests and poll policy tests |
| `feed-index-*` | 7 | Feed version and installation tests. Keep the provenance record with the SDK sample. |
| `apk-adbdump-control.json` | 1 | SDK APK and package lifecycle tests |
| `upstream-cut-extra-locale/` | 1 | Locale pruning in the export tests |
| CodeQL `controls/` and `usr/libexec/` | 15 | The [ucode analysis runner](../../scripts/check-ucode-codeql.py) builds a separate fixture database. Keep its expected paths and line references in sync. |

## Tools and overlapping entry points

Each tracked path under [scripts](../../scripts/) belongs to one group below.
Patterns match the entire relative name, including subdirectories.
Inspect callers as well as documentation. A literal filename search misses rule directories and generated names.

| Paths relative to scripts | Count | Main consumers and purpose |
| --- | ---: | --- |
| `gen-all.sh`, `gen-luci-wrapper.js`, `gen-shell-classifier.js`, `embed-fwlive-css.js`, `normalize-pot-paths.sh` | 5 | Classifier, CSS and translation generation. Used by contributors and checked by generation and template tests. |
| `upstream-cut.sh`, `upstream-logd.py` | 2 | LuCI source export. Used by host integration and package tests. |
| `fwlive-test.sh`, `test-native-host.sh`, `lib/native-contracts.sh`, `lib/fwlive-*`, `ensure-busybox-awk.sh`, `busybox-awk-*`, `install-host-jshn.sh`, `jshn-pins.txt` | 9 | Host and native CI. Includes prerequisite pins and shared contracts. |
| `ast-grep-rules/*`, `fwlive-ast-grep.sh`, `fwlive-shellcheck.sh`, `shellcheck-baseline.txt`, `check-ucode-codeql.py` | 7 | Static checks in the host and ucode jobs. [sgconfig.yml](../../sgconfig.yml) selects the rule directory. |
| `ci-*.sh`, `lib/*ci-paths.sh`, `formal-*`, `z3-*` | 12 | Workflow path decisions, model replay and solver checks in the formal and host workflows. |
| `coderabbit-pr-watch.sh`, `fwlive-linkcheck.sh`, `lib/linkcheck*`, `capture-fwlive-screenshots.mjs`, `serve-view-harness.mjs`, `gen-logread-fixture.sh` | 7 | Review monitoring, documentation checks, screenshot capture, browser harness and CLI test data. |
| `docker-sdk*`, `get-sdk.sh`, `feeds.lock/*`, `lib/feeds-lock.sh`, `lib/sdk-*`, `lib/repack-poll-runtime.py` | 14 | SDK matrix and feed inputs for builds, publication and package experiments. The standalone SDK downloader also has pin tests. |
| `guard-*`, `publish-packages.sh`, `stage-optional-apk-feed.sh`, `lib/feed-*`, `validate-feed-*`, `verify-reproducible-build.sh`, `wait-feed-pages.sh` | 12 | [Publication workflow](../../.github/workflows/publish-packages.yml), feed validation and installation checks. Keep release controls together. |
| `validate-openwrt*`, `validate-baseline.sh`, `lib/validate-matrix.sh` | 6 | [Validation matrix](../validation-matrix.md) and compatibility entry points. |
| `docker-rootfs-*`, `run-openwrt-x86-experiment.sh`, `lab-*` | 5 | [Root filesystem trial](../openwrt-rootfs-x86-docker.md) and [lab entry points](../../lab/README.md). |
| `agent-build-and-deploy.sh`, `download-openwrt-*`, `run-openwrt-*-qemu.sh`, `qemu-install-*`, `qemu-wait-*`, `qemu-lab-*`, `lib/qemu-lab-*` | 10 | Guest preparation and installation for the validation matrix and operator commands. |
| `qemu-forwarding-*`, `lib/qemu-forwarding-*`, `memory-census.sh`, `fork-census.sh`, `qemu-adaptive-*`, `qemu-layer2-*`, `qemu-budget-*` | 11 | [Performance lab](qemu-lab.md), forwarding tests and resource measurements. |
| `qemu-installed-native-smoke.py`, `lib/installed-native-guest.sh`, `qemu-acl-session-smoke.sh`, `qemu-security-*`, `lib/poll-session.uc`, `fwlive-ubus-read.sh`, `fwlive-rules-ubus.sh` | 7 | Installed RPC smoke, ACL and session controls, manual rule inspection. C1 smoke also loads the installed runner. |
| `qemu-logging-*`, `qemu-reload-*`, `qemu-reset-*`, `qemu-uci-*` | 4 | WAN removal, rollback and staged edit checks in disposable guests. |
| `qemu-chip-*`, `qemu-i18n-*`, `qemu-playwright-*`, `qemu-proto-*`, `qemu-smoke-*`, `qemu-theme-*`, `qemu-ui-*`, `fwlive-*-ping-log.sh` | 10 | Browser and guest smoke suite, traffic generation and language checks. |

**Compatibility decision.** Both version-specific validation wrappers delegate to
[`validate-openwrt.sh`](../../scripts/validate-openwrt.sh).
The [lab guide](../../lab/README.md) still references the 23.05 wrapper.
No direct in-tree caller appeared for the [24.10 wrapper](../../scripts/validate-openwrt-24.10.sh).
Check external users before considering retirement. The separate matrix runner iterates across versions.

**Manual tools.** Keep the root filesystem installer, rules query, lab start and stop commands,
memory census, adaptive flood, layer 2 performance and reload checks.
Their users include people following the [SDK guide](../sdk-build-matrix.md),
[acceptance criteria](../fwlive-acceptance.md), [environment](environment.md) and [lab procedures](qemu-lab.md).
No deletion follows from a missing code reference.

## Where to look for decisions

| Question | Start here | Historical context |
| --- | --- | --- |
| What behavior should I test? | [Acceptance](../fwlive-acceptance.md) and [test approach](test-approach.md) | [Design target](../fwlive-ui-design-target.md) and [OPNsense comparison](../opnsense-liveview-parity.md) |
| Which plans are active? | [Maintenance tracker](https://github.com/lucas-albers-lz4/fwlive/issues/1753) and its child issues | [Product roadmap](../ROADMAP.md) includes historical plans. Check the release and current sources before implementing an old stage. |
| Which package did a measurement cover? | [RPC routes](ucode-rpc-validation.md#shipped-routes) and [package evidence](ucode-rpc-validation.md#package-evidence) | [Installed C1 pair](../evidence/issue-1667/installed.md) and [rebuilt comparison](../evidence/issue-1667/rebuilt.md) identify different inputs. Retain manifests and measurements together. |
| What is the security requirement? | [Security model](security-model.md) and [controls](security-review.md#controls-in-force) | [Audit history](security-review.md#audit-history) records past reviews. |
| What does a check establish? | [Proof classes](security-review.md#proof-classes), [surface map](security-review.md#surface-coverage-map) and [CodeQL coverage](ucode-rpc-validation.md#ucode-codeql-coverage) | [Evidence archive](../evidence/) contains dated results. Read the revision and limitations first. |
| What still needs attention? | [Open items](security-review.md#open-findings), [accepted residuals](security-review.md#accepted-residuals) and [limits](security-review.md#what-this-pass-could-not-prove) | Follow the [private reporting procedure](../../SECURITY.md) for vulnerabilities. |

## Before proposing a relocation

1. Scope one source group in a separate issue. List its callers, symlinks and historical replay commands.
2. Review the proposed source, packaging and test changes under the [review procedure](pr-cycle.md).
3. From clean before and after checkouts, export each revision to a new directory with `--local-native`.
   Repeat with `--wan-shell-control` if a shared source changes.
4. Compare the two app trees and the two library trees for each variant.
   Check relative paths, bytes and executable bits. Keep the revision-specific `LOCAL-ONLY` marker outside the comparison.
5. Run [export and native checks](build-and-test.md#required-native-host-contracts).
   Verify package payloads, installed modes and affected guest replays.
   Check the [packaging selector](../../scripts/lib/packaging-ci-paths.sh) before interpreting a successful CI job.
6. Attach both revisions, the comparisons and test omissions to the relocation proposal.
   Investigate any difference before calling a move behavior-preserving.

To repeat the path survey at a revision, run these commands from its checkout.

```sh
git ls-files experiments | cut -d/ -f2 | sort | uniq -c
git ls-files -s experiments | awk '$1 == "120000" { print $4 }'
git ls-files scripts tests/fixtures tests/codeql-ucode/fixtures
git grep -n 'experiments/' -- scripts tests .github
```

Inspect relative imports, build recipes and guest bundles within [experiments](../../experiments/) separately.
