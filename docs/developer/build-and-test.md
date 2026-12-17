# Build and test

## SDK builds

```sh
./scripts/docker-sdk.sh list
./scripts/docker-sdk.sh build --target armsr-armv8 --version 24.10
./scripts/docker-sdk.sh build --target x86-64 --version 24.10
./scripts/docker-sdk.sh build-all          # all version × target cells
```

Artifacts: `out/<arch>/<version-label>/fwlive/luci-app-fwlive*.{ipk,apk}`
(e.g. `out/x86_64/24.10.8/fwlive/…`; `--version 24.10` → `24.10.8`;
`snapshot` → `snapshot`). `build-all` writes every version × target cell
under those paths.

Matrix reference: [`../sdk-build-matrix.md`](../sdk-build-matrix.md)  
Native SDK (no Docker): [`../minimal-build-sdk.md`](../minimal-build-sdk.md)

## Parser tests (fast, no QEMU)

Use Node.js 22.9.0 or newer to install the locked host tools. CI runs Node.js 22.

```sh
./scripts/fwlive-test.sh
# or: npm test
./scripts/validate-baseline.sh
./scripts/fwlive-linkcheck.sh    # markdown links + heading anchors + external URLs
```

`npm test` is the host suite only. CI also runs `tests/install-host-jshn.test.sh`
before that suite and `npm run test:view` (mocked-LuCI Playwright) as a
separate job. `npm run test:ci` is the documented combined local path; it
still needs the jshn installer prerequisites and Playwright browsers.

Covers parser sync (`core/` vs LuCI `log.js`), schema, filters, CLI pipeline,
shell codegen + LuCI wrapper gate (`./scripts/gen-all.sh`), and shellcheck on shipped
`root/usr/libexec` scripts (`./scripts/fwlive-shellcheck.sh`), and the invariant
rules for shipped JS (`./scripts/fwlive-ast-grep.sh`, ast-grep 0.45.3, rules in
`scripts/ast-grep-rules/`). The supported test host is Linux x86_64. The host
suite requires `busybox` and `ruff`; on Debian or Ubuntu install them with
`sudo apt install busybox` and `pipx install ruff`. Then run `pipx ensurepath`
and start a new shell (or update `PATH`) before running the suite. macOS is
documentation-only; see [`environment.md`](environment.md).

The BusyBox awk classifier lane needs outbound HTTPS plus `curl`, `sha256sum`,
`ar`, `tar`, and `xz` on a cold cache. It fetches the pinned Debian
`busybox-static` 1.37 package from snapshot.debian.org, verifies its SHA-256,
and stores the package and extracted files under `.cache/busybox-awk-1.37/`;
each run rechecks the package and recreates the extracted binary and wrapper.
CI caches that directory by the pinned artifact SHA-256. `FWLIVE_BUSYBOX_AWK_DIR`,
`FWLIVE_BUSYBOX_AWK_URL`, and `FWLIVE_BUSYBOX_AWK_SHA256` override the cache
directory, URL, and checksum. A non-x86_64 local run reports a counted skip
for this lane. On Linux x86_64, a failed fetch is fatal unless the local run
sets `FWLIVE_ALLOW_SKIP=1`; CI rejects that opt-out and requires the lane.
It runs shell-filter parity as `SH='busybox sh'`.

A missing eslint, prettier, stylelint, ruff, or busybox fails the run.
`FWLIVE_ALLOW_SKIP=1` is the loud opt-out: the runner prints the skip and
continues. CI rejects it. Do not use it to treat a skipped check as a pass.

Docs changes must pass the link checker — it checks relative paths **and**
heading anchors against a GitHub-style slugger.

The criteria for deciding what to test and which environment to use are in
[`test-approach.md`](test-approach.md).

### RPC contract tests

`npm run test:rpc-contract` runs the host contract suite against the shipped
shell plugin. It checks the method signatures, the package ACL, and typed
`rules` replies using controlled UCI and nft fixtures.

To run the same cases against another implementation, use
`npm run test:rpc-contract -- /path/to/adapter [args...]`. The runner appends
`list` or `call rules` to the command, passes an empty JSON object on stdin,
and expects exit status zero with one JSON reply on stdout. The `rules` cases
put `uci -q show firewall` and `nft list ruleset` stubs first on `PATH`.
Adapters with native dependencies can read fixture files from
`FWLIVE_RPC_TEST_UCI_SHOW` and `FWLIVE_RPC_TEST_NFT_RULESET`, with
`FWLIVE_RPC_TEST_NFT_STATUS` giving the dump exit status. A failing dump can
include partial output.

The suite checks the source ACL and host replies. Live rpcd registration,
session ACL enforcement, and device behavior require the QEMU checks.

## Required native host contracts

On Linux x86_64, run `bash tests/native-host-required.test.sh` and
`./scripts/test-native-host.sh` from the repository root. The
[CI job](../../.github/workflows/fwlive-native-host.yml) lists the Ubuntu
packages. Use the Ubuntu 26.04 toolchain, Node.js 22, Python 3, Git and curl.
Choose a host with no ambient UCI firewall changes. The runner verifies and
builds the host dependencies in a temporary directory. The source archives
come from the [25.12.5 base feed](../../scripts/feeds.lock/25.12.5/feeds.conf).
For ucode, the runner verifies and applies [OpenWrt's stable backport of the
const-pointer fix](https://github.com/openwrt/openwrt/commit/d966bd2e2e324d5d58cefc82edf801838bfd10a5)
to that archive before compiling with the upstream warning policy. The
January source preserves the regexp behavior used by the 25.12 contract
fixtures. Existing helpers supply 25.12 jshn and BusyBox 1.37 awk.

The general runner keeps the following local opt-ins. The dedicated job sets
all of them and calls the [shared tests](../../scripts/lib/native-contracts.sh)
unconditionally. Missing modules, failed tests and reported skips fail the job.

| General runner input | Contracts |
| --- | --- |
| `UCODE_BIN` | Poll and adaptive policy, reverse DNS including resolv, request authorization budget |
| `FWLIVE_TEST_UCI_NATIVE` | WAN transactions, lock races, UCI call budgets, identity and restore under dash and BusyBox sh |
| Both above on Linux | Rules comparison using real UCI output |
| `FWLIVE_NATIVE_UCI` | Logging status and WAN direct, preflight and lifecycle fixtures under both shells |

Both UCI variables point to the same CLI. `UCODE_MODULE_DIR` supplies its
matching ucode modules. The job exercises source fixtures with isolated
configurations and stubbed services. Installed package selection, real ubus
authorization and firewall reloads still require guest tests.

## Native configured-file integration

The optional host test follows an OpenWrt 24.10 configured file through the
native ucode worker, the shipped RPC filter and reply, and the LuCI view.
It covers wider lookback in an intact file and an observed shrink followed by
a new event at a full row limit. Authorization and source resolution are
supplied by the fixture, along with a stub for `jsonfilter` extraction.

Use the 24.10 SDK source archive `ucode-2025.07.18~3f64c808.tar.zst` from the
SDK download cache. From the repository root, point `ucode_archive` at that
file. The build uses CMake, a C compiler, `pkg-config`, and json-c headers.
The test also uses Node.js, Python 3, BusyBox and matched jshn.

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

Reuse the build directory for subsequent runs. Set `FWLIVE_JSHN_PREFIX` if
the matched jshn installations use a custom prefix.

## Ucode CodeQL checks

The [fwlive ucode CodeQL workflow](../../.github/workflows/fwlive-ucode-codeql.yml)
uses the released [codeql-ucode bundle](https://github.com/lucas-albers-lz4/codeql-ucode/releases/tag/v0.1.0-rc.2)
with [codeql-openwrt](https://github.com/lucas-albers-lz4/codeql-openwrt/tree/eca71bc73ba155e3dde5ebc141014cb09f7a2335)
to verify extraction and validate the analysis output. It projects the committed
`.uc` files shipped by the app and optional runtime onto their installed paths.
The projection includes the legacy 23.05 and 24.10 helpers. Ucode snippets in
shell scripts, experimental fixtures and actual installed package contents
are outside this source scan.

The job fails if a shipped module lacks a reviewed staging path, the extractor
misses a staged module, or the analysis receipt fails verification. CI reports
valid rule results for triage and retains the coverage and provenance files. Reproduce the scan locally to inspect the SARIF and handle any confirmed
security findings through [the private advisory process](../../SECURITY.md).

Run on Linux x86/64 with Git, GitHub CLI authentication, Python, curl and GNU
time. Use a fresh output directory on each run.

```sh
git clone https://github.com/lucas-albers-lz4/codeql-openwrt.git /tmp/codeql-openwrt
git -C /tmp/codeql-openwrt checkout --detach eca71bc73ba155e3dde5ebc141014cb09f7a2335
GH_TOKEN="$(gh auth token)" python3 -B scripts/check-ucode-codeql.py \
  --consumer /tmp/codeql-openwrt --output "$(mktemp -d)/scan" --run-id local
```

### WAN reload source contract

The workflow checks the literal arguments of direct calls named `system`
in `installed-entry.uc` and `preflight-entry.uc`. Both sites currently
appear in reload callbacks. A separate fixture query verifies extraction
of all six calls, including the one in an unrelated module. The inventory
query must then exclude that module and classify each remaining fixture by
file and line. Controls include the nested callback, a top-level match,
a different literal, an escaped string and an indirect command.

The job stages the locked query pack in the run directory and uses the
consumer’s warning gate. The verified producer bundle supplies `ucode-all`
through `--additional-packs`. The lock file pins the remaining dependencies.
The released suite and its coverage event retain their existing scope.

This check cannot establish package-wide reload exclusivity or prove which
callback runs. Other modules, aliases, non-identifier callees, data flow,
shell and C dispatch, UCI policy and live firewall state are outside its scope.

### Rules read command contract

The workflow checks the two direct, same-file `readLines()` calls in the
shipped Rules worker. Their command argument must be the expected literal
firewall UCI listing or nft ruleset listing. The query also checks the
helper's direct call to the imported `popen()`, with its first formal
parameter as the command, literal read mode, and exactly two arguments.
The query rejects modeled writes to that parameter. Extracted controls
cover a different or indirect command, a changed sink argument, a wrong
mode, an extra argument, and a reassigned helper parameter.

The check covers those direct calls and their apparent local bindings.
The installed smoke establishes worker invocation and observed replies.
Indirect callees and request flow through the launcher and guard are
outside this contract.

### WAN and adaptive state-file open contract

The pinned inventory checks direct calls named `open` in the two state
modules. The shipped projection requires two exclusive creations per
module with literal `'wx'` and `0600`, plus one two-argument `'r+'`
reopen per module. Matching calls must use the source-declared named
import from `fs`.

The fixtures exercise the accepted open and reopen shapes plus a different
creation mode, wider permissions, missing permissions, an extra reopen
argument, and an import from another module. This verifies the call
arguments and import shapes. Path identity, lock behavior, filesystem
races, and resulting ownership or mode are runtime properties.

### WAN UCI argument contract

The workflow inventories direct dot calls to `set`, `delete`, `save`,
`revert`, and `commit` in the shipped WAN `direct.uc`. It requires the
literal `firewall` package and `log` option for the named writer's
`set` and `delete`, and one literal `firewall` argument for the
expected `save`, `revert`, and `commit` sites.

The controls change the package, option, receiver, and argument form,
including an extra argument, spread, and optional calls. The inventory matches
source receiver names. It does not resolve a libuci cursor at runtime or
prove section identity, write ordering, rollback, or commit scope. Native
host and installed-package tests cover those behaviors.

### Poll, Resolver, and Logging Status source contracts

- **Poll.** The three direct helper calls in `poll-owner.uc` use the
  imported reply helpers and fixed guard path. The capture calls use the
  source and filter stages with the expected deadlines, window, and
  file-limit policy. The filter reads the source spool, and publish uses
  the filter result. Fixtures vary the guard, arguments, spool, and
  helper binding. The guarded compatibility collector in `guarded-reply.uc`
  is covered by runtime tests.
- **Resolver.** The request read uses the imported byte limit plus one.
  The JSON parse uses the same local under conjunctive type, size, and NUL
  checks. CodeQL's experimental local flow model must connect the result
  of this parse to the first argument of the four-argument `resolve()`
  call imported from `./resolve.uc`. Controls distinguish a local copy
  from an overwritten or shadowed request, an unguarded parse, a shadowed
  callee, and changes to argument positions or arity. The model checks
  whether the parsed value can reach the call.
  It cannot establish which value arrives on every path, follow the imported
  body, or identify a runtime callback. The inventory also checks the literal
  resolver load and the PTR query with one retry, the unchanged `ptr`
  timeout parameter, and a reverse-owner call. Fixtures cover a disjunction,
  reassignment, a shadowed input, missing guards, and replaced or shadowed
  timeout parameters.
- **Logging Status.** The two status modules contain the named UCI cursor
  and the expected optional load and iteration of `firewall`. The worker's
  load uses a cursor initializer with one `cursor()` branch and one `null`
  branch. The inventory includes named dot and literal bracket calls for the
  listed UCI operations, including `list_append`, `list_remove`, and `unload`.
  Fixtures exercise cursor shadowing, a non-null fallback, other packages,
  argument and receiver changes, and direct mutations.

These contracts compare exact shipped multiplicities and classify fixtures
by source line. Imported names and lexical relationships are checked at the
reviewed sites. Installed and host tests cover shell and C dispatch, session
grants, worker supervision, DNS behavior, and UCI transaction effects.

## Fresh .pot source scan

`i18n-scan.pl` is provided by the OpenWrt LuCI source tree; it is not a file
tracked in this repository. In the local OpenWrt checkout at the repository
root, its path is `openwrt/feeds/luci/build/i18n-scan.pl`. Point the required
source-parity run at it explicitly:

```sh
FWLIVE_I18N_REQUIRE_SCAN=1 \
FWLIVE_I18N_SCAN="$PWD/openwrt/feeds/luci/build/i18n-scan.pl" \
./scripts/fwlive-test.sh
```

The scanner and its runtime prerequisites come from the matching LuCI/OpenWrt
checkout. In a separate Git worktree without `openwrt/`, use the absolute
scanner path from the local checkout instead of `$PWD/openwrt/…`. The upstream
cut procedure is in
[`upstream-openwrt.md`](upstream-openwrt.md).

## Formal models (TLA+/TLC)

The versioned models, TLC configs, and runner are under `formal/` and
`scripts/formal-tlc.sh`. Run the complete model suite, including the eleven
expected counterexample configurations (eight invariant violations and three
temporal-property violations), with:

```sh
./scripts/formal-tlc.sh
```

For all four release formal checks (TLC, replay, induction and Quint), use
Linux x86_64 with Bash, Git, Node.js 22.9.0 or newer with npm, Python 3, Java 21+
on `PATH`, and the usual Linux utilities including `flock`, `mktemp`, `awk`,
GNU `timeout`, `tar` and `sha256sum`. Install the locked Node dependencies with
`npm ci --ignore-scripts` before Quint.

The TLC runner fetches the official TLA+ v1.7.4 tools jar and verifies its
pinned SHA-256 before execution. Induction and Quint each fetch the pinned
Apalache archive and verify both archive and jar checksums. These default
download paths require `curl` and network access. To supply prefetched artifacts:

```sh
export TLA2TOOLS_JAR=/absolute/path/to/tla2tools.jar
export FWLIVE_APALACHE_ARCHIVE=/absolute/path/to/apalache.tgz
```

Both overrides retain checksum validation; the Apalache override is used by
both induction and Quint. They avoid those tool downloads, but Node dependency
installation still requires registry access or a populated npm cache.
TLC state files go into a temporary directory and are removed
when the run finishes. Set `FWLIVE_TLC_DIAGNOSTICS_DIR=/path/to/diagnostics`
to retain a log for each TLC invocation and runner provenance; state files
remain temporary.

The rollback capture/projection suite also has an actual TLC replay step. Run it
as a separate invocation after the default model suite:

```sh
./scripts/formal-rollback-trace-replay.sh
```

Set `FWLIVE_ROLLBACK_TRACE_DIAGNOSTICS_DIR=/path/to/diagnostics` to retain its
raw observations, projection output, generated replay `.cfg` files, and nested
TLC stdout. Temporary TLC state files are still removed at exit.

An opt-in native UCI comparison checks selected replay-provider observations
against a real libuci CLI in temporary configuration directories. It compares
anonymous and canonical reads, absent and explicit-zero values, staged and
reverted changes, ordinary failed-reload restoration, and one committed
reorder during a failed reload. It also confirms that the old missing
canonical-read handler fails the comparison. It uses the existing zone fixture
for the reorder comparison; it does not run TLC or a firewall reload.

```sh
FWLIVE_NATIVE_UCI=/absolute/path/to/uci python3 tests/fwlive-rollback-native-uci.test.py
```

For reproducible host evidence, one tested build uses OpenWrt UCI commit
`74f6277aabffc943d026f406df57c22595134c42`. In a disposable directory with
Git and a C compiler, its CLI can be built without libubox as follows:

```sh
git clone https://git.openwrt.org/project/uci.git uci-src
git -C uci-src checkout --detach 74f6277aabffc943d026f406df57c22595134c42
touch uci-src/uci_config.h
cc -O2 -std=gnu99 -DUCI_PREFIX='"/usr"' -Iuci-src \
  uci-src/cli.c uci-src/libuci.c uci-src/file.c uci-src/util.c \
  uci-src/delta.c uci-src/parse.c -o uci
FWLIVE_NATIVE_UCI="$PWD/uci" python3 /absolute/path/to/fwlive/tests/fwlive-rollback-native-uci.test.py
```

On the development x86-64 host this build's CLI SHA-256 was
`fcd3d2e91e5ebbabd60f585a13a05808b180277c88d2137b1bb9cb48e313dc7b`;
the guarded comparison took 3.68 seconds. Binary hashes depend on compiler
and host.
The check requires Bash, dash, Python, `flock` and the supplied CLI, and bounds
each subprocess to 30 seconds. The per-PR replay continues to use its existing
fixtures. This opt-in comparison normalizes canonical IDs and checks the first
`-X show` line consumed by the production helper. Its scope is the listed
behaviors on the tested host CLI.

Use the pinned stock CLI on a disposable host without concurrent UCI writers
or `/tmp/.uci/firewall`. Stock libuci still searches its default delta path
when `-t` changes the save directory.
The comparison checks the default delta path before and after every native CLI
invocation and at exit. A scratch marker makes a detected violation fail even
when the helper masks a failed read. Its own config and deltas live in scratch
directories. The absence checks sample the host path at command boundaries.

The **formal TLC** Actions workflow runs on pull requests and pushes to
`master`/`main`, and remains available through `workflow_dispatch`. Its
always-reporting `formal-tlc` job uses `scripts/ci-formal-paths.sh` to skip TLC
only when every changed path is explicitly known to be unrelated. Relevant or
unclassified paths, empty diffs, invalid base/head SHAs, and diff/fetch errors
run the full model suite and separate rollback replay. The normal host suite
keeps the cheap tooling-integrity and capture/projection checks.

GitHub check context: `formal-tlc` (workflow: `formal TLC`, GitHub Actions app). Workflow execution does not
make it a required status check. The current repository branch protection has
no required status checks and no rulesets; an owner must add this check to
branch protection or a ruleset. No merge queue is configured; add a
`merge_group` trigger if a merge queue is introduced.

### Renderer tests do not render

`tests/lib/load-fwlive-module.js` stubs LuCI's `E()` as a plain object
constructor (`fakeE`) that never builds DOM. Renderer tests therefore assert on
descriptive objects, which is fine for structure but means **a value reaching an
HTML sink instead of a text node is invisible to them**.

When changing a renderer, make sure that an `E()` reproduces upstream
`dom.append` semantics. Recipe: `.cursor/skills/security-audit/SKILL.md`.

`tests/lib/load-fwlive-view.js` (via `luci-e-harness.js`) now has a minimal
`classList`, `style.setProperty`/`removeProperty`, and `querySelector` so
map/tint branches such as `applyTintFallback` can run in the host suite.
`probeRowTintPaint` still needs a real `getComputedStyle` paint delta, so
that path stays Playwright / Tier-2.

## Live View CSS (`fwlive.css` → `css.js`)

Author styles in plain CSS, then embed into the LuCI module LuCI injects at runtime:

```sh
# edit: openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/fwlive.css
node scripts/embed-fwlive-css.js
```

That regenerates `…/fwlive/css.js` (`styleText` string). Do not edit `css.js` by hand;
`tests/fwlive-theme-css.test.js` fails if the committed file is stale.

## Installed RPC smoke on OpenWrt 25.12.5

[Run the offline signed package smoke](../evidence/issue-1623-installed-rpc.md)
to check all six authenticated HTTP methods on x86 and ARM64. It creates its
own disposable guests for the standalone app and the optional runtime.

## QEMU smoke (guest running)

```sh
./scripts/qemu-wait-guest.sh
./scripts/qemu-install-fwlive.sh
./scripts/qemu-smoke-fwlive.sh
./scripts/qemu-playwright-lab-smoke.sh   # C2: chip-invert + proto-ui + reliability, one browser
./scripts/qemu-proto-ui-smoke.sh   # protocol pair + Detail/Message segments (Playwright)
./scripts/qemu-logging-uninstall-smoke.sh   # uninstall restores WAN log baseline (guest required)
```

Checks: ubus, rpcd rules, LuCI HTTP, firewall log pipeline, uninstall baseline restore.

The Playwright lab bundle seeds synthetic pass and drop messages using guest
`logger`, alongside real ping traffic, and waits up to five attempts for both
messages to appear in `logread`. Mixed actions ensure its action-filter
assertion changes visible rows even when keyed rendering reuses unchanged rows.
The synthetic messages exercise parsing and UI filtering; the required
`qemu-smoke-fwlive.sh --require-log-pipeline` check proves real firewall logging.

## Version validation (full cell)

One version + architecture:

```sh
./scripts/validate-openwrt.sh --version 24.10
./scripts/validate-openwrt.sh --version 23.05 --qemu-target x86 --skip-build
```

All smokeable x86 versions:

```sh
./scripts/validate-openwrt-all.sh smoke-x86 --skip-build
```

Details: [`../validation-matrix.md`](../validation-matrix.md)

## Acceptance criteria

Functional, performance, and sign-off tables: [`../fwlive-acceptance.md`](../fwlive-acceptance.md).

## CI-friendly sequence

```sh
./scripts/validate-openwrt-all.sh build --sdk-target x86-64
./scripts/validate-openwrt-all.sh smoke-x86 --skip-build
```

`smoke-x86` skips **snapshot** (minimal image, no LuCI).

### Real jshn compatibility (#316)

Install `busybox`, `cmake`, a C compiler and `libjson-c-dev`, then run
`./scripts/install-host-jshn.sh --all` before `./scripts/fwlive-test.sh`.
The installer uses matched libubox binaries and shell libraries in
`~/.cache/fwlive-jshn` (`FWLIVE_JSHN_PREFIX` overrides this directory).
No system library is replaced. All three pinned release pairs (23.05, 24.10,
25.12 in `scripts/jshn-pins.txt`) are mandatory in the compatibility gate,
even when their shell libraries have identical contents.
`bash tests/install-host-jshn.test.sh` checks repeat installs and pin mismatch
handling. Ordinary dash tests remain separate from these BusyBox ash tests.
`./scripts/fwlive-test.sh` runs `tests/fwlive-logging.test.sh` as its own
labelled step. `tests/fwlive-rpcd-security.test.js` still execs that file
when run standalone. That invocation allows two minutes for the entire logging
suite. Individual commands keep their 30-second cap. The runner sets
`FWLIVE_LOGGING_VIA_RUNNER=1` to avoid running the suite twice.
The rpcd selftest uses the matched BusyBox/jshn
pair (24.10 by default; select another supported pair with
`FWLIVE_JSHN_RELEASE`). A missing pair is a test failure, not a successful skip.

### Quint polling conformance pilot

`npm run test:formal-quint` checks the finite polling model and replays generated
ITF traces against the shipped coordinator, including mutation controls. Tool
pins, setup, event bounds, provenance, and the separate view-fencing evidence
are in [the polling fidelity map](../../formal/poll-coordinator/README.md).

### Rollback induction

`./scripts/formal-induction.sh` checks arbitrary-history safety through explicit
init, one-step preservation and safety implication obligations, for both Nat and
the deployed generation cap. It also checks cap preservation and rejects a
weakened guard. Java 21+ is required; tooling is pinned and checksummed. Set
`FWLIVE_INDUCTION_DIAGNOSTICS_DIR` to retain evidence. The `formal-tlc` workflow
job runs it separately from finite TLC and concrete replay. See the owning
[contract and limitations](../../formal/wan-log-lock/README-wan-log-lock.md#inductive-rollback-safety-1322).
