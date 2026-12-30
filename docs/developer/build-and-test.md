# Build and test

## Focused local checks

### Frontend setup

Use [Linux x86_64](environment.md#supported-development-host), Node.js 22.9 or later, npm, sh and awk.
Start at the repository root. For a quick parser and UI check, run `npm run test:fast`.
This check uses Node.js and host tools. It does not launch Chromium.

For browser tests and lint, install the locked dependencies and Chromium.

```sh
npm ci
npx playwright install chromium
npm run doctor
npm run test:frontend
```

If Chromium lacks system libraries, see the [CI setup](../../.github/workflows/fwlive-test.yml).
The diagnostic checks the platform, Node version, sh, awk and lint executables.
It also starts and closes headless Chromium. A missing prerequisite produces a nonzero exit.
The browser harness uses port 8765 by default. Set `FWLIVE_HARNESS_PORT` to use a different port.

### Select a check

| Change | Command | Scope |
| --- | --- | --- |
| Parser or classifier | `npm run test:parser` | Parser agreement, filters, classification, cache and generated files |
| Browser state and styles | `npm run test:ui-unit` | CSS freshness, polling, rendering policy, scheduling, buffering and keyed rows |
| Fast feedback | `npm run test:fast` | Both preceding groups |
| Browser UI | `npm run test:frontend` | Lint, UI unit checks and [mocked Chromium](#renderer-tests-do-not-render) |
| Shell RPC | `npm run test:backend` | [RPC contracts](#rpc-contract-tests) for the feed plugin |
| Ucode or WAN transactions | `npm run test:native` | [Native prerequisites and exported dispatcher](#required-native-host-contracts) |
| Upstream preparation | `npm run test:upstream` | Python 3.11 and Git comparison fixtures, export tests and [required POT scan](#fresh-pot-source-scan) |
| Documentation | `npm run test:links` | Internal links and external URL checks on tracked Markdown |
| Combined local validation | `npm run test:full` | Host and browser CI sequence, upstream checks and native suite |

For upstream and combined checks, set `FWLIVE_I18N_SCAN` to the absolute LuCI scanner path if discovery fails.
Run the [independent edit check](upstream-openwrt.md#check-for-independent-luci-edits) separately against the chosen LuCI commit.
For combined checks, install the [host tools](#parser-tests-fast-no-qemu) and [jshn versions](#real-jshn-compatibility-316) first.
The native suite downloads pinned build inputs. Run it from a clean package checkout.
Check individual suite reports for optional skips. The combined command excludes SDK builds, formal verification, link checks and device tests.

Use these commands during development. Follow the [change workflow](contributing.md#change-workflow)
and [risk-based review procedure](pr-cycle.md) before integration.

## SDK builds

```sh
./scripts/docker-sdk.sh list
./scripts/docker-sdk.sh build --target armsr-armv8 --version 24.10
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
./scripts/docker-sdk.sh build-all          # all version × target cells
```

The SDK writes each app package to
`out/<arch>/<version-label>/fwlive/luci-app-fwlive*.{ipk,apk}`.
For example, `--version 24.10` selects `24.10.8` and `snapshot` selects
`snapshot`. For x86-64 and OpenWrt 24.10, the directory is
`out/x86_64/24.10.8/fwlive/`. The `build-all` command uses a separate
directory for each combination of version and target.

- [SDK build matrix](../sdk-build-matrix.md)
- [Native SDK build without Docker](../minimal-build-sdk.md)

## Parser tests (fast, no QEMU)

Use a Linux x86_64 host. Use macOS only for documentation
and file edits. Refer to [Environment](environment.md) for the host packages.
CI uses Node.js 22.

On Debian or Ubuntu, prepare the host before you start the tests.

1. Install BusyBox, ShellCheck and pipx with `sudo apt install busybox shellcheck pipx`.
2. Install Ruff with `pipx install ruff`.
3. Install ast-grep 0.45.3 with `pipx install 'ast-grep-cli==0.45.3'`.
4. Run `pipx ensurepath`.
5. Start a new shell or update `PATH`.
6. Install the locked host tools with `npm ci` and Node.js 22.9.0 or later.

Check `shellcheck --version` when local host results differ from CI.
The [v0.1.75 host job](https://github.com/lucas-albers-lz4/fwlive/actions/runs/52030566113)
used ShellCheck 0.11.0. Version 0.9.0 reports SC2120 in `coderabbit-pr-watch.sh`.
Version 0.12.0 reports SC2337 in `qemu-forwarding-slo-traffic.sh`.
To reproduce the CI environment, put the matching version first on `PATH` for the test command.

Use these commands for the host suite, the baseline checks and the link checks.

```sh
./scripts/fwlive-test.sh
# or: npm test
./scripts/validate-baseline.sh
./scripts/fwlive-linkcheck.sh    # markdown links + heading anchors + external URLs
```

The `npm test` command runs only the host suite. CI runs
`tests/install-host-jshn.test.sh` before the suite. A separate CI job
runs `npm run test:view` with Playwright and a LuCI mock. To run all three
locally, use `npm run test:ci`. This command needs the jshn installer
prerequisites and the Playwright browsers.

The host suite includes these checks.

| Component | Checks |
| --- | --- |
| Parser | Agreement between `core/` and LuCI `log.js`, schema, filters and CLI pipeline |
| Generated files | Shell classifier generation and LuCI wrapper validation with `./scripts/gen-all.sh` |
| Shell scripts in `root/usr/libexec` | ShellCheck with `./scripts/fwlive-shellcheck.sh` |
| Shipped JavaScript | `./scripts/fwlive-ast-grep.sh` applies the rules in `scripts/ast-grep-rules/` with ast-grep 0.45.3. |

For documentation changes, make sure that the link checks pass. The link
checker validates relative paths and uses GitHub rules for heading anchors.
Refer to [Test approach](test-approach.md) for the selection of tests and
environments.

### BusyBox awk and missing tools

With an empty cache, the BusyBox awk classifier tests need outbound HTTPS,
`curl`, `sha256sum`, `ar`, `tar` and `xz`. The runner downloads the pinned
Debian `busybox-static` 1.37 package from snapshot.debian.org.
It validates the SHA-256 checksum and stores the package and extracted
files in `.cache/busybox-awk-1.37/`. CI uses the pinned SHA-256 checksum
as the cache key.

On each run, the runner validates the package again and creates the
extracted binary and wrapper again. It compares the shell filters with
`SH='busybox sh'`. These variables override the defaults.

| Variable | Setting |
| --- | --- |
| `FWLIVE_BUSYBOX_AWK_DIR` | Cache directory |
| `FWLIVE_BUSYBOX_AWK_URL` | Download URL |
| `FWLIVE_BUSYBOX_AWK_SHA256` | Package checksum |

On a local host with a different architecture, the runner counts the
BusyBox awk test as skipped. On Linux x86_64, a download failure stops the
tests. The tests also fail if `eslint`, `prettier`, `stylelint`, `ruff` or
`busybox` is missing.

For local runs only, `FWLIVE_ALLOW_SKIP=1` lets the runner report these
skips and continue. CI rejects this setting and requires the BusyBox awk
test. Do not count a skipped check as a pass.

### RPC contract tests

Use `npm run test:rpc-contract` for the shell plugin in the package.
The host suite compares method signatures, the package ACL and typed
`rules` replies with the expected results. It uses controlled UCI and nft
fixtures.

For a different implementation, use
`npm run test:rpc-contract -- /path/to/adapter [args...]`.
The runner adds `list` or `call rules` to the command. It sends an empty
JSON object to stdin. The adapter must write one JSON reply to stdout and
exit with status zero.

For `rules`, the runner puts stubs for `uci -q show firewall` and
`nft list ruleset` first on `PATH`. Adapters with native dependencies can
use these variables.

| Variable | Value |
| --- | --- |
| `FWLIVE_RPC_TEST_UCI_SHOW` | Path to the UCI fixture |
| `FWLIVE_RPC_TEST_NFT_RULESET` | Path to the nft ruleset fixture |
| `FWLIVE_RPC_TEST_NFT_STATUS` | Exit status of the dump command |

A failed dump can contain partial output. The host suite covers the source
ACL and host replies. Use the QEMU tests for live rpcd registration,
session ACL enforcement and device behavior.

## Required native host contracts

Use a Linux x86_64 host without pending UCI firewall changes. The
[CI job](../../.github/workflows/fwlive-native-host.yml) lists the Ubuntu
packages. Use the Ubuntu 26.04 toolchain, Node.js 22, Python 3, Git and curl.

From the repository root, do these steps.

1. Run `bash tests/native-host-required.test.sh`.
2. Run `./scripts/test-native-host.sh`.

The runner validates the dependencies and builds them in a temporary
directory. It uses the source versions and checksums from the
[25.12.5 base feed](../../scripts/feeds.lock/25.12.5/feeds.conf).
For ucode, the runner validates and applies
[the OpenWrt backport for const pointers](https://github.com/openwrt/openwrt/commit/d966bd2e2e324d5d58cefc82edf801838bfd10a5).
It then compiles ucode with the upstream warning policy.

The January source keeps the regular expression behavior that the 25.12
fixtures need. The existing helpers supply 25.12 jshn and BusyBox 1.37 awk.

The general runner uses these optional local settings. The dedicated CI
job sets all of them and always runs the
[shared tests](../../scripts/lib/native-contracts.sh). A missing module,
a failed test or a reported skip causes the job to fail.

The dedicated job runs two tests in Bubblewrap namespaces on a fresh
`--local-native` export of the checked-out commit. Keep the package and
export inputs clean.

The [package compatibility test](../../tests/fwlive-native-pair.test.py)
installs the library with its exported Makefile. It checks that the compiled
guard forwards 2,000 lines to a stub ubus and rejects 2,001. It then uses a
stub guard, synthetic grants and stub workers to check that the exported
launcher and dispatcher can use the installed ABI, peer and poll markers.
Removing each marker separately must stop the corresponding request.

The [dispatcher integration test](../../experiments/wan-contract/dispatcher/test-integration.py)
uses strace to check the RPC replies, WAN masks, saved markers and reload
calls in disposable copies of the exported package. It also replays the
dispatcher replies from an interrupted Disable in the exported LuCI view.
The Node harness simulates a failed status read and a delayed reply, then
checks that Refresh only reads and Retry Disable sends one explicit write.

The [export test](../../tests/fwlive-upstream-cut.test.sh) checks the native
app's prepared root and the library's host install against the ucode sources
in Git. It also preprocesses both packages' C recipes to check companion
paths, reader peers, byte limits and deadlines. These are host checks.
The SDK package tests cover the built public feed.

| General runner input | Contracts |
| --- | --- |
| `UCODE_BIN` | Poll and adaptive policy, reverse DNS including resolv, shipped Rules worker RPC replies and input limits, request authorization budget |
| `FWLIVE_TEST_UCI_NATIVE` | WAN transactions, lock races, UCI call budgets, identity and restore under dash and BusyBox sh |
| Both above on Linux | Rules comparison using real UCI output |
| `FWLIVE_NATIVE_UCI` | Logging status and WAN direct, preflight and lifecycle fixtures under both shells |

Both UCI variables specify the same CLI. `UCODE_MODULE_DIR` specifies
the directory with the matching ucode modules. The job uses source
fixtures with isolated configurations and service stubs. Use guest tests
for installed package selection, actual ubus authorization and firewall reloads.

## Native configured-file integration

This optional host test uses a configured log file from OpenWrt 24.10.
It sends the data through the native ucode worker, the RPC filter and
reply, and the LuCI view.

- In an intact file, the test reads a longer log history.
- At the row limit, the test detects a decrease in file size and then a new event.

The fixture supplies authorization, source selection and a stub for
`jsonfilter` extraction.

The build needs CMake, a C compiler, `pkg-config` and the json-c headers.
The test needs Node.js, Python 3, BusyBox and the matching jshn version.

1. Get `ucode-2025.07.18~3f64c808.tar.zst` from the download cache for the 24.10 SDK.
2. Go to the repository root.
3. In the first command below, set `ucode_archive` to the absolute path of that file.
4. Run the commands in sequence.

```sh
ucode_archive=/absolute/path/to/ucode-2025.07.18~3f64c808.tar.zst
printf '%s  %s\n' 55fbff7c527e1fadbda2e038636f39419649841ee63a5f3cdb50b9714b13420c "$ucode_archive" | sha256sum -c -
ucode_host=$(mktemp -d)
tar -xf "$ucode_archive" -C "$ucode_host"
cmake -S "$ucode_host/ucode-2025.07.18~3f64c808" -B "$ucode_host/build" \
  -DCMAKE_BUILD_TYPE=Release -DUBUS_SUPPORT=OFF -DUCI_SUPPORT=OFF \
  -DULOOP_SUPPORT=OFF -DRTNL_SUPPORT=OFF -DNL80211_SUPPORT=OFF -DDIGEST_SUPPORT=OFF
cmake --build "$ucode_host/build" --target ucode fs_lib -j2
./scripts/install-host-jshn.sh --release 24.10
FWLIVE_UCODE="$ucode_host/build/ucode" FWLIVE_UCODE_LIB="$ucode_host/build" \
  node tests/fwlive-native-file-rpc-view.test.js
```

For subsequent runs, use the same build directory. If the jshn installations
use a custom prefix, set `FWLIVE_JSHN_PREFIX`.

## Ucode CodeQL checks

The [fwlive ucode CodeQL workflow](../../.github/workflows/fwlive-ucode-codeql.yml)
validates extraction and analysis results. It uses the released
[codeql-ucode bundle](https://github.com/lucas-albers-lz4/codeql-ucode/releases/tag/v0.1.0-rc.2)
with [codeql-openwrt](https://github.com/lucas-albers-lz4/codeql-openwrt/tree/eca71bc73ba155e3dde5ebc141014cb09f7a2335).

The workflow stages the committed `.uc` files at the paths that the app
and optional runtime use after installation. This includes the legacy
helpers for OpenWrt 23.05 and 24.10. The scan excludes ucode in shell
scripts, experimental fixtures and files from installed packages.

Refer to [Ucode CodeQL coverage](ucode-rpc-validation.md#ucode-codeql-coverage)
for file totals, source checks, and installed handoffs.

The job fails if one of these conditions occurs.

- A module in the package has no reviewed staging path.
- The extractor misses a staged module.
- The analysis receipt fails validation.

CI reports valid rule results for triage and keeps the coverage and
provenance files. To examine the SARIF output, repeat the scan locally.
For confirmed security findings, use [the private advisory process](../../SECURITY.md).

Use a Linux x86_64 host with Git, Python, curl and GNU time.
Authenticate with the GitHub CLI. Use a new output directory for each scan.

```sh
git clone https://github.com/lucas-albers-lz4/codeql-openwrt.git /tmp/codeql-openwrt
git -C /tmp/codeql-openwrt checkout --detach eca71bc73ba155e3dde5ebc141014cb09f7a2335
GH_TOKEN="$(gh auth token)" python3 -B scripts/check-ucode-codeql.py \
  --consumer /tmp/codeql-openwrt --output "$(mktemp -d)/scan" --run-id local
```

### WAN reload source contract

The workflow examines the literal arguments of direct `system` calls in
`installed-entry.uc` and `preflight-entry.uc`. Both calls occur in reload
callbacks. A separate fixture query makes sure that the extractor finds
all six calls, including one in an unrelated module.

The inventory query must exclude the unrelated module and classify each
remaining fixture by file and line. The controls include a nested callback,
a top-level match, a different literal, an escaped string and an indirect
command.

The job stages the locked query pack in the run directory and applies the
warning policy of the consumer. The verified producer bundle supplies
`ucode-all` through `--additional-packs`. The lock file specifies the
versions of the other dependencies. The released suite and its coverage
event keep their existing scope.

This check cannot show which callback runs or rule out other reloads
in the package. It excludes other modules, aliases, non-identifier
callees, data flow, shell and C dispatch, UCI policy and live firewall state.

### Rules read command contract

The query examines two direct `readLines()` calls in the same file in
the Rules worker. Each command must use the expected literal for the
firewall UCI listing or the nft ruleset listing.

The helper must call the imported `popen()` directly with exactly two
arguments. The first argument must be the first formal parameter of the
helper. The second must be the literal read mode. The query rejects
modeled writes to that parameter.

The fixtures include a different or indirect command, a changed sink
argument, an incorrect mode, an extra argument and a reassigned helper
parameter. The query covers direct calls and their apparent local
bindings. It excludes indirect calls and request flow through the
launcher and guard. The smoke test with installed packages shows which
worker runs and which replies it sends.

### WAN and adaptive state-file open contract

The pinned query examines direct `open` calls in the two state modules.
Each staged module must use the named import from `fs` for these calls.

- Two calls create files exclusively with the literals `'wx'` and `0600`.
- One call reopens a file with two arguments and the literal `'r+'`.

The fixtures include the permitted calls, a different creation mode,
wider or missing permissions, an extra reopen argument and a different
import module. The query validates arguments and imports. Only runtime
checks can establish path identity, lock behavior, filesystem races and
the resulting ownership or mode.

### WAN UCI argument contract

The workflow identifies direct calls that use dot notation in the WAN
module `direct.uc`. It applies these rules.

- The named writer must use the literal package `firewall` and option `log` for `set` and `delete`.
- Each expected call to `save`, `revert` or `commit` must have only one argument, the literal `firewall`.

The controls change the package, option, receiver and argument form.
They include an extra argument, a spread argument and optional calls.
The query compares receiver names in the source. It cannot identify a
libuci cursor at runtime or establish section identity, write order,
rollback or commit scope. Native host tests and tests with installed
packages cover those behaviors.

### Poll, Resolver, and Logging Status source contracts

These queries compare the exact call counts in the package sources and
classify fixtures by source line. They also examine the imported names
and lexical relationships at the selected sites.

**Poll.** The three direct calls in `poll-owner.uc` use the imported
reply helpers and the fixed guard path. The capture calls specify the
source and filter stages with the expected deadlines, window and file
limits. The filter reads the source spool. The publish operation uses
the filter result.

Fixtures change the guard, arguments, spool and helper binding.
Runtime tests cover the guarded compatibility collector in
`guarded-reply.uc`.

**Resolver.** The request read uses the imported byte limit plus one.
The JSON parser must use the same local variable after all type, size
and NUL checks pass. The experimental CodeQL model finds a possible local
path from the parsed value. The path ends at the first argument of the
four-argument `resolve()` call imported from `./resolve.uc`.

Fixtures cover a local copy, reassignment, shadowed names and an unguarded
parse. They also change argument position or count. The model stops at
the call. It cannot identify the value on every path or follow the
function body or a runtime callback.

The query also examines the literal resolver load, the PTR
query with one retry, the unchanged `ptr` timeout parameter and a
reverse-owner call. Other fixtures cover a disjunction, missing guards
and replaced or shadowed timeout parameters.

**Logging Status.** The two status modules use the named UCI cursor and
the expected optional load and iteration of `firewall`. The cursor
initializer for the worker load has one `cursor()` branch and one `null`
branch. The query covers named dot calls and literal bracket calls for
the specified UCI operations, including `list_append`, `list_remove` and
`unload`. Fixtures include cursor shadowing, a non-null fallback, other
packages, argument and receiver changes, and direct mutations.

Host tests and tests with installed packages cover shell and C dispatch,
session grants, worker supervision, DNS behavior and UCI transaction effects.

## Fresh .pot source scan

The matching LuCI/OpenWrt checkout supplies `i18n-scan.pl` and its
runtime dependencies. This repository does not contain the scanner.
If the repository root contains the `openwrt/` checkout, use the path
below for the required source comparison.

```sh
FWLIVE_I18N_REQUIRE_SCAN=1 \
FWLIVE_I18N_SCAN="$PWD/openwrt/feeds/luci/build/i18n-scan.pl" \
./scripts/fwlive-test.sh
```

If a Git worktree has no `openwrt/` directory, use the absolute scanner
path from the local checkout. For the upstream cut procedure, refer to
[upstream-openwrt.md](upstream-openwrt.md).

## Formal models (TLA+/TLC)

The `formal/` directory contains the models and TLC configurations.
For the four release checks (TLC, replay, induction and Quint), use a
Linux x86_64 host with these tools.

- Bash, Git and Python 3
- Node.js 22.9.0 or later with npm
- Java 21 or later on `PATH`
- Linux utilities including `flock`, `mktemp`, `awk`, GNU `timeout`, `tar` and `sha256sum`

Before Quint, install the locked Node dependencies with
`npm ci --ignore-scripts`.

Use this command for the full model suite. The suite includes 11 expected
counterexamples. Eight violate invariants and three violate temporal
properties.

```sh
./scripts/formal-tlc.sh
```

The TLC runner downloads the official TLA+ v1.7.4 tools JAR and validates
its SHA-256 checksum before use. Induction and Quint each download the
specified Apalache archive and validate the archive and JAR checksums.
These downloads need `curl` and network access.

To use local copies of the tools, set these variables before the tests.

```sh
export TLA2TOOLS_JAR=/absolute/path/to/tla2tools.jar
export FWLIVE_APALACHE_ARCHIVE=/absolute/path/to/apalache.tgz
```

The runners still validate all checksums. Induction and Quint use the
same Apalache override. Installation of Node dependencies still needs
registry access or an npm cache with the necessary files.

TLC uses a temporary directory for state files and removes them at exit.
To keep a log of each TLC invocation and the runner provenance, set
`FWLIVE_TLC_DIAGNOSTICS_DIR=/path/to/diagnostics`. The state files stay
temporary.

### Rollback replay

After the default model suite, run the TLC replay for rollback capture
and projection separately.

```sh
./scripts/formal-rollback-trace-replay.sh
```

To keep the replay results, set
`FWLIVE_ROLLBACK_TRACE_DIAGNOSTICS_DIR=/path/to/diagnostics`.
These results include raw observations, projection output, generated
replay `.cfg` files and nested TLC stdout. The runner removes temporary
TLC state files at exit.

### Optional native UCI comparison

This test compares selected observations from the replay provider with
the libuci CLI in temporary configuration directories. It covers these
cases.

- Anonymous and canonical reads
- Missing values and explicit zero values
- Staged and reverted changes
- Restoration after a failed reload
- One committed reorder during a failed reload

The test also makes sure that the comparison fails if the replay
provider cannot read a canonical ID. It uses the existing zone fixture for the reorder.
It does not run TLC or reload the firewall.

Use the pinned stock CLI on a disposable host. Make sure that no other
process writes to UCI during the test. Make sure that
`/tmp/.uci/firewall` does not exist. Stock libuci searches the default
delta path even when `-t` changes the save directory.

The comparison confirms that the default delta file is absent before
and after each native CLI invocation and at exit. A marker in the temporary directory records
each violation. The test fails even if the helper hides a read failure.
The test keeps its own configuration and deltas in temporary directories.
It samples the host path only at command boundaries.

The comparison needs Bash, dash, Python, `flock` and the specified CLI.
It limits each subprocess to 30 seconds. To use an existing CLI, specify
its absolute path.

```sh
FWLIVE_NATIVE_UCI=/absolute/path/to/uci python3 tests/fwlive-rollback-native-uci.test.py
```

To reproduce the tested build, use OpenWrt UCI commit
`74f6277aabffc943d026f406df57c22595134c42`. Use a temporary directory
with Git and a C compiler. These commands build the CLI without libubox
and start the comparison.

```sh
git clone https://git.openwrt.org/project/uci.git uci-src
git -C uci-src checkout --detach 74f6277aabffc943d026f406df57c22595134c42
touch uci-src/uci_config.h
cc -O2 -std=gnu99 -DUCI_PREFIX='"/usr"' -Iuci-src \
  uci-src/cli.c uci-src/libuci.c uci-src/file.c uci-src/util.c \
  uci-src/delta.c uci-src/parse.c -o uci
FWLIVE_NATIVE_UCI="$PWD/uci" python3 /absolute/path/to/fwlive/tests/fwlive-rollback-native-uci.test.py
```

On the x86_64 development host, the CLI had this SHA-256 checksum.

`fcd3d2e91e5ebbabd60f585a13a05808b180277c88d2137b1bb9cb48e313dc7b`

The guarded comparison took 3.68 seconds. The binary checksum depends on
the compiler and host. The comparison normalizes canonical IDs and examines
the first `-X show` line that the production helper reads. The results
apply only to the listed behaviors on that host CLI. The replay for each
pull request (PR) keeps its existing fixtures.

### Formal checks in CI

The **formal TLC** workflow runs on PRs and pushes to `master` or `main`.
You can also start it with `workflow_dispatch`. The `formal-tlc` job
always reports a result. It uses `scripts/ci-formal-paths.sh` to skip
TLC only if every changed path is known to be unrelated.

The job runs the full model suite and the separate rollback replay for
any of these conditions.

- Relevant paths or paths without a classification
- Empty diffs or invalid base or head SHAs
- Diff or fetch errors

The standard host suite keeps the tooling integrity checks and the capture
and projection checks.

The GitHub Actions app reports the `formal-tlc` check for the `formal TLC`
workflow. The repository has no required status checks in branch protection
and no rulesets. To make this check mandatory, a repository owner must
add it to branch protection or a ruleset. The repository has no merge
queue. If you add a merge queue, add a `merge_group` trigger.

### Renderer tests do not render

The harness in `tests/lib/load-fwlive-module.js` replaces LuCI `E()`
with `fakeE`. This stub creates plain objects and does not build a DOM.
The tests examine the structure of these objects. **They cannot detect
when an HTML sink receives a value that must go to a text node.**

When you change a renderer, use an `E()` implementation that reproduces
the upstream `dom.append` behavior. Refer to
`.cursor/skills/security-audit/SKILL.md` for the procedure.

Through `luci-e-harness.js`, `tests/lib/load-fwlive-view.js` supplies a
minimal `classList`, `style.setProperty`, `style.removeProperty` and
`querySelector`. The host suite can run map and tint branches such as
`applyTintFallback`. The `probeRowTintPaint` function needs an actual
change in the paint values from `getComputedStyle`. Use the Tier-2
Playwright tests for this function.

## Live View CSS (`fwlive.css` → `css.js`)

1. Edit the styles in `fwlive.css`.
2. Run the command below to embed the CSS in the LuCI module.

```sh
# edit: openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/fwlive.css
node scripts/embed-fwlive-css.js
```

The script regenerates the `styleText` string in `…/fwlive/css.js`.
LuCI injects the CSS at runtime. Do not edit `css.js` by hand.
If the committed file is out of date, `tests/fwlive-theme-css.test.js` fails.

## Installed RPC smoke on OpenWrt 25.12.5

On x86 and ARM64, run the [offline installation test](../evidence/issue-1623-installed-rpc.md) with files from the signed feed.
It covers all six RPC methods over authenticated HTTP.
The test creates disposable guests for the app alone and for the app
with the optional runtime.

## QEMU smoke (guest running)

```sh
./scripts/qemu-wait-guest.sh
./scripts/qemu-install-fwlive.sh
./scripts/qemu-smoke-fwlive.sh
./scripts/qemu-playwright-lab-smoke.sh   # C2: chip-invert + proto-ui + reliability, one browser
./scripts/qemu-proto-ui-smoke.sh   # protocol pair + Detail/Message segments (Playwright)
./scripts/qemu-logging-uninstall-smoke.sh   # uninstall restores WAN log baseline (guest required)
```

These tests cover ubus, rpcd rules, LuCI HTTP access, firewall logs
and restoration of the WAN logging baseline after package removal.

The Playwright tests use real ping traffic and the guest `logger` command.
The command adds synthetic pass and drop messages. The tests make up to
five attempts to find both messages in `logread`. With both actions
present, the action filter changes the visible rows even if the renderer
reuses unchanged rows.

The synthetic messages exercise the parser and UI filters. To confirm
actual firewall logging, use the required
`qemu-smoke-fwlive.sh --require-log-pipeline` check.

## Version validation (full cell)

For one version and architecture, select the applicable command.

```sh
./scripts/validate-openwrt.sh --version 24.10
./scripts/validate-openwrt.sh --version 23.05 --qemu-target x86 --skip-build
```

For all x86 versions with smoke tests, use this command.

```sh
./scripts/validate-openwrt-all.sh smoke-x86 --skip-build
```

Refer to the [validation matrix](../validation-matrix.md) for details.

## Acceptance criteria

Refer to the [acceptance criteria](../fwlive-acceptance.md) for the functional, performance and sign-off requirements.

## CI-friendly sequence

```sh
./scripts/validate-openwrt-all.sh build --sdk-target x86-64
./scripts/validate-openwrt-all.sh smoke-x86 --skip-build
```

The `smoke-x86` command skips **snapshot** because its minimal image has no LuCI.

### Real jshn compatibility (#316)

1. Install `busybox`, `cmake`, a C compiler and `libjson-c-dev`.
2. Run `./scripts/install-host-jshn.sh --all`.
3. Run `./scripts/fwlive-test.sh`.

The installer puts matching libubox binaries and shell libraries in
`~/.cache/fwlive-jshn`. To change this directory, set `FWLIVE_JSHN_PREFIX`.
The installer does not replace system libraries.

The compatibility tests need all three release pairs in
`scripts/jshn-pins.txt` (23.05, 24.10 and 25.12). This applies even if
the shell libraries have identical contents. The command
`bash tests/install-host-jshn.test.sh` tests repeated installations and
version mismatches. The dash tests run separately from the BusyBox ash tests.

The `./scripts/fwlive-test.sh` runner starts `tests/fwlive-logging.test.sh`
as a separate step. It sets `FWLIVE_LOGGING_VIA_RUNNER=1` to prevent a
second run. If you run `tests/fwlive-rpcd-security.test.js` on its own,
it starts the logging suite. That invocation has a two-minute limit for
the suite and a 30-second limit for each command.

The rpcd self-test uses the matching BusyBox and jshn pair for 24.10 by
default. To select a different supported pair, set `FWLIVE_JSHN_RELEASE`.
If the pair is missing, the test fails.

### Quint polling conformance pilot

The `npm run test:formal-quint` command examines the finite polling model.
It replays generated ITF traces against the shipped coordinator and includes
mutation controls. Refer to the [polling fidelity map](../../formal/poll-coordinator/README.md)
for tool versions, setup, event limits, provenance and separate evidence
for view fencing.

### Rollback induction

The `./scripts/formal-induction.sh` script examines safety for arbitrary
histories. It uses initialization, one-step preservation and safety
implication obligations for both Nat and the deployed generation cap.
It also examines cap preservation and rejects a weakened guard.

Use Java 21 or later. The script validates the checksums of the pinned
tools. To keep the evidence, set `FWLIVE_INDUCTION_DIAGNOSTICS_DIR`.
The `formal-tlc` job runs induction separately from finite TLC and
concrete replay. Refer to the [contract and limitations](../../formal/wan-log-lock/README-wan-log-lock.md#inductive-rollback-safety-1322).

## Limited-account browser checks

Use a disposable English-language OpenWrt guest with LuCI on a loopback port, a WAN zone with logging off and no logging blockers. Follow [the account setup](../user/installation.md#limited-luci-accounts). Create three test accounts with the basic LuCI read groups and app read access. Leave the first account there (`app`), add System Log read access for the second (`reader`), and add both System Log read and app write for the third (`writer`).

In the guest, seed an event with `logger -t fw4 'DROP IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.10 PROTO=TCP SPT=12345 DPT=443 LEN=52'`. On the host set `FWLIVE_URL` to the forwarded URL (for example `http://127.0.0.1:8080`). Set `FWLIVE_TEST_USER` and `FWLIVE_TEST_PASSWORD` for each disposable login and run `node tests/fwlive-limited-account.mjs app`, replacing `app` with the corresponding role. Repeat with the feed and upstream packages. The test inspects the controls without changing the firewall.
