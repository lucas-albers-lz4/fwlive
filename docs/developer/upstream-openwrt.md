# Upstream to `openwrt/luci`

This guide gives the procedure to prepare `luci-app-fwlive` for a pull
request in the official LuCI repository. The
[publish checklist](../github-publish-checklist.md) gives the release steps.
The [pull request review procedure](pr-cycle.md) gives the review steps.

The fwlive repository contains the primary source. The LuCI pull request
contains a copy. The signed binary feed and `src-link` remain available
for stable releases.

## Maintenance model

This section answers questions from LuCI maintainers.
The package README has a link to this section.

### Which tree wins

| Tree | Role |
|------|------|
| **[lucas-albers-lz4/fwlive](https://github.com/lucas-albers-lz4/fwlive)** | Primary source. Develop, test, release, and cut from this tree. |
| **`openwrt/luci` `applications/luci-app-fwlive/`** | Snapshot for OpenWrt snapshot images and the luci feed. |
| **Signed binary feed** | Second install path for users who do not use snapshots. Not a second source of truth. |

Use the fwlive source when the two copies differ. The next run of
`./scripts/upstream-cut.sh` replaces the LuCI copy of the code and `.pot`
file. Make changes in the fwlive repository.

### Generated / snapshot files

The fwlive build generates some files from `CLASSIFY_SPEC` with
`./scripts/gen-all.sh`. The LuCI copy contains those generated files.
The headers can identify generated files. Keep the source details in the
LuCI pull request description. Keep GitHub references and instructions for
LuCI maintainers out of the generated headers.

If a maintainer changes the LuCI copy, make the same change in fwlive.
Then prepare a new copy. Keep `APP_VERSION` in `constants.js` equal to
`PKG_VERSION`.

To change the classifier:

1. Edit `CLASSIFY_SPEC` in `core/fwlive-log.js`.
2. Make the same change in `openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js`.
3. Run `./scripts/gen-all.sh`.
4. Prepare a new copy.

### Keeping luci current

After a fix or release, prepare a new copy for `openwrt/luci`.
Use the same FormalityCheck procedure as for the first pull request.
If Weblate controls `po/<lang>/`, replace only the code and `.pot` file.
Refer to [After merge](#after-merge-upstream).

Keep fwlive as the primary source. Send fixes to the fwlive repository.

### Why not `PKG_SOURCE`

The LuCI package uses files under `applications/` in the LuCI repository.
This layout gives snapshot and image builders the source in the tree.
These builders must use local files during package builds.

After merge, Weblate controls the LuCI `po/<lang>/` files. The in-tree copy
uses the fwlive repository for source changes and the LuCI tree for
Weblate translations.

## Where it lands

| Place | Role | First PR? |
|-------|------|-----------|
| [`openwrt/luci`](https://github.com/openwrt/luci) `applications/luci-app-fwlive/` on **master** | Official LuCI apps; snapshot images pull this as the luci feed | **Yes** |
| `openwrt/luci` `openwrt-24.10` (etc.) | Stable luci branch | Later cherry-pick after master |
| [`openwrt/packages`](https://github.com/openwrt/packages) | Community packages feed | No |
| [`openwrt/openwrt`](https://github.com/openwrt/openwrt) `package/` | Core firmware; consumes the luci feed | No |
| This repo’s signed feed | Out-of-tree install | Parallel track; not a substitute |

The first pull request goes to the `master` branch of `openwrt/luci`.
OpenWrt uses that repository as the LuCI feed.

## Prep in this repo

1. Use only method names as keys in the rpcd `list` reply. Use argument objects as the values.
   Reply fields such as `backend` belong in the `rules` reply.
2. Run [`../../scripts/upstream-cut.sh`](../../scripts/upstream-cut.sh).
   The script writes the result to `out/upstream/luci-app-fwlive/`.

   The script does these operations:

   - It refuses uncommitted changes under `openwrt-feed/luci-app-fwlive/`.
     `--allow-dirty` removes this restriction.
   - It uses `git subtree split` to make a temporary branch.
     `--replace` updates `upstream/luci-app-fwlive`.
   - It sets the Makefile include to `include ../../luci.mk` and removes the feed header.
   - It removes all locale directories except `po/templates`. Empty locale
     directories also cause `luci.mk` to create `luci-i18n-*` packages. The
     fwlive repository keeps the `.po` files for the binary feed.
   - It removes file polling from the exported rpcd helper, adaptive reply,
     event buffer and view. The feed retains legacy file support. The export
     drops the file-only warning from the template and remaps view references.
     Run `tests/fwlive-upstream-cut.test.sh` with the scanner enabled after
     changes to those sources.
   - It removes `fwlive.css`. The view loads `css.js`.
   - It removes references to `core/`, `openwrt-feed/`, and `./scripts/gen-all.sh`
     from the copied README, GENERATED file, and `constants.js`. It removes the
     Maintenance and Documentation sections from the copied README. The feed
     keeps its README. The generated headers identify the files without instructions.
   - It keeps `PKG_VERSION` and `PKG_RELEASE`. `PKG_VERSION` stays equal to `APP_VERSION`.
   - It checks the file count and searches comments for paths specific to this repository.
3. Run `FWLIVE_I18N_REQUIRE_SCAN=1 ./scripts/fwlive-test.sh`.
   An OpenWrt checkout at the repository root contains the scanner at `openwrt/feeds/luci/build/i18n-scan.pl`.
   If a scanner prerequisite is missing, this test fails.
   The [fresh `.pot` source scan](build-and-test.md#fresh-pot-source-scan) gives the complete command.
4. Run `./scripts/validate-baseline.sh`.
5. If you need guest test results, use the [QEMU 24.10 lab](qemu-lab.md).

## Private native package experiment

Use a clean checkout of both feed packages, `experiments/ucode-rpcd/c1/` and `native/luci-app-fwlive/`. Give the command a new
destination directory. This mode refuses `--replace` and `--allow-dirty`.

The command creates a private fixture. Use the fixture only for local tests.
Keep it separate from the public feed and the legacy IPKs.

```sh
work=$(mktemp -d)
./scripts/upstream-cut.sh --local-native "$work/pair"
```

The [native WAN owner](../../native/README.md) is the default for this
fixture. The former `--wan-owner` option is still accepted. For comparison,
use `--local-native --wan-shell-control` in a separate directory. Only that
control installs `fwlive-poll/wan.sh` and the original C1 dispatcher.

The fixture records the source commit in `LOCAL-ONLY`. Copy both directories
into the same isolated LuCI feed.

| Directory | Package | Architecture |
|---|---|---|
| `applications/luci-app-fwlive` | `luci-app-fwlive` | `noarch` |
| `libs/luci-lib-fwlive` | `luci-lib-fwlive` | Target CPU, for example `x86_64` or `aarch64_generic` |

The exporter copies the public `openwrt-feed/fwlive-poll-runtime` source.
The private library uses section `luci` and menu **LuCI → 7. Libraries**.
It retains the explicit `package.mk` recipe, target compiler and install modes.
The alternative [LuCI library build](https://github.com/openwrt/luci/blob/2420aa5d4469984edd7ffa942c58e01c1b4eabe4/luci.mk)
requires a `src/Makefile` for target compilation, stages the install through
`PKG_INSTALL_DIR` and adds a default post-install hook to reload rpcd.
The app already owns RPC registration and the library needs only the private
guard, readers and modules under `/usr/libexec/fwlive-poll-runtime/`.

The private library includes `hot.uc` beside `adaptive-state.uc`. The
exporter increments the feed recipe's release by two. Install the private
app and library as a pair. Private guards through `1-r8` use the old path.
The app selects
`+luci-lib-fwlive` once in `LUCI_DEPENDS` and requires the resulting
version. For example, feed release 7 produces
`LUCI_EXTRA_DEPENDS:=luci-lib-fwlive (>=1-r9)`.
The [LuCI NUT package](https://github.com/openwrt/luci/blob/cd08d96348ba4e44d9a94070caa0ba0ddace3e5e/applications/luci-app-nut/Makefile#L10-L15)
uses the same version mechanism. The library needs `ucode-mod-resolv` for PTR.
Requesting the app should install the compatible library and resolver module.

The library requires `@KERNEL_PID_NS` during OpenWrt package selection.
The Rules and reverse DNS readers start a private PID namespace so
cancellation also stops descendants. The build constraint propagates to
the app through `+luci-lib-fwlive`. It cannot inspect a different running
kernel when installing prebuilt APKs. Verify `CONFIG_PID_NS=y` in the
target kernel configuration. Without it the readers fail before launching
a worker. Do not disable isolation to accommodate a smaller kernel.

The [guard](../../openwrt-feed/fwlive-poll-runtime/src/guard.c) checks
the rpcd parent before dispatch. For `poll`, `rules` and `resolve`, it
arms `PR_SET_PDEATHSIG` before exec and checks the parent again to catch
an exit during setup. This tracks process death, not browser disconnects.
Applying the same policy to WAN writes could interrupt a transaction
after commit. A lost reply gives no assurance that retrying is safe.

The [reader](../../openwrt-feed/fwlive-poll-runtime/src/read-peer.c)
uses a private PID namespace because timing out a pipe read alone cannot
stop grandchildren. The [build flags](../../openwrt-feed/fwlive-poll-runtime/Makefile)
select a fixed worker and limits for each build. Rules gets 64 KiB and
5 seconds, reverse DNS gets 16 KiB and 3 seconds. Collection and output
share one monotonic deadline. These limits exclude end-to-end RPC overhead
and do not guarantee a bound on kernel teardown.

### Complete C1 files in the private cut

The cut takes the app, library and [C1 sources](../../experiments/ucode-rpcd/c1/README.md)
from the commit in `LOCAL-ONLY`. Only the private cut selects C1. It
retains the browser logd cleanup, gettext reference mapping, locale and
CSS pruning, classifier fingerprint check and LuCI include normalization.
The separate app-only export still specializes its shell reader.

The app owns the ACL, WAN removal hook and only RPC entry point.
`root/usr/libexec/rpcd/fwlive` starts the library guard. Its fixed
companion path is `/usr/libexec/fwlive-poll/fwlive.uc`. The standalone
feed guard keeps its shell entry at `fwlive.sh`. The C1 entry loads `dispatcher.uc`
in the guarded process and returns an empty discovery object on load failure.
The app also installs the policy, admission, window, fingerprint,
WAN transaction helpers and independent removal library. The stock companion and shell
readers are absent. No SDK step parses or assembles RPC code.
`Build/Prepare/luci-app-fwlive` restores private modes after Git checkout
for both release and SNAPSHOT builds.

Compare each C1 source file with its copy in the cut and the extracted
APK. Check the installed modes separately.

| C1 source | Package | Installed path | Mode |
|---|---|---|---|
| `fwlive` | App | `/usr/libexec/rpcd/fwlive` | `0700` |
| `entry.uc` | App | `/usr/libexec/fwlive-poll/fwlive.uc` | `0700` |
| `dispatcher.uc` from the native owner | App | `/usr/libexec/fwlive-poll/dispatcher.uc` | `0600` |
| `admission.uc` | App | `/usr/libexec/fwlive-poll/admission.uc` | `0600` |
| `policy.uc` | App | `/usr/libexec/fwlive-poll/policy.uc` | `0600` |
| `dispatch-toggle.uc` | App | `/usr/libexec/fwlive-wan-native/dispatch-toggle.uc` | `0600` |
| `hot.uc` | Library | `/usr/libexec/fwlive-poll-runtime/hot.uc` | `0600` |

Check the ACL, poll fingerprint and WAN modules separately. Under
`/usr/libexec`, both `fwlive-poll/` and `fwlive-wan-native/` must be
`0700`. Their remaining files must be `0600`.

When preparing the two LuCI commits, stage `libs/luci-lib-fwlive` first
with subject prefix `luci-lib-fwlive:`, then `applications/luci-app-fwlive`
with prefix `luci-app-fwlive:`. Check both diffs separately. The cut
contains only the POT. Preserve the Spanish Weblate seed byte for byte
as a separate copy step after verifying the template.

To do the package check:

1. Repeat the check in isolated x86/64 and ARM64 SDKs. Select the app alone.
2. Make sure that the SDK selects the runtime.
3. Build both packages.
4. Inspect the original APK metadata for the two architectures, dependency
   floor, resolver and package conflict. Check the guard and its directory
   have mode `0700`, the readers are executable and the markers have mode `0600`.
5. Index the two original packages and the resolver module in a local feed.
6. Request only the app in a disposable copy of the target package database.
7. Remove the runtime from the index.
8. Make sure that a fresh app installation fails.
9. Add the current runtime to the index again.
10. Install a runtime version below the required minimum in a new disposable root.
11. Request only the app in that root.
12. Make sure that the solver upgrades the runtime.

A newer runtime can have a different classifier fingerprint. Do a separate
check of different marker values and the compatibility path.

### Switching package sources

The public feed keeps the optional `fwlive-poll-runtime` name. Both runtime
packages own the same private files. The exported library declares
`CONFLICTS:=fwlive-poll-runtime` for IPK. OpenWrt 25.12.5 omits that field
from APK metadata. Its
[`FormatDepends` helper](https://github.com/openwrt/openwrt/blob/v25.12.5/include/package-pack.mk#L93-L127)
requires a version constraint, so the library adds the negative dependency
`!fwlive-poll-runtime (>=0)` for APK builds. Verify that the built APK lists
`!fwlive-poll-runtime>=0` in its dependencies.
In-place cross-feed upgrades and downgrades are unsupported. The two apps
can also have identical package names and versions. Keep the indexes separate.

Test only clean switches in a disposable snapshot. Keep one fwlive index
active at a time. Simulate the transaction and stop on unexpected removals
or replacements. Never force an overwrite.

1. Simulate app removal. With the public feed on both architectures, APK
   planned to purge the optional runtime and resolver first. Explicitly
   request the installed companion with `apk add` to retain it in APK world.
   Require this step to leave installed packages unchanged. Simulate app
   removal again and require that only the app will be removed.
2. Remove the app. Verify the saved WAN logging setting, applied firewall rules
   and marker cleanup before removing the companion. The best-effort hook can
   report success even when restore fails. On failure, stop, keep any recovery
   marker and recover with matching helpers or revert the snapshot.
3. Remove the old companion and check for stale helpers. Restart rpcd and
   verify that the object is gone. Check the installed package list and APK
   world against the clean snapshot before selecting the destination index.
4. Request just the destination app. Check its dependency metadata, file
   owners, one `fwlive` registration and all six methods after restarting
   rpcd. Repeat in reverse.

#### Replaying the 1-r5 switch

The [migration runner](../../experiments/ucode-rpcd/c1/migration.py) uses a
networkless OpenWrt 25.12.5 guest with a temporary disk overlay. Run from the
repository root with Python 3.11 or newer, pexpect, mkfs.ext4, qemu-img, the
two QEMU system emulators and ARM virt EFI firmware. x86 uses TCG. Supply
the pinned raw ext4 combined images, the matching base index and resolver
directories, and these two archived feed roots. Each root contains its
public verification key and `25.12/all/` with signed index and APKs.

- `PUBLIC` is the public v0.1.67 feed with optional `fwlive-poll-runtime`.
  The earlier required pair in #1662 has the same package names but different
  bytes and installation semantics.
- `PRIVATE` is the #1665 lab feed with required `luci-lib-fwlive` from
  `11a8394`. The lab uses the [x86](../../experiments/ucode-rpcd/c1/x86_64.sha256)
  and [ARM64](../../experiments/ucode-rpcd/c1/aarch64_generic.sha256) pins.

```sh
lab=experiments/ucode-rpcd/c1/migration.py
python3 "$lab" x86_64 "$X86_IMAGE" "$X86_BASE" "$PUBLIC" "$PRIVATE" "$NEW_X86_RESULTS"
python3 "$lab" aarch64_generic "$ARM_IMAGE" "$ARM_BASE" "$PUBLIC" "$PRIVATE" "$NEW_ARM_RESULTS"
```

Keep the new results directories private. They contain input digests,
the boot command and serial log. The runner rejects changed inputs before
boot. A newly signed index can have different bytes. The guest requests
`luci-app-fwlive=0.1.67-r1` in the sequence public → private → public,
with clean removal after each step. It simulates explicit co-installation
against the opposite index and requires the package conflict each time.

On 2026-12-19, each removal returned the guest to its initial inventory of
182 packages on x86-64 and 205 on ARM64. This evidence covers the installed
1-r5 companions and original dispatchers.

#### Replaying the installed C1 switch across a reboot

Use the archived combined C1 feed for `C1_PRIVATE`. The runner pins its
verification key, signed index, noarch app and the matching target's
`luci-lib-fwlive` 1-r6 APK. The public feed and base inputs are the same as
for the 1-r5 switch. This run uses the installed C1 entry point and helpers
directly from the APKs.

```sh
lab=experiments/ucode-rpcd/c1/migration.py
python3 "$lab" --c1 --kvm x86_64 "$X86_IMAGE" "$X86_BASE" "$PUBLIC" "$C1_PRIVATE" "$NEW_X86_RESULTS"
python3 "$lab" --c1 aarch64_generic "$ARM_IMAGE" "$ARM_BASE" "$PUBLIC" "$C1_PRIVATE" "$NEW_ARM_RESULTS"
```

On x86 without KVM, omit `--kvm` to use TCG. Keep both serial logs and the
input manifests. The first boot switches from public to private and enables
WAN logging with a saved baseline. A guest-initiated reboot exits QEMU, then
the runner starts it again with the same overlay. The second boot requires a
different kernel boot ID. It verifies the package inventory and owners, APK
world, unchanged WAN configuration and marker, a cleared volatile generation,
and the applied WAN rule before any explicit firewall reload. A fresh HTTP
session checks the four read methods before removal. The app's pre-deinstall
restores the saved mask while the library remains installed. Removing the
library then permits clean reinstallation and removal of the public app.

The 2026-12-19 runs used QEMU 8.2.2 with 128 MiB on x86 Q35 KVM and
512 MiB on ARM64 Cortex-A57 TCG. The final removals returned the guests
to their initial inventories of 182 and 205 packages, respectively.

Both switch procedures cover clean removal. In-place replacement, concurrent
calls during removal, interrupted upgrades, IPKs and live router migration
remain outside this test. See the [C1 comparison](../evidence/issue-1667/poll.md)
for performance evidence and the separate promotion gates.

### Previous package evidence

The x86/64 test on 2026-12-14 used the earlier `fwlive-poll-runtime` name.
It used OpenWrt 25.12.5, the pinned LuCI Makefile,
and apk-tools 3.0.5. The test used disposable package roots with scripts
disabled. Without a minimum version, the solver kept runtime `1-r4`.
With `>=1-r5`, it upgraded the runtime before it installed the app. It also
upgraded the runtime before the app upgrade from `0.1.62-r2` to the
`0.1.62-r3` fixture.

In the removal simulation, apk removed the app first. These private
packages reuse feed version numbers. Keep the test index
separate from public repositories.

LuCI maintainers must agree on the runtime package location and the
executable RPC dispatcher for ucode. Before an update, use the accepted
layout to build on the applicable SDKs. Test all six RPC methods and their
permissions on installed packages. Do separate tests for upgrade, downgrade,
and removal.

## Luci-shaped copy + POT

Paths below assume the fwlive monorepo and an `openwrt/luci` checkout as
siblings (adjust if yours differ). The copy starts only after the cut
succeeds. A failed cut leaves the LuCI checkout untouched, even if an
older export is present.

```sh
FWLIVE=/path/to/fwlive
LUCI=/path/to/luci

"$FWLIVE/scripts/upstream-cut.sh" &&
  rm -rf "$LUCI/applications/luci-app-fwlive" &&
  mkdir -p "$LUCI/applications/luci-app-fwlive" &&
  cp -a "$FWLIVE/out/upstream/luci-app-fwlive/." \
    "$LUCI/applications/luci-app-fwlive/" &&
  cd "$LUCI" &&
  ./build/i18n-scan.pl applications/luci-app-fwlive > /tmp/luci-app-fwlive.pot &&
  diff /tmp/luci-app-fwlive.pot \
    applications/luci-app-fwlive/po/templates/luci-app-fwlive.pot
```

The scan gives a comparison file. The cut script already supplies a
`.pot` file with LuCI paths and LuCI line numbers. The two files must be
identical. `tests/fwlive-upstream-cut.test.sh` does this comparison when
it has a scanner.

Keep the LuCI copy of the `.pot` file in the LuCI repository. The fwlive
source check uses paths under `openwrt-feed/`. To update the fwlive file,
scan the fwlive source. Then run `./scripts/normalize-pot-paths.sh`.
Keep the paths relative to the repository. Do not use absolute paths
such as `/home/...` (#256).

The POT contains the JavaScript `_()` strings, the menu title `Firewall Live View`,
and the ACL description `Grant access to firewall live log view`.

Run `msgmerge` for the feed `.po` files. Keep the header that the LuCI
scanner produces, `msgstr "Content-Type: text/plain; charset=UTF-8"`.
The next scan restores this single-line header.

Include the package tree and the new `.pot` file in one LuCI commit.

## FormalityCheck (luci commit)

Create a feature branch. An example subject is
`luci-app-fwlive: add firewall live view`.

The [FormalityCheck configuration](https://github.com/openwrt/luci/blob/master/.github/formalities.json)
gives the commit requirements.

- Write a commit body. Keep each line at a maximum of 100 characters.
- Use the same name and email address for the author and the `Signed-off-by`
  trailer. Use a verified GitHub email address for the author. Do not use a
  GitHub `noreply` address. The check uses `require_linked_github_account`.
- A GPG or SSH signature is optional. If you sign the commit, `check_signature`
  makes sure that the signature is valid.
- Describe the changes in the commit body. If you give host test results,
  identify the source file or pull request in the fwlive repository.
- After squash, use one commit. Use “This commit ships `po/templates` only”
  in the commit body and the LuCI pull request description.

## Filing sequence (prep → luci)

1. Follow the [fwlive PR review procedure](pr-cycle.md) on the preparation
   branch. Complete the review of the final changes.
2. Run `./scripts/upstream-cut.sh` from the merged fwlive `master` branch.
   If the preparation pull request is still open, use its final reviewed commit.
3. Copy the package into the LuCI feature branch. Do the `i18n-scan.pl` check.
4. Create the FormalityCheck commit in the LuCI branch.
5. Apply the review requirements to the LuCI branch. Include the additional
   reviewer and CI requirements from `openwrt/luci`. Request CodeRabbit when
   the elevated review tier requires it. If CodeRabbit is unavailable, use
   the independent review procedure.
6. Open the pull request against `openwrt/luci` `master`. Describe the product
   changes and the FormalityCheck details.

Keep CodeRabbit comments on the fwlive pull request. Apply the applicable
code changes to the LuCI copy.

## Review waves (after luci PR is open)

Tracking: [fwlive #209](https://github.com/lucas-albers-lz4/fwlive/issues/209),
upstream PR [openwrt/luci#8992](https://github.com/openwrt/luci/pull/8992).

The `openwrt-ai` bot and LuCI maintainers review the LuCI copy in rounds.
Use this procedure for each round:

1. Review the LuCI findings. Keep bot review quotes on the fwlive pull request.
2. Make the applicable changes in a fwlive feature branch. Follow the
   [PR review procedure](pr-cycle.md).
3. After the fwlive merge, make sure that the upstream pull request is open.
   Do this check before the next cut. Refer to [Upstream merge safety](#upstream-merge-safety).

   `gh pr view 8992 --repo openwrt/luci --json state,headRefOid`

4. Run `./scripts/upstream-cut.sh` from the merged fwlive `master` branch.
5. Copy the package into the LuCI feature branch. Run `i18n-scan.pl`.
6. Create one FormalityCheck commit. Use “This commit ships `po/templates`
   only” in the body. Push the `luci-app-fwlive-add` branch.
7. Reply to each applicable LuCI thread with `Fixed in <sha>` and a short
   explanation of the change.
8. Resolve each thread after you reply. In the interface, use **Resolve
   conversation**. An agent can use `resolveReviewThread`. Make sure that
   `isResolved` is `true`.

### Upstream CI on fork heads

Test Build, CodeQL, and ESLint can show `action_required` on a fork branch.
A LuCI maintainer must approve these jobs. If a job shows `action_required`,
wait for maintainer approval.

Use the FormalityCheck result and the review findings to assess the pull
request. Local fwlive CI and earlier approved upstream runs give additional
test results.

### LuCI client compatibility claims

If a review finding or source comment asserts a compatibility problem,
compare the claim with the oldest supported platform. Refer to the LuCI
source and the browser support table.

In wave 5, a comment said that the two-argument `classList.toggle()` was
incompatible. This claim caused a regression. LuCI core already uses that
API. The supported browser list excludes Internet Explorer 11.

### Exemplar fwlive PRs per wave

Historical reference for completed waves on
[openwrt/luci#8992](https://github.com/openwrt/luci/pull/8992).
Update the table when a wave PR is **created** (not only when it closes).
Living tracker for the open wave: [fwlive #209](https://github.com/lucas-albers-lz4/fwlive/issues/209).

| Wave | luci review | fwlive PR | What it covered |
|------|-------------|-----------|-----------------|
| Prep | — | [#211](https://github.com/lucas-albers-lz4/fwlive/pull/211) | Cut hardening, phantom rpcd `list` key, first POT refresh |
| 1 | First `openwrt-ai` round | [#228](https://github.com/lucas-albers-lz4/fwlive/pull/228) (on [#227](https://github.com/lucas-albers-lz4/fwlive/pull/227)) | Resolver, awk/jsonfilter classifier, `json_escape` in logging.sh, UCI whitespace, cut README/`SOURCE_DATE_EPOCH` |
| 2 | Round 2 | [#247](https://github.com/lucas-albers-lz4/fwlive/pull/247) (#243–#246) | Resolve double-unwrap, WAN lock probe, rules-map error in UI, Makefile blank |
| 3 | Round 3 | [#253](https://github.com/lucas-albers-lz4/fwlive/pull/253) | Non-sticky rules error, #239 staged-line helpers; timeout diagnostics (revised in wave 4) |
| 4 | Round 4 | [#255](https://github.com/lucas-albers-lz4/fwlive/pull/255) | `timeout_missing` → non-gating `warnings` + backend span; staged-line selftests |
| 5 | Round 5 | [#258](https://github.com/lucas-albers-lz4/fwlive/pull/258) | Document `warnings` expect key; warn-tint degraded backend span; drop inaccurate `classList.toggle` note |
| 6 | BKPepe (squash / README / `#43`) | [#337](https://github.com/lucas-albers-lz4/fwlive/pull/337) | Luci-safe README (no GitHub winner); drop `#43` from shipped comments; squash luci PR |
| 7 | openwrt-ai post-squash (headers / wrap / “First commit”) | [#342](https://github.com/lucas-albers-lz4/fwlive/pull/342) | Cut headers labels-only (B); sticky-dir wrap; FormalityCheck “This commit ships po/templates only” |
| 8 | openwrt-ai 22 Oct 2026 (head `520a4bd`) | [#1374](https://github.com/lucas-albers-lz4/fwlive/pull/1374) | Adaptive hot-floor hold (#1371); targets overflow must not set `truncated` (#1372); unused `committed=` (#1373) |
| 9 | openwrt-ai 22 Oct recut (head `fbbdeb33d`) | [#1376](https://github.com/lucas-albers-lz4/fwlive/pull/1376) | Detail IN/OUT filter-link focus identity (#1375) |
| 13 | openwrt-ai legacy baseline follow-up (head `c640bd341d`) | [#1414](https://github.com/lucas-albers-lz4/fwlive/pull/1414) | Explain recovery when an unbound WAN logging backup blocks Enable |

Process docs for the agent gate live in [#212](https://github.com/lucas-albers-lz4/fwlive/pull/212)
([pr-cycle.md](pr-cycle.md) + this file). Umbrella issues [#216](https://github.com/lucas-albers-lz4/fwlive/issues/216) /
[#242](https://github.com/lucas-albers-lz4/fwlive/issues/242) track child tickets per wave.

## Upstream merge safety

The squash subject in fwlive [#255](https://github.com/lucas-albers-lz4/fwlive/pull/255)
used `fix: openwrt/luci#8992`. GitHub closed the upstream pull request
[openwrt/luci#8992](https://github.com/openwrt/luci/pull/8992). A closing
keyword with a cross-repository identifier or GitHub URL can close the
referenced item. GitHub reads pull request titles and descriptions. It also
reads the subject and body of each commit in the branch.

1. Use `Refs owner/repo#N` for an upstream reference.
2. Use closing keywords only with fwlive `#N` references that you intend to close.
3. Before merge, search the pull request title, description, and branch commit messages.
   Use the following PCRE patterns with `grep -P` or `rg -P`. The patterns
   ignore case and allow a colon after the keyword.

```regex
(?i)\b(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved)\b\s*:?\s*(?:https?://github\.com/)?[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#\d+
(?i)\b(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved)\b\s*:?\s*https?://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/(?:pull|issues)/\d+
```

4. After the fwlive merge, make sure that the upstream pull request is open.
   Record its head commit before the next cut.

## PR-body answers (do not pre-fix)

| Topic | Position |
|-------|----------|
| WAN-log write | Session ACL has no `uci` / `log.read`; rpcd toggles as root; opt-in; `prerm` restores baseline |
| Custom rpcd | Intentional; sessions must not get `log.read` |
| Size / `__selftest` | Leave CLI-only selftests in shipped scripts |
| `prerm` | Undo WAN `log=1`; fail-open |
| Translations | `.pot` only first PR; Weblate after merge |
| `PKG_VERSION` | Keep in the cut (lockstep with `APP_VERSION`) |
| License | State Apache-2.0 in the PR body. `PKG_LICENSE` is already set; do not add `PKG_LICENSE_FILES` (peer LuCI apps) |
| Out-of-tree | New in-tree app, not an LLM redirect heuristic; feed stays |
| Generated files | Snapshots from this repo. See [Maintenance model](#maintenance-model). |
| Dual tree / `PKG_SOURCE` | fwlive wins. Keep the in-tree snapshot. Do not use `PKG_SOURCE`. See [Maintenance model](#maintenance-model). |

## After merge (upstream)

- Replace only the code and `.pot` file. Keep the Weblate files in `po/<lang>/`.
- Keep the binary feed for stable-release users.
- Apply a change to `openwrt-xx.yy` only after it merges into LuCI `master`.

## Out of scope (first luci PR)

The initial LuCI pull request does not include a feed split, the Stage 6
overlay, or a license change. It uses `.pot` translations only. The 25.12
merge gate, SPDX labels in every JavaScript file, and a bundled Node.js
runtime are outside this scope. The existing feed remains available.
