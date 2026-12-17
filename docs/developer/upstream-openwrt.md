# Upstream to `openwrt/luci`

Owner for cutting `luci-app-fwlive` into the official LuCI tree and filing the
upstream PR. Publish checklist pointer:
[`../github-publish-checklist.md`](../github-publish-checklist.md).
Issue and PR review requirements: [pr-cycle.md](pr-cycle.md).

This monorepo is the development home.
The luci PR is a **copy**, not a move.
The signed binary feed and `src-link` stay for users who do not use snapshots.

## Maintenance model

This section answers questions from LuCI maintainers.
The package README has a link to this section.

### Which tree wins

| Tree | Role |
|------|------|
| **[lucas-albers-lz4/fwlive](https://github.com/lucas-albers-lz4/fwlive)** | Primary source. Develop, test, release, and cut from this tree. |
| **`openwrt/luci` `applications/luci-app-fwlive/`** | Snapshot for OpenWrt snapshot images and the luci feed. |
| **Signed binary feed** | Second install path for users who do not use snapshots. Not a second source of truth. |

If the two trees disagree, **this monorepo wins**.
The next run of `./scripts/upstream-cut.sh` replaces the luci copy (code and `.pot`).
Do not use the luci tree as a second place to develop the app.

### Generated / snapshot files

Some shipped files are **snapshots** generated here (`CLASSIFY_SPEC` →
`./scripts/gen-all.sh`). The luci copy is those bytes. Cut headers may
label them as generated; they must not name this GitHub or tell a luci
maintainer not to edit. Snapshot provenance stays in the luci PR body.
If someone patches the luci copy, absorb it here and recut.
Keep `APP_VERSION` in `constants.js` equal to `PKG_VERSION`.
To change the classifier, edit `CLASSIFY_SPEC` in this monorepo, run `./scripts/gen-all.sh`, then cut again.

### Keeping luci current

When we ship a fix or a release, we cut the change into `openwrt/luci` again.
Use the same FormalityCheck path as the first PR.
After Weblate owns `po/<lang>/`, a re-cut must **not** replace those locale files.
Re-cut only code and `.pot` ([After merge](#after-merge-upstream)).

We keep two trees on purpose, with one winner.
We do not use two equal homes (see `luci-app-https-dns-proxy` as a bad example).
Send fixes to fwlive. Do not leave long-lived patches only in luci.

### Why not `PKG_SOURCE`

We looked at a `PKG_SOURCE` / tarball package. We **do not** use that design:

- LuCI apps usually live **in the tree** under `applications/`
- After merge, **Weblate** owns `po/<lang>/` in luci. A GitHub download still needs version bumps and still has two places to update
- Snapshot and image builders expect a plain tree. They must not fetch from the network when they build the package

An in-tree snapshot with a clear “fwlive wins” rule fits LuCI practice better than an out-of-tree tarball.

## Where it lands

| Place | Role | First PR? |
|-------|------|-----------|
| [`openwrt/luci`](https://github.com/openwrt/luci) `applications/luci-app-fwlive/` on **master** | Official LuCI apps; snapshot images pull this as the luci feed | **Yes** |
| `openwrt/luci` `openwrt-24.10` (etc.) | Stable luci branch | Later cherry-pick after master |
| [`openwrt/packages`](https://github.com/openwrt/packages) | Community packages feed | No |
| [`openwrt/openwrt`](https://github.com/openwrt/openwrt) `package/` | Core firmware; consumes the luci feed | No |
| This repo’s signed feed | Out-of-tree install | Parallel track; not a substitute |

“Filing to master” means **`openwrt/luci` `master`**. That still arrives as a
**feed** from OpenWrt’s point of view.

## Prep in this repo

1. Keep rpcd `list` keys = methods only (values = args objects). Do not
   advertise reply fields (e.g. `backend` belongs on `rules`, not `list`).
2. Run [`../../scripts/upstream-cut.sh`](../../scripts/upstream-cut.sh)
   (output: `out/upstream/luci-app-fwlive/`). The script:
   - Refuses uncommitted edits under `openwrt-feed/luci-app-fwlive/` (`--allow-dirty` to override)
   - `git subtree split` onto a temporary branch (`--replace` updates `upstream/luci-app-fwlive`)
   - Rewrites `include ../../luci.mk`, drops feed-wiring Makefile header
   - Drops every `po/<lang>/` directory except `po/templates` (first luci
     PR is `.pot` only; empty locale dirs still make luci.mk emit
     `luci-i18n-*` packages). Keep the `.po` files here for the binary feed.
   - Drops `fwlive.css` (view loads `css.js`)
   - Rewrites README / GENERATED / `constants.js` so they do not cite
     monorepo-only paths (`core/`, `openwrt-feed/`, `./scripts/gen-all.sh`).
     Drops README Maintenance / Documentation (no out-of-tree GitHub winner
     in the luci copy; feed README stays). Generated headers are labels only
     (no do-not-edit, no “regenerate upstream”)
   - Keeps `PKG_VERSION` / `PKG_RELEASE` (lockstep with `APP_VERSION`)
   - Verifies file counts and absence of monorepo-only comment paths
3. Run `FWLIVE_I18N_REQUIRE_SCAN=1 ./scripts/fwlive-test.sh` for upstream/release sign-off. In a local OpenWrt checkout at the repository root, the scanner is `openwrt/feeds/luci/build/i18n-scan.pl`; see [Build and test — Fresh .pot source scan](build-and-test.md#fresh-pot-source-scan) for the explicit invocation. Missing scanner prerequisites fail this sign-off path.
4. Run `./scripts/validate-baseline.sh`.
5. If you need guest proof, run the QEMU 24.10 lab
   ([qemu-lab.md](qemu-lab.md)).

## Private native package experiment

Use a clean checkout of both feed packages. This mode requires a new
directory and refuses `--replace` and `--allow-dirty`. It leaves the default
cut, signed feed and legacy IPKs alone. Do not publish the fixture or use it
to update the LuCI PR.

```sh
work=$(mktemp -d)
./scripts/upstream-cut.sh --local-native "$work/pair"
```

The fixture records the source commit in `LOCAL-ONLY`. Copy only
`applications/luci-app-fwlive` and `libs/fwlive-poll-runtime` into the same
disposable LuCI feed. The noarch app requires the target runtime through
`LUCI_DEPENDS`. As in [LuCI's NUT package](https://github.com/openwrt/luci/blob/cd08d96348ba4e44d9a94070caa0ba0ddace3e5e/applications/luci-app-nut/Makefile#L10-L15),
`LUCI_EXTRA_DEPENDS` adds a version floor. The cut derives it from the
runtime recipe. The runtime owns the compiled guards and readers and
requires `ucode-mod-resolv` for PTR. The package solver installs both
required dependencies when the user requests the app. Build-time
preparation applies the private modes after checkout and also runs on
SNAPSHOT without inspecting the release number.
The app owns the single executable RPC entry point, ACL and native WAN
uninstall restore. The cut checks the feed's classifier fingerprint before
rewriting the generator comment. Keeping that fingerprint in both packages
allows a runtime from the same feed revision to recognize the app.

In an isolated SDK, select the app, check that the runtime is selected and
build both packages. Inspect the APKs before any feed repack. Index the
unmodified pair and resolver module locally, then request just the app
against a disposable copy of the target's installed package database.
Check that removing the runtime from the index blocks a fresh install.
Repeat with an older runtime installed and verify the solver upgrades it.
The version floor cannot ensure that a newer runtime has a matching
classifier. Test marker skew and its compatibility fallback separately.

The 2026-12-14 x86/64 probe used 25.12.5, the pinned LuCI makefile and
apk-tools 3.0.5. With scripts disabled in scratch roots, an unversioned
dependency left runtime `1-r4` installed. With `>=1-r5` the solver upgraded
the runtime first, both when adding the app and when upgrading the
`0.1.62-r2` feed app to the `0.1.62-r3` fixture. Removal simulation placed
the app before the runtime. These private packages reuse feed version
numbers. Keep the local index separate from public repositories.

LuCI maintainers still need to agree on the companion's location and
whether a thin executable RPC entry point dispatching to ucode is acceptable.
An SDK build and package selection alone do not establish that agreement,
target coverage or ordinary six-method dispatch. Before any update, qualify
the accepted layout on the intended SDKs and exercise real RPC calls,
permissions, upgrade, downgrade and removal on installed packages.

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

The scan is a **parity check**, not a rewrite: `upstream-cut.sh` already ships
the cut `.pot` with luci-shaped `#:` refs (`applications/luci-app-fwlive/...`)
and luci-tree line numbers, so scanning the copied tree must come out
identical — `tests/fwlive-upstream-cut.test.sh` asserts exactly that when a
scanner is available. Do **not** copy a luci-shaped `.pot` back into this
monorepo: the ref gate here (`tests/fwlive-i18n-source.test.js`) resolves
`openwrt-feed/...` paths. To regenerate the monorepo `.pot`, scan the monorepo
tree and then run `./scripts/normalize-pot-paths.sh` so its `#:` refs stay
repo-relative (`openwrt-feed/...`) — never `/home/...` absolute build-machine
paths (#256).

The POT must include JS `_()` strings **and** the menu title
`Firewall Live View` **and** the ACL description
`Grant access to firewall live log view`.

Then `msgmerge` the feed `.po` files.
The header shape
`msgstr "Content-Type: text/plain; charset=UTF-8"` (no embedded `\n`) is what
luci’s scanner emits for every app — do not “fix” it to a multi-line header;
the next scan will wipe that.

Same commit in luci: package tree + refreshed `.pot`.

## FormalityCheck (luci commit)

Feature branch (not `master`). Subject example:
`luci-app-fwlive: add firewall live view`.

[`formalities.json`](https://github.com/openwrt/luci/blob/master/.github/formalities.json):

- Non-empty body, wrap to 100 characters (not trailers-only)
- Author == `Signed-off-by: Lucas Albers <lucas.b.albers@gmail.com>`
  (no GitHub noreply)
- Verify that the commit author’s email is linked to a verified GitHub account
  (`require_linked_github_account`)
- GPG/SSH signing is **not** required; `check_signature` only validates a
  signature if present
- **Body must describe the actual diff.** Do not claim files or behaviours that
  are not in the commit. A snapshot commit may mention host-side test coverage
  **only if** it says the tests live in the fwlive repo, names the path or PR,
  and does not imply the luci tree contains them (luci ships no `tests/`).
- After squash there is one commit. Say **This commit ships `po/templates`
  only**, not “First commit” (leftover from the pre-squash series). Use the
  same wording in the luci PR body Design notes.

## Filing sequence (prep → luci)

1. **fwlive prep branch** — meet the risk-tiered [pr-cycle.md](pr-cycle.md)
   gate, including review of the final diff and disposition of findings.
2. **Re-cut** with `./scripts/upstream-cut.sh` from merged master (or from the
   final prep tip if filing luci before the prep merge).
3. **Copy + i18n-scan parity check** into the luci feature branch (commands above).
4. **FormalityCheck commit** on that luci branch.
5. **Apply the same risk-tiered review standard to the luci branch**, along with
   any additional `openwrt/luci` reviewer and CI requirements. Request
   CodeRabbit there when configured and required by the elevated tier; if
   unavailable, use the documented independent-review fallback.
6. File against `openwrt/luci` `master` with product/FormalityCheck prose only —
   no bot quotes.

CodeRabbit comments stay on the **fwlive** PR. Apply code into the cut; do not
paste review threads upstream.

## Review waves (after luci PR is open)

Tracking: [fwlive #209](https://github.com/lucas-albers-lz4/fwlive/issues/209),
upstream PR [openwrt/luci#8992](https://github.com/openwrt/luci/pull/8992).

Once the luci PR is filed, `openwrt-ai` and maintainers review in **rounds on
the luci tree**. Each round uses the same split:

1. **Triage** luci threads — blockers vs nits. Do not paste CodeRabbit or other
   bot quotes when replying upstream.
2. **Fix in fwlive** — feature branch with the [pr-cycle.md](pr-cycle.md)
   risk-tiered review gate and current-head checks.
3. **After the fwlive wave merge** — verify upstream is still open **before**
   the next cut (catches accidental auto-close; see
   [Upstream merge safety](#upstream-merge-safety)):
   `gh pr view 8992 --repo openwrt/luci --json state,headRefOid`
4. **Re-cut luci** — from merged fwlive master:
   `./scripts/upstream-cut.sh` → copy into the luci feature branch →
   `i18n-scan.pl` → FormalityCheck commit (still one commit; body says
   “This commit ships `po/templates` only”) → push `luci-app-fwlive-add`.
5. **Reply and resolve on luci** — two separate steps (reply alone is not enough):
   - **Reply inline** on each finding thread: `Fixed in <sha>` + one product /
     FormalityCheck line. Code folded in the snapshot commit; no bot thread dumps.
   - **Resolve the thread** — human: “Resolve conversation” after the reply;
     agent: GraphQL `resolveReviewThread`, then verify `isResolved: true`.

### Upstream CI on fork heads

Upstream heavy checks (Test Build, CodeQL, ESLint) often land
`action_required` on fork heads until a maintainer approves. That is a
**maintainer approval gate, not a failure** — do not retry from the fork.
FormalityCheck green plus the *absence of review findings* is what an agent
can act on; `action_required` itself means request or await maintainer
approval. Local fwlive CI and earlier maintainer-approved upstream runs remain
meaningful signals.

### LuCI client compatibility claims

When a review finding or an in-file comment asserts a browser/API
incompatibility, verify it against the platform floor before acting — LuCI’s
own usage in the tree and the browser support matrix. A code comment is
evidence a claim exists, not that it is true. (Wave 5: an inaccurate
`classList.toggle(name, force)` / “21.02-era” note steered a regression; LuCI
core already uses the two-arg API; IE11 is out of scope.)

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

Worked example: merging fwlive [#255](https://github.com/lucas-albers-lz4/fwlive/pull/255) with
squash subject `fix: openwrt/luci#8992 …` **closed** the upstream PR
[openwrt/luci#8992](https://github.com/openwrt/luci/pull/8992). GitHub treats
closing keywords + `OWNER/REPO#N` (or a github.com URL) as close syntax in
**any** parsed text — PR titles, bodies, and every commit subject/body on the
branch — not only the squash message.

Rules:

1. Reference upstream threads only as `Refs owner/repo#N` (no closing keyword).
2. Closing keywords (`fix`, `fixes`, `fixed`, `resolve`, `resolves`,
   `resolved`, `close`, `closes`, `closed` — case-insensitive) pair **only**
   with same-repo `#N`, where closing an fwlive issue is intentional.
3. Pre-merge audit (wave PRs): case-insensitive grep of the PR title, body, and
   all branch commit messages for a closing keyword followed by a cross-repo
   reference (`owner/repo#N` **or** a github.com `…/pull/N` / `…/issues/N` URL).
   Patterns require PCRE (`grep -P` / `rg`); keywords case-insensitive; `:` after
   the keyword optional:

```regex
(?i)\b(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved)\b\s*:?\s*(?:https?://github\.com/)?[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#\d+
(?i)\b(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved)\b\s*:?\s*https?://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/(?:pull|issues)/\d+
```

4. After each internal wave merge, verify upstream is still open and note the
   head OID **before** the next cut (Review waves step 3).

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

- Re-cut **deltas** (code + `.pot` only). Never clobber Weblate `po/<lang>/`.
- Binary feed stays for non-snapshot users.
- Cherry-pick to `openwrt-xx.yy` only after luci master.

## Out of scope (first luci PR)

Feed split, Stage 6 overlay, relicense, hand `.po` in luci, 25.12 as a merge
gate, SPDX on every JS file, vendoring Node into luci, killing the feed.
