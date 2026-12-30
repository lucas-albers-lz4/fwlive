#!/usr/bin/env bash
# Phase 2 (issue #273): upstream-cut invariants + .pot msgid parity.
# Runs scripts/upstream-cut.sh to a temp dir and pins the luci-shaped output.
# Gap 5 needs i18n-scan.pl (openwrt/luci build tree). Normal CI may skip the
# parity half when its prerequisites are absent. Release/upstream sign-off can
# set FWLIVE_I18N_REQUIRE_SCAN=1 to fail closed instead.
set -euo pipefail

# Keep the split, cleanup and disposable repositories off the caller's Git index.
unset "${!GIT_@}"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
POT="$ROOT/openwrt-feed/luci-app-fwlive/po/templates/luci-app-fwlive.pot"
I18N_REQUIRE_SCAN="${FWLIVE_I18N_REQUIRE_SCAN:-0}"

die() { echo "fwlive-upstream-cut test FAIL: $*" >&2; exit 1; }
ok() { echo "fwlive-upstream-cut test OK: $*"; }
skip_parity() {
	local reason="$1"
	if [[ "$I18N_REQUIRE_SCAN" == 1 ]]; then
		die "msgid parity required but unavailable: $reason"
	fi
	echo "SKIP: msgid parity $reason"
	echo "SUMMARY: upstream-cut structure checks passed; fresh msgid parity SKIPPED"
	echo "fwlive-upstream-cut tests passed with explicit SKIP"
	exit 0
}

[[ "$I18N_REQUIRE_SCAN" == 0 || "$I18N_REQUIRE_SCAN" == 1 ]] \
	|| die "FWLIVE_I18N_REQUIRE_SCAN must be 0 or 1"

CUT_WORK=$(mktemp -d)
PROMOTE_REPO=""
PRODUCTION_REPO=""
PKG=openwrt-feed/luci-app-fwlive
DIRTY_PROBE="$ROOT/$PKG/.upstream-cut-dirty-probe-$$"
# Preserve a pre-existing regenerable split ref; only delete if we created it.
SAVED_UPSTREAM_CUT_SHA=
if git -C "$ROOT" rev-parse --verify refs/heads/upstream/luci-app-fwlive >/dev/null 2>&1; then
	SAVED_UPSTREAM_CUT_SHA=$(git -C "$ROOT" rev-parse refs/heads/upstream/luci-app-fwlive)
fi
_restore_upstream_cut_ref() {
	rm -f "$DIRTY_PROBE"
	rm -rf "$CUT_WORK" ${PROMOTE_REPO:+"$PROMOTE_REPO"} ${PRODUCTION_REPO:+"$PRODUCTION_REPO"}
	if [ -n "${SAVED_UPSTREAM_CUT_SHA:-}" ]; then
		git -C "$ROOT" update-ref refs/heads/upstream/luci-app-fwlive "$SAVED_UPSTREAM_CUT_SHA" >/dev/null 2>&1 || true
	else
		git -C "$ROOT" branch -D upstream/luci-app-fwlive >/dev/null 2>&1 || true
	fi
}
trap _restore_upstream_cut_ref EXIT

echo probe >"$DIRTY_PROBE"
if "$ROOT/scripts/upstream-cut.sh" "$CUT_WORK/dirty" >/dev/null 2>"$CUT_WORK/dirty.err"; then
	die "dirty package tree must refuse the cut"
fi
rm -f "$DIRTY_PROBE"
grep -q 'uncommitted changes' "$CUT_WORK/dirty.err" \
	|| die "dirty refuse missing ($(cat "$CUT_WORK/dirty.err"))"
ok "dirty package tree refuses the cut"

if "$ROOT/scripts/upstream-cut.sh" "$CUT_WORK/a" "$CUT_WORK/b" >/dev/null 2>"$CUT_WORK/extra.err"; then
	die "extra positional must fail"
fi
grep -q 'extra positional' "$CUT_WORK/extra.err" \
	|| die "extra positional message ($(cat "$CUT_WORK/extra.err"))"
ok "second outdir is rejected"

# Drive an invalid package through the complete production wrapper. This is a
# mutation-sensitive wiring check: if the README verifier call is removed or
# hidden in an unreachable path, the cut succeeds and this fixture fails.
PRODUCTION_REPO="$(mktemp -d)"
mkdir -p "$PRODUCTION_REPO/scripts" "$PRODUCTION_REPO/openwrt-feed"
cp -a "$ROOT/$PKG" "$PRODUCTION_REPO/openwrt-feed/"
cp "$ROOT/scripts/"{upstream-cut.sh,upstream-logd.py} "$PRODUCTION_REPO/scripts/"
python3 - "$PRODUCTION_REPO/$PKG/README.md" <<'PY'
from pathlib import Path
import sys

readme = Path(sys.argv[1])
lines = readme.read_text(encoding='utf-8').splitlines(keepends=True)
for index, line in enumerate(lines):
    if line.startswith('| `Makefile` |'):
        lines.insert(index + 1, '| `missing-production-path.js` | fixture-only gate trigger |\n')
        break
else:
    raise SystemExit('could not find the package README Path/Role row')
readme.write_text(''.join(lines), encoding='utf-8')
PY
git -C "$PRODUCTION_REPO" init -q -b main
git -C "$PRODUCTION_REPO" config user.email 'fwlive-test@example.com'
git -C "$PRODUCTION_REPO" config user.name 'fwlive-test'
git -C "$PRODUCTION_REPO" add .
git -C "$PRODUCTION_REPO" commit -q -m 'invalid README path fixture'
if (cd "$PRODUCTION_REPO" && NATIVE_HEAD=refs/heads/no-such-cut ./scripts/upstream-cut.sh "$CUT_WORK/production-invalid") \
	>"$CUT_WORK/production.out" 2>"$CUT_WORK/production.err"; then
	die "production cut accepted the invalid README path fixture"
fi
grep -Fq 'README row names a path the cut does not ship' "$CUT_WORK/production.out" \
	|| die "production cut failed without the README gate diagnostic"
grep -Fq 'missing-production-path.js' "$CUT_WORK/production.out" \
	|| die "production cut diagnostic omitted the invalid fixture path"
ok "production cut runs README gate against the exported artifact"

# A failed split-branch creation must never delete a pre-existing branch.
if (cd "$PRODUCTION_REPO" && bash -ec '
	branch=upstream/luci-app-fwlive-cut-$$
	git branch "$branch"
	printf "%s\n" "$branch" >"$1"
	exec ./scripts/upstream-cut.sh "$2"
' bash "$CUT_WORK/pre-existing-split" "$CUT_WORK/collision") \
	>"$CUT_WORK/collision.out" 2>"$CUT_WORK/collision.err"; then
	die "production cut overwrote a pre-existing temporary branch"
fi
pre_existing_split=$(cat "$CUT_WORK/pre-existing-split")
grep -q 'could not create temporary split branch' "$CUT_WORK/collision.err" \
	|| die "branch collision failed without a useful diagnostic"
[[ $(git -C "$PRODUCTION_REPO" rev-parse "$pre_existing_split") == $(git -C "$PRODUCTION_REPO" rev-parse HEAD) ]] \
	|| die "branch collision deleted or changed the pre-existing ref"
ok "production cut preserves a pre-existing temporary branch"

PROMOTE_REPO="$(mktemp -d)"
git -C "$PROMOTE_REPO" init -q -b main
git -C "$PROMOTE_REPO" config user.email 'fwlive-test@example.com'
git -C "$PROMOTE_REPO" config user.name 'fwlive-test'
git -C "$PROMOTE_REPO" commit -q --allow-empty -m init
git -C "$PROMOTE_REPO" branch split-temp
git -C "$PROMOTE_REPO" branch canonical-name
git -C "$PROMOTE_REPO" commit -q --allow-empty -m split
# split-temp stays at init; move only the current main tip, then point split-temp at it.
git -C "$PROMOTE_REPO" branch -f split-temp HEAD
promote_fn="$(awk '/^upstream_cut_promote_canonical\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"

(
	cd "$PROMOTE_REPO"
	# shellcheck disable=SC1090
	eval "$promote_fn"
	git checkout -q canonical-name
	CANONICAL_SPLIT_BRANCH=canonical-name
	SPLIT_BRANCH=split-temp
	KEEP_SPLIT_BRANCH=0
	canon_before="$(git rev-parse canonical-name)"
	if upstream_cut_promote_canonical; then
		die "checked-out canonical must refuse replace"
	fi
	[[ "$KEEP_SPLIT_BRANCH" == 1 ]] || die "checked-out replace must keep the temp branch"
	git rev-parse --verify split-temp >/dev/null
	[[ "$(git rev-parse canonical-name)" == "$canon_before" ]] \
		|| die "checked-out replace moved the canonical ref"
)
ok "checked-out canonical keeps the verified split"

(
	cd "$PROMOTE_REPO"
	git checkout -q main
	# shellcheck disable=SC1090
	eval "$promote_fn"
	git() {
		if [[ "$1" == branch && "$2" == -f ]]; then
			return 1
		fi
		command git "$@"
	}
	CANONICAL_SPLIT_BRANCH=canonical-name
	SPLIT_BRANCH=split-temp
	KEEP_SPLIT_BRANCH=0
	canon_before="$(git rev-parse canonical-name)"
	if upstream_cut_promote_canonical; then
		die "failed canonical update must refuse replace"
	fi
	[[ "$KEEP_SPLIT_BRANCH" == 1 ]] || die "failed update must keep the temp branch"
	git rev-parse --verify split-temp >/dev/null
	[[ "$(git rev-parse canonical-name)" == "$canon_before" ]] \
		|| die "failed update moved the canonical ref"
)
ok "rename failure keeps the verified split"

(
	cd "$PROMOTE_REPO"
	git checkout -q main
	# shellcheck disable=SC1090
	eval "$promote_fn"
	CANONICAL_SPLIT_BRANCH=canonical-name
	SPLIT_BRANCH=split-temp
	KEEP_SPLIT_BRANCH=0
	want="$(git rev-parse split-temp)"
	upstream_cut_promote_canonical
	[[ "$(git rev-parse canonical-name)" == "$want" ]] || die "replace did not move canonical"
	if git rev-parse --verify split-temp >/dev/null 2>&1; then
		die "replace left the temp branch"
	fi
	[[ "$SPLIT_BRANCH" == canonical-name && "$KEEP_SPLIT_BRANCH" == 1 ]] \
		|| die "replace must keep the canonical name"
)
ok "--replace force-updates canonical before deleting the temp branch"

# The two cut verifiers must fail closed, not merely pass on a good tree: a
# monorepo-shaped ref, an out-of-range line, a referenced-file line-count
# change, or a README row naming a dropped file are the regressions they exist
# for. Extract them the way the promote helper above is exercised.
pot_fn="$(awk '/^upstream_cut_verify_pot_refs\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
row_fn="$(awk '/^upstream_cut_verify_readme_rows\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
artifact_fn="$(awk '/^upstream_cut_verify_artifacts\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
symlink_fn="$(awk '/^upstream_cut_verify_no_symlinks\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
rewrite_fn="$(awk '/^upstream_cut_rewrite_generated_headers\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
guarded_rewrite_fn="$(awk '/^upstream_cut_guarded_rewrite\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
locale_drop_fn="$(awk '/^upstream_cut_drop_locale_dirs\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
locale_verify_fn="$(awk '/^upstream_cut_verify_po_only_templates\(\)/,/^}/' "$ROOT/scripts/upstream-cut.sh")"
[[ -n "$pot_fn" && -n "$row_fn" && -n "$artifact_fn" && -n "$rewrite_fn" ]] \
	|| die "cut verifier functions not found in upstream-cut.sh"
[[ -n "$symlink_fn" && -n "$guarded_rewrite_fn" ]] \
	|| die "cut symlink/rewrite functions not found in upstream-cut.sh"
[[ -n "$locale_drop_fn" && -n "$locale_verify_fn" ]] \
	|| die "cut locale drop/verify functions not found in upstream-cut.sh"
if grep -q 'DROP_PO_LANGS' "$ROOT/scripts/upstream-cut.sh"; then
	die "upstream-cut.sh still uses DROP_PO_LANGS allowlist"
fi
# shellcheck disable=SC1090
eval "$pot_fn"
# shellcheck disable=SC1090
eval "$row_fn"
# shellcheck disable=SC1090
eval "$artifact_fn"
# shellcheck disable=SC1090
eval "$symlink_fn"
# shellcheck disable=SC1090
eval "$rewrite_fn"
# shellcheck disable=SC1090
eval "$guarded_rewrite_fn"
# shellcheck disable=SC1090
eval "$locale_drop_fn"
# shellcheck disable=SC1090
eval "$locale_verify_fn"

# Isolated locale helpers: drop every po/* except templates, and fail closed
# if a leftover directory remains. The production scratch cut below is the
# integration that would still pass on a three-name allowlist.
LOCALE_FX="$CUT_WORK/locale-fx"
mkdir -p "$LOCALE_FX/good/po/templates" "$LOCALE_FX/leak/po/templates" \
	"$LOCALE_FX/leak/po/fr" "$LOCALE_FX/drop/po/templates" \
	"$LOCALE_FX/drop/po/fr" "$LOCALE_FX/drop/po/de"
touch "$LOCALE_FX/good/po/templates/luci-app-fwlive.pot"
touch "$LOCALE_FX/leak/po/templates/luci-app-fwlive.pot"
touch "$LOCALE_FX/leak/po/fr/luci-app-fwlive.po"
touch "$LOCALE_FX/drop/po/templates/luci-app-fwlive.pot"
touch "$LOCALE_FX/drop/po/fr/luci-app-fwlive.po"
touch "$LOCALE_FX/drop/po/de/luci-app-fwlive.po"
upstream_cut_verify_po_only_templates "$LOCALE_FX/good" \
	|| die "locale leftover verify rejected templates-only po/"
if upstream_cut_verify_po_only_templates "$LOCALE_FX/leak" \
	>/dev/null 2>"$LOCALE_FX/leak.err"; then
	die "locale leftover verify accepted po/fr"
fi
grep -Fq 'po/fr still present' "$LOCALE_FX/leak.err" \
	|| die "locale leftover verify did not name po/fr ($(cat "$LOCALE_FX/leak.err"))"
upstream_cut_drop_locale_dirs "$LOCALE_FX/drop"
[ -f "$LOCALE_FX/drop/po/templates/luci-app-fwlive.pot" ] \
	|| die "locale drop removed po/templates"
[ ! -e "$LOCALE_FX/drop/po/fr" ] || die "locale drop left po/fr"
[ ! -e "$LOCALE_FX/drop/po/de" ] || die "locale drop left po/de"
ok "locale drop/verify keep templates and fail closed on leftovers"

FX="$CUT_WORK/verifier-fx"
REL=htdocs/luci-static/resources/fwlive
mkdir -p "$FX/out/po/templates" "$FX/out/$REL" "$FX/pkg/$REL"
printf 'one\ntwo\nthree\n' >"$FX/out/$REL/log.js"
cp "$FX/out/$REL/log.js" "$FX/pkg/$REL/log.js"
touch "$FX/out/Makefile"
mkdir -p "$FX/out/root/usr/share/luci/menu.d" "$FX/out/root/usr/share/rpcd/acl.d"
printf '{}\n' >"$FX/out/root/usr/share/luci/menu.d/fwlive.json"
printf '{}\n' >"$FX/out/root/usr/share/rpcd/acl.d/fwlive.json"
fixture_pot() {
	{
		printf '#: %s\n' "$1"
		printf 'msgid "one"\nmsgstr ""\n'
	} >"$FX/out/po/templates/luci-app-fwlive.pot"
}

fixture_pot "applications/luci-app-fwlive/$REL/log.js:2"
upstream_cut_verify_pot_refs "$FX/out" "$FX/pkg" >/dev/null 2>&1 \
	|| die "pot ref verifier rejected a valid ref"
fixture_pot "applications/luci-app-fwlive/$REL/log.js:9"
upstream_cut_verify_pot_refs "$FX/out" "$FX/pkg" >/dev/null 2>&1 \
	&& die "pot ref verifier accepted an out-of-range line"
fixture_pot "openwrt-feed/luci-app-fwlive/$REL/log.js:2"
upstream_cut_verify_pot_refs "$FX/out" "$FX/pkg" >/dev/null 2>&1 \
	&& die "pot ref verifier accepted a monorepo-shaped ref"
fixture_pot "applications/luci-app-fwlive/$REL/missing.js:1"
upstream_cut_verify_pot_refs "$FX/out" "$FX/pkg" >/dev/null 2>&1 \
	&& die "pot ref verifier accepted an unresolvable ref"
printf 'one\ntwo\nthree\nfour\n' >"$FX/pkg/$REL/log.js"
fixture_pot "applications/luci-app-fwlive/$REL/log.js:2"
upstream_cut_verify_pot_refs "$FX/out" "$FX/pkg" >/dev/null 2>&1 \
	&& die "pot ref verifier accepted a referenced-file line-count change"
ok "pot ref verifier fails closed"

printf '| Path | Role |\n| --- | --- |\n| %s%s/log.js%s | shipped |\n| `root/usr/share/luci/menu.d/*.json` | menu glob |\n| `root/usr/share/rpcd/acl.d/*.json` | ACL glob |\n' '`' "$REL" '`' >"$FX/out/README.md"
printf '| `/etc/fwlive/wan-log-baseline-v2` | runtime state |\n' >>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >/dev/null 2>&1 \
	|| die "README row verifier rejected shipped paths or known globs"
printf '| %s%s/fwlive.css%s | dropped |\n' '`' "$REL" '`' >>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >/dev/null 2>&1 \
	&& die "README row verifier accepted a dangling row"
printf '| Path | Role |\n| --- | --- |\n| `/tmp/unshipped-runtime-state` | invalid absolute path |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/absolute-readme.err" 2>&1 \
	&& die "README row verifier accepted an undocumented absolute path"
grep -q 'absolute path outside the documented runtime allowlist' "$FX/absolute-readme.err" \
	|| die "absolute README path failure did not report the rejected path"
printf '   Path | Role |\n   --- | --- |\n   `missing-indented-file` | dangling |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/indented-readme.err" 2>&1 \
	&& die "README row verifier ignored an indented dangling row"
grep -q 'names a path the cut does not ship' "$FX/indented-readme.err" \
	|| die "indented dangling README failure did not report the missing path"
: >"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/empty-readme.err" 2>&1 \
	&& die "README row verifier accepted an empty README"
grep -q 'no parsed path rows' "$FX/empty-readme.err" \
	|| die "empty README failure did not explain the missing parsed rows"
printf '| Path | Role |\n| --- | --- |\n| Makefile | shipped |\n' >"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/unparseable-readme.err" 2>&1 \
	&& die "README row verifier accepted an unparseable path table"
grep -q 'no parsed path rows' "$FX/unparseable-readme.err" \
	|| die "unparseable README failure did not explain the missing parsed rows"
printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n| `Makefile` (generated) | note |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/mixed-readme.err" 2>&1 \
	&& die "README row verifier ignored an unsupported row beside a valid path"
grep -q 'unsupported row' "$FX/mixed-readme.err" \
	|| die "mixed README failure did not identify the unsupported row"
for orphan_case in blank prose renamed-header; do
	case "$orphan_case" in
		blank)
			printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\n| `missing-after-blank.js` | orphan |\n' \
				>"$FX/out/README.md"
			;;
		prose)
			printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\nThese rows are prose.\n| `missing-after-prose.js` | orphan |\n' \
				>"$FX/out/README.md"
			;;
		renamed-header)
			printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\n| Path | Purpose |\n| --- | --- |\n| `missing-after-renamed-header.js` | orphan |\n' \
				>"$FX/out/README.md"
			;;
	esac
	if upstream_cut_verify_readme_rows "$FX/out" >"$FX/orphan-$orphan_case.err" 2>&1; then
		die "README path verifier accepted an orphan after $orphan_case"
	fi
	grep -q 'unsupported row' "$FX/orphan-$orphan_case.err" \
		|| die "README orphan after $orphan_case was not identified"
done
printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n    | `missing-four-space-row.js` | orphan |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/four-space-row.err" 2>&1 \
	&& die "README path verifier parsed a four-space-indented row as table content"
grep -q 'unsupported row' "$FX/four-space-row.err" \
	|| die "four-space README row was not identified as unsupported"
printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\t| `missing-tab-row.js` | orphan |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/tab-row.err" 2>&1 \
	&& die "README path verifier parsed a tab-indented row as table content"
grep -q 'unsupported row' "$FX/tab-row.err" \
	|| die "tab-indented README row was not identified as unsupported"
printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\n| Path | Role |\n| --- | --- |\n| `po/templates/luci-app-fwlive.pot` | shipped |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >/dev/null 2>&1 \
	|| die "README path verifier rejected repeated valid tables at EOF"
printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\n```text\n| Path | Role |\n| --- | --- |\n| `Makefile` | example |\n```\n\n| Path | Role |\n| --- | --- |\n| `missing-after-fence.js` | orphan |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/closed-fence-readme.err" 2>&1 \
	&& die "README path verifier ignored a second Path/Role table after a closed fence"
grep -q 'names a path the cut does not ship' "$FX/closed-fence-readme.err" \
	|| die "closed-fence README failure did not report the later missing path"
for fence_case in unterminated mismatched suffix; do
	case "$fence_case" in
		unterminated)
			fence_open='```text'
			fence_close=''
			;;
		mismatched)
			fence_open='````text'
			fence_close='```'
			;;
		suffix)
			fence_open='```text'
			fence_close='```not-a-closer'
			;;
	esac
	printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\n%s\n| Path | Role |\n| --- | --- |\n| `missing-after-fence.js` | orphan |\n%s\n' \
		"$fence_open" "$fence_close" >"$FX/out/README.md"
	if upstream_cut_verify_readme_rows "$FX/out" >"$FX/$fence_case-fence-readme.err" 2>&1; then
		die "README path verifier accepted a $fence_case code fence"
	fi
	grep -q 'unterminated code fence' "$FX/$fence_case-fence-readme.err" \
		|| die "$fence_case fence failure did not identify the unclosed fence"
	if grep -q 'names a path the cut does not ship' "$FX/$fence_case-fence-readme.err"; then
		die "$fence_case fence content was parsed as Path/Role inventory"
	fi
done
cat > "$FX/out/README.md" <<'EOF'
| Path | Role |
| --- | --- |
| `Makefile` | shipped |

~~~text`info
| Path | Role |
| --- | --- |
| `missing-inside-tilde-fence.js` | example |
~~~
EOF
upstream_cut_verify_readme_rows "$FX/out" >/dev/null 2>&1 \
	|| die "README path verifier rejected a tilde opener with a backtick in its info string"
printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\n```text`x\n| Path | Role |\n| --- | --- |\n| `missing-after-invalid-fence.js` | orphan |\n```\n' \
	>"$FX/out/README.md"
if upstream_cut_verify_readme_rows "$FX/out" >"$FX/invalid-backtick-fence.err" 2>&1; then
	die "README path verifier accepted an invalid backtick fence hiding a path table"
fi
grep -q 'invalid backtick code fence opener' "$FX/invalid-backtick-fence.err" \
	|| die "invalid backtick fence opener was not identified"
grep -q 'names a path the cut does not ship' "$FX/invalid-backtick-fence.err" \
	|| die "README path verifier skipped inventory rows after an invalid fence opener"
ok "README path verifier rejects invalid, unclosed, and mismatched fences"
printf '| Path | Role |\n| --- | --- |\n| `Makefile` | shipped |\n\n| Token | Meaning |\n| --- | --- |\n| `x` | ordinary code span |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >/dev/null 2>&1 \
	|| die "README path verifier rejected an unrelated code-span table after the inventory"
printf '| Path | Role |\n| Makefile | shipped |\n' >"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/bad-delimiter.err" 2>&1 \
	&& die "README path verifier accepted a missing delimiter at EOF"
grep -q 'invalid delimiter row' "$FX/bad-delimiter.err" \
	|| die "missing README delimiter was not identified"
printf 'outside target\n' >"$FX/outside-existing"
printf '   Path | Role |\n   --- | --- |\n   `Makefile` | shipped |\n   `../outside-existing` | outside |\n' \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/outside-readme.err" 2>&1 \
	&& die "README row verifier accepted an existing target outside the artifact"
grep -q 'resolves outside the cut artifact' "$FX/outside-readme.err" \
	|| die "outside README failure did not report the resolved escape"
printf '| Path | Role |\n| --- | --- |\n| `./%s/log.js` | shipped |\n' "$REL" \
	>"$FX/out/README.md"
upstream_cut_verify_readme_rows "$FX/out" >/dev/null 2>&1 \
	|| die "README row verifier rejected an in-artifact ./ path"
printf '| Path | Role |\n| --- | --- |\n| `root/usr/share/luci/menu.d/*.json` | menu glob |\n' \
	>"$FX/out/README.md"
ln -s "$FX/outside-existing" "$FX/out/root/usr/share/luci/menu.d/escape.json"
upstream_cut_verify_readme_rows "$FX/out" >"$FX/glob-outside.err" 2>&1 \
	&& die "README row verifier accepted a glob matching an outside symlink"
grep -q 'resolves outside the cut artifact' "$FX/glob-outside.err" \
	|| die "outside glob failure did not report the resolved escape"
rm "$FX/out/root/usr/share/luci/menu.d/escape.json"
ok "README row verifier rejects dangling, unsupported, malformed, and outside paths"

# The artifact scan deliberately accepts unrelated URLs/paths and real hex
# colors, while rejecting actual monorepo/tracker leakage anywhere in the tree.
cat >"$FX/out/README.md" <<'EOF'
| Path | Role |
| --- | --- |
| `root/usr/libexec/fwlive-helper.sh` | shipped helper |

See https://openwrt.org/docs/guide-user/base-system/system_configuration,
https://example.org/scripts/gen-all.sh, and https://example.org/manual/#1.
A generic `core/dns` path is not a monorepo source reference. The inline token
`#1` is literal documentation code. This generic URL path is also valid:
https://example.org/openwrt-feed/luci-app-fwlive/Makefile.
https://example.org/lab/runbook and https://example.org/CHANGELOG.md are URLs.
```text
#1
```
EOF
mkdir -p "$FX/out/po/templates" "$FX/out/root/usr/share/fwlive" \
	"$FX/out/root/usr/libexec"
printf ':root { --fwlive-pass-color: var(--fallback, #333333); color: #1234; background: #abcdef; border-color: #123456; }\n' \
	>"$FX/out/root/usr/share/fwlive/colors.css"
printf '# Ordinary helper comment; /etc/fwlive and root/usr paths are valid.\n' \
	>"$FX/out/root/usr/libexec/fwlive-helper.sh"
upstream_cut_verify_artifacts "$FX/out" >"$FX/artifact-safe.out" 2>&1 \
	|| die "artifact scanner rejected legitimate URLs, paths, or hex colors: $(cat "$FX/artifact-safe.out")"
printf '/* issue #333333 */\n' >"$FX/out/root/usr/share/fwlive/color-comment.css"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-comment-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker in a CSS comment"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-comment-tracker.err" \
	|| die "CSS comment tracker was not reported"
rm "$FX/out/root/usr/share/fwlive/color-comment.css"
printf '.fwlive-map { color: #46a546 #333333; }\n' \
	>"$FX/out/root/usr/share/fwlive/multiple-color-tokens.css"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-multiple-color-tokens.err" 2>&1; then
	die "artifact scanner exempted a tracker after another hex token in one declaration"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-multiple-color-tokens.err" \
	|| die "multiple-token CSS declaration did not report its tracker-shaped color"
rm "$FX/out/root/usr/share/fwlive/multiple-color-tokens.css"
printf '.fwlive-map { color: red #333333; }\n' \
	>"$FX/out/root/usr/share/fwlive/trailing-color-token.css"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-trailing-color-token.err" 2>&1; then
	die "artifact scanner exempted a tracker after an unrelated color-property token"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-trailing-color-token.err" \
	|| die "trailing CSS tracker-shaped color was not reported"
rm "$FX/out/root/usr/share/fwlive/trailing-color-token.css"
printf '/* block comment starts\ncolor: #333333;\n*/\n' \
	>"$FX/out/root/usr/share/fwlive/multiline-color-comment.css"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-multiline-comment-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker inside a multiline CSS block comment"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-multiline-comment-tracker.err" \
	|| die "multiline CSS comment tracker was not reported"
printf '/* block comment starts\nno color token here\n*/\ncolor: #abc;\n' \
	>"$FX/out/root/usr/share/fwlive/multiline-color-comment.css"
upstream_cut_verify_artifacts "$FX/out" >"$FX/css-multiline-color.out" 2>&1 \
	|| die "artifact scanner rejected a real CSS color after a multiline comment: $(cat "$FX/css-multiline-color.out")"
rm "$FX/out/root/usr/share/fwlive/multiline-color-comment.css"
mkdir -p "$FX/out/$REL"
cat >"$FX/out/$REL/css.js" <<'EOF'
return baseclass.extend({
	styleText: "\n.fwlive-map {\n\tcolor: #333333;\n}\n"
});
EOF
upstream_cut_verify_artifacts "$FX/out" >"$FX/css-carrier-color.out" 2>&1 \
	|| die "artifact scanner rejected a CSS color in the exact css.js carrier: $(cat "$FX/css-carrier-color.out")"
printf '// issue #333333\n' >>"$FX/out/$REL/css.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-carrier-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker outside css.js styleText"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-carrier-tracker.err" \
	|| die "css.js tracker outside styleText was not reported"
rm "$FX/out/$REL/css.js"
printf 'return baseclass.extend({ styleText: "\\n/* issue #333333 */\\n" });\n' \
	>"$FX/out/$REL/css.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-string-comment.err" 2>&1; then
	die "artifact scanner exempted a tracker in a css.js styleText comment"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-string-comment.err" \
	|| die "css.js styleText comment tracker was not reported"
for fake_style in block line midline regex label; do
	case "$fake_style" in
		block) printf '/* styleText: "color: #333333" */\n' >"$FX/out/$REL/css.js" ;;
		line) printf '// styleText: "color: #333333"\n' >"$FX/out/$REL/css.js" ;;
		midline) printf 'var note = 1; /* styleText: "color: #333333" */\n' >"$FX/out/$REL/css.js" ;;
		regex) printf 'const re = /{styleText: "color: #333333"}/;\n' >"$FX/out/$REL/css.js" ;;
		label) printf 'styleText: "color: #333333";\n' >"$FX/out/$REL/css.js" ;;
	esac
	if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-comment-style-$fake_style.err" 2>&1; then
		die "artifact scanner exempted a tracker in a non-code $fake_style styleText token"
	fi
	grep -q 'numeric tracker reference #333333' "$FX/css-comment-style-$fake_style.err" \
		|| die "css.js $fake_style tracker was not reported"
done
rm "$FX/out/$REL/css.js"
cat >"$FX/out/$REL/css.js" <<'EOF'
return baseclass.extend({
	styleText: "\n/* block comment starts\ncolor: #333333;\n*/\n"
});
EOF
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-multiline-string-comment.err" 2>&1; then
	die "artifact scanner exempted a tracker inside a multiline css.js styleText comment"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-multiline-string-comment.err" \
	|| die "multiline css.js styleText comment tracker was not reported"
cat >"$FX/out/$REL/css.js" <<'EOF'
return baseclass.extend({ styleText: '\n.fwlive-map {\n\tcolor: #333333;\n}\n' });
EOF
if upstream_cut_verify_artifacts "$FX/out" >"$FX/css-unsupported-styletext.err" 2>&1; then
	die "artifact scanner exempted a numeric color in an unsupported styleText form"
fi
grep -q 'numeric tracker reference #333333' "$FX/css-unsupported-styletext.err" \
	|| die "unsupported css.js styleText shape did not fail closed"
rm "$FX/out/$REL/css.js"
cat >"$FX/out/$REL/tint.js" <<'EOF'
'use strict';
var PASS_HEX = '#333333';
EOF
upstream_cut_verify_artifacts "$FX/out" >"$FX/tint-carrier-color.out" 2>&1 \
	|| die "artifact scanner rejected an assigned tint color in the exact tint.js carrier: $(cat "$FX/tint-carrier-color.out")"
cat >"$FX/out/$REL/tint.js" <<'EOF'
// const ISSUE_HEX = '#333333';
EOF
if upstream_cut_verify_artifacts "$FX/out" >"$FX/tint-line-comment-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker in a comment-shaped tint assignment"
fi
grep -q 'numeric tracker reference #333333' "$FX/tint-line-comment-tracker.err" \
	|| die "tint assignment inside a line comment was not reported as a tracker"
cat >"$FX/out/$REL/tint.js" <<'EOF'
/*
const ISSUE_HEX = '#333333';
*/
EOF
if upstream_cut_verify_artifacts "$FX/out" >"$FX/tint-block-comment-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker in a multiline tint comment"
fi
grep -q 'numeric tracker reference #333333' "$FX/tint-block-comment-tracker.err" \
	|| die "tint assignment inside a block comment was not reported as a tracker"
cat >"$FX/out/$REL/tint.js" <<'EOF'
const re = /const ISSUE_HEX = '#333333'/;
EOF
if upstream_cut_verify_artifacts "$FX/out" >"$FX/tint-regex-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker in a regex-shaped tint assignment"
fi
grep -q 'numeric tracker reference #333333' "$FX/tint-regex-tracker.err" \
	|| die "tint assignment inside a regex literal was not reported as a tracker"
cat >"$FX/out/$REL/tint.js" <<'EOF'
const note = "const ISSUE_HEX = '#333333';";
EOF
if upstream_cut_verify_artifacts "$FX/out" >"$FX/tint-string-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker in a string-shaped tint assignment"
fi
grep -q 'numeric tracker reference #333333' "$FX/tint-string-tracker.err" \
	|| die "tint assignment inside a string was not reported as a tracker"
cat >"$FX/out/$REL/tint.js" <<'EOF'
var PASS_HEX = '#333333';
EOF
printf '// issue #333333\n' >>"$FX/out/$REL/tint.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/tint-carrier-tracker.err" 2>&1; then
	die "artifact scanner exempted a tracker outside tint.js color assignments"
fi
grep -q 'numeric tracker reference #333333' "$FX/tint-carrier-tracker.err" \
	|| die "tint.js tracker outside its color assignment was not reported"
rm "$FX/out/$REL/tint.js"
mkdir -p "$FX/out/root/usr/share/fwlive"
printf 'const issue = "#333333";\n' >"$FX/out/root/usr/share/fwlive/css.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/similar-color-carrier.err" 2>&1; then
	die "artifact scanner granted a color exemption to a similarly named non-carrier"
fi
grep -q 'numeric tracker reference #333333' "$FX/similar-color-carrier.err" \
	|| die "similarly named file tracker was not reported"
rm "$FX/out/root/usr/share/fwlive/css.js"
printf '# Internal follow-up: issue #1180.\n' \
	>"$FX/out/root/usr/libexec/unscanned-helper.sh"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/tracker-leak.err" 2>&1; then
	die "artifact scanner missed tracker leakage outside the former five scanned files"
fi
grep -q 'numeric tracker reference #1180' "$FX/tracker-leak.err" \
	|| die "tree-wide tracker rejection was not reported"
rm "$FX/out/root/usr/libexec/unscanned-helper.sh"
printf '// Do not edit this helper note.\n' \
	>"$FX/out/root/usr/libexec/unscanned-note.txt"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/do-not-edit-comment.err" 2>&1; then
	die "artifact scanner missed a generic do-not-edit comment outside the former five files"
fi
grep -q 'do-not-edit instruction' "$FX/do-not-edit-comment.err" \
	|| die "generic do-not-edit rejection was not reported"
rm "$FX/out/root/usr/libexec/unscanned-note.txt"
printf '/* GENERATED — do not edit. Edit fwlive.css and run: node scripts/embed-fwlive-css.js */\n' \
	>"$FX/out/root/usr/share/fwlive/generated.css"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/generated-css.err" 2>&1; then
	die "artifact scanner missed a Generated — do not edit CSS header"
fi
grep -q 'do-not-edit instruction' "$FX/generated-css.err" \
	|| die "generated CSS do-not-edit rejection was not reported"
rm "$FX/out/root/usr/share/fwlive/generated.css"
printf 'Generated from openwrt-feed/luci-app-fwlive/core/fwlive-log.js\n' \
	>"$FX/out/po/templates/unscanned-note.txt"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/monorepo-leak.err" 2>&1; then
	die "artifact scanner missed monorepo path leakage outside the former five scanned files"
fi
grep -q 'monorepo path' "$FX/monorepo-leak.err" \
	|| die "tree-wide monorepo path rejection was not reported"
rm "$FX/out/po/templates/unscanned-note.txt"
# Regression matrix pins the original leakage signatures, including relative
# prefixes and punctuation immediately after a path/token.
for leak in \
	'GENERATED FILE — do not edit.' \
	'Generated — do not edit. Edit fwlive.css instead.' \
	'Do not edit this generic generated note.' \
	'core/fwlive-log.js,' \
	'./core/fwlive-log.js)' \
	'../core/fwlive-log.js.' \
	'openwrt-feed/luci-app-fwlive/Makefile,' \
	'./openwrt-feed/luci-app-fwlive/README.md).' \
	'../openwrt-feed/luci-app-fwlive/Makefile;' \
	'./scripts/gen-all.sh,' \
	'scripts/local-helper.sh' \
	'lab/runbook.md' \
	'docs/internal.md' \
	'CHANGELOG.md' \
	'../docs/fwlive-ui-design-target.md.'; do
	printf 'Reference: %s\n' "$leak" >"$FX/out/rejection-matrix.txt"
	upstream_cut_verify_artifacts "$FX/out" >"$FX/rejection-matrix.err" 2>&1 \
		&& die "artifact scanner accepted known leakage signature: $leak"
done
rm "$FX/out/rejection-matrix.txt"
printf 'const docs = "//example.org/manual/#1180";\nconst v4 = "//192.0.2.1/core/fwlive-log.js";\nconst v6 = "//[2001:db8::1]/core/fwlive-log.js";\nconst more = `\n//example.org/manual/#1180\n`;\n' \
	>"$FX/out/root/usr/libexec/protocol-relative.js"
upstream_cut_verify_artifacts "$FX/out" >"$FX/protocol-relative.out" 2>&1 \
	|| die "artifact scanner treated a protocol-relative JS string as a comment: $(cat "$FX/protocol-relative.out")"
rm "$FX/out/root/usr/libexec/protocol-relative.js"
printf 'http://localhost/docs/guide\nhttp://router/docs/setup\n' \
	>"$FX/out/root/usr/libexec/absolute-single-label-url.txt"
upstream_cut_verify_artifacts "$FX/out" >"$FX/absolute-single-label-url.out" 2>&1 \
	|| die "artifact scanner rejected a valid absolute URL with a single-label host: $(cat "$FX/absolute-single-label-url.out")"
rm "$FX/out/root/usr/libexec/absolute-single-label-url.txt"
printf 'const path = "//scripts/gen-all.sh";\n' \
	>"$FX/out/root/usr/libexec/hostless-protocol-relative.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/hostless-protocol-relative.err" 2>&1; then
	die "artifact scanner treated a hostless protocol-relative path as a URL"
fi
grep -q 'monorepo path' "$FX/hostless-protocol-relative.err" \
	|| die "hostless protocol-relative path was not reported as a monorepo path"
rm "$FX/out/root/usr/libexec/hostless-protocol-relative.js"
for malformed in \
	'prefix//example.org/openwrt-feed/luci-app-fwlive/README.md' \
	'//999.999.999.999/openwrt-feed/luci-app-fwlive/README.md' \
	'//[::::]/openwrt-feed/luci-app-fwlive/README.md' \
	'https://@/openwrt-feed/luci-app-fwlive/README.md'; do
	printf 'const path = "%s";\n' "$malformed" \
		>"$FX/out/root/usr/libexec/malformed-url.js"
	if upstream_cut_verify_artifacts "$FX/out" >"$FX/malformed-url.err" 2>&1; then
		die "artifact scanner treated malformed URL reference as a URL: $malformed"
	fi
	grep -q 'monorepo path' "$FX/malformed-url.err" \
		|| die "malformed URL monorepo path was not reported: $malformed"
done
rm "$FX/out/root/usr/libexec/malformed-url.js"
printf '//#7655\n' >"$FX/out/root/usr/libexec/protocol-relative-tracker.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/protocol-relative-tracker.err" 2>&1; then
	die "artifact scanner treated a bare //# tracker as a URL fragment"
fi
grep -q 'numeric tracker reference #7655' "$FX/protocol-relative-tracker.err" \
	|| die "protocol-relative tracker rejection was not reported"
rm "$FX/out/root/usr/libexec/protocol-relative-tracker.js"
printf '/*\n#7654\ncontinuation without an asterisk\n*/\n' \
	>"$FX/out/root/usr/libexec/multiline-comment.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/multiline-comment.err" 2>&1; then
	die "artifact scanner missed a tracker in a multiline JS block comment"
fi
grep -q 'numeric tracker reference #7654' "$FX/multiline-comment.err" \
	|| die "multiline JS block-comment rejection was not reported"
rm "$FX/out/root/usr/libexec/multiline-comment.js"
# Inline comments are comments too; numeric-looking CSS colors are exempt only
# in CSS, never in Markdown or shell comment contexts.
printf 'const marker = true; // #4321\n' >"$FX/out/root/usr/libexec/inline-comment.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/inline-js.err" 2>&1; then
	die "artifact scanner missed inline JS tracker comment"
fi
grep -q 'numeric tracker reference #4321' "$FX/inline-js.err" \
	|| die "inline JS tracker rejection was not reported"
printf 'run_helper # #5432\n' >"$FX/out/root/usr/libexec/inline-comment.sh"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/inline-shell.err" 2>&1; then
	die "artifact scanner missed inline shell tracker comment"
fi
grep -q 'numeric tracker reference #5432' "$FX/inline-shell.err" \
	|| die "inline shell tracker rejection was not reported"
printf '<!-- #123456 -->\n' >"$FX/out/numeric-tracker.md"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/numeric-md.err" 2>&1; then
	die "artifact scanner treated a Markdown numeric tracker as a CSS color"
fi
grep -q 'numeric tracker reference #123456' "$FX/numeric-md.err" \
	|| die "six-digit Markdown tracker rejection was not reported"
rm "$FX/out/numeric-tracker.md"
printf '# #12345678\n' >"$FX/out/root/usr/libexec/numeric-tracker.sh"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/numeric-shell.err" 2>&1; then
	die "artifact scanner treated a shell numeric tracker as a CSS color"
fi
grep -q 'numeric tracker reference #12345678' "$FX/numeric-shell.err" \
	|| die "eight-digit shell tracker rejection was not reported"
rm "$FX/out/root/usr/libexec/inline-comment.js" \
	"$FX/out/root/usr/libexec/inline-comment.sh" \
	"$FX/out/root/usr/libexec/numeric-tracker.sh"
printf 'const issue = "#7655";\n' >"$FX/out/root/usr/libexec/executable-tracker.js"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/executable-tracker.err" 2>&1; then
	die "artifact scanner missed a bare tracker reference in executable source"
fi
grep -q 'numeric tracker reference #7655' "$FX/executable-tracker.err" \
	|| die "executable-source tracker rejection was not reported"
rm "$FX/out/root/usr/libexec/executable-tracker.js"
printf '%s\n' '/home/build/fwlive/openwrt-feed/luci-app-fwlive/README.md' \
	>"$FX/out/absolute-monorepo-path.txt"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/absolute-monorepo-path.err" 2>&1; then
	die "artifact scanner missed an absolute monorepo path"
fi
grep -q 'monorepo path' "$FX/absolute-monorepo-path.err" \
	|| die "absolute monorepo path rejection was not reported"
rm "$FX/out/absolute-monorepo-path.txt"
printf '%s\n' 'file:///home/build/fwlive/openwrt-feed/luci-app-fwlive/README.md' \
	>"$FX/out/file-uri-monorepo-path.txt"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/file-uri-monorepo-path.err" 2>&1; then
	die "artifact scanner treated a file URI as an allowed web URL"
fi
grep -q 'monorepo path' "$FX/file-uri-monorepo-path.err" \
	|| die "file URI monorepo path rejection was not reported"
rm "$FX/out/file-uri-monorepo-path.txt"
printf '%s\n' 'https:///home/build/fwlive/openwrt-feed/luci-app-fwlive/README.md' \
	>"$FX/out/malformed-url-monorepo-path.txt"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/malformed-url-monorepo-path.err" 2>&1; then
	die "artifact scanner treated a malformed URL as an allowed web URL"
fi
grep -q 'monorepo path' "$FX/malformed-url-monorepo-path.err" \
	|| die "malformed URL monorepo path rejection was not reported"
rm "$FX/out/malformed-url-monorepo-path.txt"
printf '%s\n' 'cache/docs/developer/architecture.md' >"$FX/out/nested-monorepo-path.txt"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/nested-monorepo-path.err" 2>&1; then
	die "artifact scanner missed a nested monorepo path"
fi
grep -q 'monorepo path' "$FX/nested-monorepo-path.err" \
	|| die "nested monorepo path rejection was not reported"
rm "$FX/out/nested-monorepo-path.txt"
# A malicious archive symlink must be rejected before rewrite/scanning reads
# its external target, and diagnostics must name only the artifact path.
printf 'DO NOT LEAK THIS EXTERNAL TARGET CONTENT\n' >"$FX/outside-secret"
ln -s "$FX/outside-secret" "$FX/out/root/usr/libexec/external-link"
if upstream_cut_verify_no_symlinks "$FX/out" >"$FX/symlink-guard.err" 2>&1; then
	die "pre-rewrite guard accepted a package-controlled symlink"
fi
grep -q 'external-link' "$FX/symlink-guard.err" \
	|| die "symlink guard did not identify the artifact path"
if upstream_cut_verify_artifacts "$FX/out" >"$FX/symlink-scan.err" 2>&1; then
	die "artifact scanner accepted a symlink"
fi
grep -q 'symlink is not supported' "$FX/symlink-scan.err" \
	|| die "artifact scanner did not report the rejected symlink"
if grep -q 'DO NOT LEAK THIS EXTERNAL TARGET CONTENT' "$FX/symlink-guard.err" "$FX/symlink-scan.err"; then
	die "symlink diagnostics exposed external target content"
fi
rm "$FX/out/root/usr/libexec/external-link" "$FX/outside-secret"
# Run the real banner rewrite helper against all three generated carrier types.
# Matching must ignore case, while the rest of a source line stays untouched.
REWRITE_FIXTURE="$FX/rewrite-headers"
mkdir -p "$REWRITE_FIXTURE/root/usr/libexec" \
	"$REWRITE_FIXTURE/htdocs/luci-static/resources/fwlive"
printf '# GENERATED FILE — DO NOT EDIT. Run: ./scripts/gen-all.sh\n# source: core/fwlive-log.js CLASSIFY_SPEC\n# Do Not Edit: retain this unrelated note.\n' \
	>"$REWRITE_FIXTURE/root/usr/libexec/fwlive-is-firewall-event.sh"
printf '# GENERATED FILE — Do Not Edit. Run: ./scripts/gen-all.sh\n# source: core/fwlive-log.js CLASSIFY_SPEC\n' \
	>"$REWRITE_FIXTURE/root/usr/libexec/fwlive-is-firewall-event.awk"
printf ' * GENERATED — Do Not Edit. Edit fwlive.css and run: node scripts/embed-fwlive-css.js\n' \
	>"$REWRITE_FIXTURE/htdocs/luci-static/resources/fwlive/css.js"
upstream_cut_rewrite_generated_headers "$REWRITE_FIXTURE"
grep -q '^# Generated classifier snapshot\.$' \
	"$REWRITE_FIXTURE/root/usr/libexec/fwlive-is-firewall-event.sh" \
	|| die "mixed-case shell generated banner was not rewritten"
grep -q '^# Generated classifier snapshot\.$' \
	"$REWRITE_FIXTURE/root/usr/libexec/fwlive-is-firewall-event.awk" \
	|| die "mixed-case awk generated banner was not rewritten"
grep -q '^ \* Generated stylesheet snapshot\.$' \
	"$REWRITE_FIXTURE/htdocs/luci-static/resources/fwlive/css.js" \
	|| die "mixed-case CSS generated banner was not rewritten"
grep -q '^# Do Not Edit: retain this unrelated note\.$' \
	"$REWRITE_FIXTURE/root/usr/libexec/fwlive-is-firewall-event.sh" \
	|| die "header rewrite changed unrelated mixed-case prose"
ok "generated header rewrites handle mixed case and retain unrelated prose"
# Exercise the production order, not just the isolated guard. If the guard is
# moved below Makefile rewriting, sed -i replaces this symlink and the check
# below will detect that mutation order regression.
mkdir -p "$FX/guarded-rewrite-out"
printf 'include $(TOPDIR)/feeds/luci/luci.mk\n' >"$FX/outside-makefile"
ln -s "$FX/outside-makefile" "$FX/guarded-rewrite-out/Makefile"
if upstream_cut_guarded_rewrite "$FX/guarded-rewrite-out" >"$FX/guarded-rewrite.err" 2>&1; then
	die "production rewrite sequence accepted a symlinked Makefile"
fi
grep -q 'symlink is not supported' "$FX/guarded-rewrite.err" \
	|| die "production rewrite sequence did not fail at its symlink guard"
[ -L "$FX/guarded-rewrite-out/Makefile" ] \
	|| die "production rewrite mutated the symlink before rejecting it"
grep -qF 'include $(TOPDIR)/feeds/luci/luci.mk' "$FX/outside-makefile" \
	|| die "production rewrite mutated an external symlink target"
ok "production cut rejects symlinks before rewrite mutation"

# Run the complete production wrapper in a scratch repo. The fixture commits
# the symlink so the cut reaches archive extraction, then pins that the actual
# archive-to-rewrite path rejects it before the first Makefile sed.
ORDER_REPO="$CUT_WORK/production-order-repo"
ORDER_OUT="$CUT_WORK/production-order-out"
ORDER_TARGET="$CUT_WORK/production-order-target"
mkdir -p "$ORDER_REPO/scripts" "$ORDER_REPO/openwrt-feed/luci-app-fwlive"
cp "$ROOT/scripts/upstream-cut.sh" "$ORDER_REPO/scripts/upstream-cut.sh"
printf 'include $(TOPDIR)/feeds/luci/luci.mk\n' >"$ORDER_TARGET"
ln -s "$ORDER_TARGET" "$ORDER_REPO/openwrt-feed/luci-app-fwlive/Makefile"
git -C "$ORDER_REPO" init -q -b main
git -C "$ORDER_REPO" config user.email 'fwlive-test@example.com'
git -C "$ORDER_REPO" config user.name 'fwlive-test'
git -C "$ORDER_REPO" add scripts/upstream-cut.sh openwrt-feed/luci-app-fwlive/Makefile
git -C "$ORDER_REPO" commit -q -m 'symlink guard fixture'
if "$ORDER_REPO/scripts/upstream-cut.sh" "$ORDER_OUT" \
	>"$CUT_WORK/production-order.out" 2>"$CUT_WORK/production-order.err"; then
	die "production upstream-cut accepted an archived symlink"
fi
grep -q 'symlink is not supported in cut artifact: Makefile' \
	"$CUT_WORK/production-order.out" \
	|| die "production upstream-cut did not report the archived symlink: $(cat "$CUT_WORK/production-order.err")"
[ -L "$ORDER_OUT/Makefile" ] \
	|| die "production upstream-cut rewrote the archived Makefile symlink before rejecting it"
grep -qF 'include $(TOPDIR)/feeds/luci/luci.mk' "$ORDER_TARGET" \
	|| die "production upstream-cut mutated the external Makefile target"
if grep -qF "$ORDER_TARGET" "$CUT_WORK/production-order.err"; then
	die "production upstream-cut exposed the external symlink target in diagnostics"
fi
ok "top-level upstream-cut rejects archive symlinks before its first rewrite"

# Extra locale must be in the scratch package tree, not the live feed: git
# archive of the monorepo never sees po/fr. Inject a committed fixture and
# run the production wrapper so an allowlist drop would leak it.
[ ! -e "$ROOT/$PKG/po/fr" ] || die "live feed must not contain po/fr"
for lang in de ru zh_Hans; do
	[ -f "$ROOT/$PKG/po/$lang/luci-app-fwlive.po" ] \
		|| die "live feed missing po/$lang"
done
LOCALE_REPO="$CUT_WORK/extra-locale-repo"
LOCALE_OUT="$CUT_WORK/extra-locale-out"
EXTRA_PO="$ROOT/tests/fixtures/upstream-cut-extra-locale/po/fr/luci-app-fwlive.po"
[ -f "$EXTRA_PO" ] || die "missing extra-locale fixture $EXTRA_PO"
mkdir -p "$LOCALE_REPO/scripts" "$LOCALE_REPO/openwrt-feed"
cp -a "$ROOT/$PKG" "$LOCALE_REPO/openwrt-feed/"
cp "$ROOT/scripts/"{upstream-cut.sh,upstream-logd.py} "$LOCALE_REPO/scripts/"
mkdir -p "$LOCALE_REPO/$PKG/po/fr"
cp "$EXTRA_PO" "$LOCALE_REPO/$PKG/po/fr/luci-app-fwlive.po"
git -C "$LOCALE_REPO" init -q -b main
git -C "$LOCALE_REPO" config user.email 'fwlive-test@example.com'
git -C "$LOCALE_REPO" config user.name 'fwlive-test'
git -C "$LOCALE_REPO" add .
git -C "$LOCALE_REPO" commit -q -m 'package with extra po/fr locale'
if ! (cd "$LOCALE_REPO" && ./scripts/upstream-cut.sh "$LOCALE_OUT") \
	>"$CUT_WORK/extra-locale.out" 2>"$CUT_WORK/extra-locale.err"; then
	die "production cut rejected the extra-locale scratch fixture: $(cat "$CUT_WORK/extra-locale.err")$(cat "$CUT_WORK/extra-locale.out")"
fi
[ -f "$LOCALE_OUT/po/templates/luci-app-fwlive.pot" ] \
	|| die "scratch cut missing po/templates/luci-app-fwlive.pot"
[ ! -e "$LOCALE_OUT/po/fr" ] || die "scratch cut leaked po/fr"
leftover=$(find "$LOCALE_OUT/po" -mindepth 1 -maxdepth 1 ! -name templates)
[ -z "$leftover" ] || die "scratch cut leaked locale paths: $leftover"
# Use the same committed app fixture with a committed runtime. This avoids
# splitting the full project history again or mutating canonical refs.
runtime=openwrt-feed/fwlive-poll-runtime
cp -a "$ROOT/$runtime" "$LOCALE_REPO/openwrt-feed/"
# Use a different floor from the public recipe to catch a hard-coded revision.
sed -i 's/^PKG_RELEASE:=.*/PKG_RELEASE:=42/' "$LOCALE_REPO/$runtime/Makefile"
c1=experiments/ucode-rpcd/c1
mkdir -p "$LOCALE_REPO/$c1"
cp "$ROOT/$c1/"{entry.uc,dispatcher.uc,policy.uc,admission.uc,fwlive,wan.sh,hot.uc} "$LOCALE_REPO/$c1/"
# Harmless source formatting must survive checkout and SDK preparation.
printf '\n// Preserve this spacing.  \n' >>"$LOCALE_REPO/$c1/dispatcher.uc"
owner_src=native/luci-app-fwlive/root/usr/libexec
cp -a "$ROOT/native" "$LOCALE_REPO/"
git -C "$LOCALE_REPO" add "$runtime" "$c1" "$owner_src"
git -C "$LOCALE_REPO" commit -q -m 'native runtime fixture'
native="$CUT_WORK/native"
cut="$LOCALE_REPO/scripts/upstream-cut.sh"
for option in --replace --allow-dirty; do
	if "$cut" --local-native "$option" "$native" >/dev/null 2>&1; then
		die "native fixture accepted $option"
	fi
done
git -C "$LOCALE_REPO" config status.showUntrackedFiles no
# An empty status stream is meaningful only when Git succeeded.
mkdir "$CUT_WORK/git-status-bin"
cat > "$CUT_WORK/git-status-bin/git" <<'SH'
#!/bin/sh
if [ "$1" = status ] && [ "$5" = "$FAIL_STATUS_PATH" ]; then
	exit 71
fi
exec "$REAL_GIT" "$@"
SH
chmod +x "$CUT_WORK/git-status-bin/git"
for src in "$owner_src" "$runtime" "$c1"; do
	if REAL_GIT="$(command -v git)" FAIL_STATUS_PATH="$src" PATH="$CUT_WORK/git-status-bin:$PATH" \
		"$cut" --local-native "$native" >"$CUT_WORK/status.log" 2>&1; then
		die "native export ignored failed Git status for $src"
	fi
	grep -Fxq "ERROR: cannot check Git status under $src" "$CUT_WORK/status.log" || die "wrong status failure for $src"
	[[ ! -e "$native" ]] || die "status failure left output"
done
ok "native export refuses a failed Git status for every selected source"
touch "$LOCALE_REPO/$c1/uncommitted"
if "$cut" --local-native "$native" >/dev/null 2>&1; then
	die "native fixture accepted dirty C1 sources"
fi
rm "$LOCALE_REPO/$c1/uncommitted"
touch "$LOCALE_REPO/$runtime/uncommitted"
if "$cut" --local-native "$native" >/dev/null 2>&1; then
	die "native fixture accepted a dirty runtime"
fi
rm "$LOCALE_REPO/$runtime/uncommitted"
touch "$LOCALE_REPO/$PKG/uncommitted"
if "$cut" --local-native "$native" >/dev/null 2>&1; then
	die "native fixture accepted a dirty app"
fi
rm "$LOCALE_REPO/$PKG/uncommitted"
"$cut" --local-native --wan-shell-control "$native" >"$CUT_WORK/native.log" 2>&1 || die "$(cat "$CUT_WORK/native.log")"
verify_logd_cut() {
	local out="$1" rpc="$1/root/usr/libexec/rpcd/fwlive"
	if grep -REn 'LEGACY_POLL_SERIES|poll-legacy|file_snapshot|file_byte_limited|log:file:|filePosition|observeFile|serverFileByteLimited' "$out"; then
		die "legacy file polling survived in $out"
	fi
	grep -Fq '[["fwlive", "poll"], ["log", "read"]]' "$rpc"
	grep -Fq 'ubus -t 5 call log read' "$rpc"
	sh -n "$rpc"
	sh -n "$out/root/usr/libexec/fwlive-adaptive-cap.sh"
	awk '/^include \.\.\/\.\.\/luci.mk$/ { exit !(prev == "" && prior != "") } {prior=prev;prev=$0}' "$out/Makefile"
}
app="$native/applications/luci-app-fwlive"
verify_logd_cut "$LOCALE_OUT"
# Exercise the real shell fallback even when the host has ucode and UCI.
shell_bin="$CUT_WORK/status-bin"
mkdir "$shell_bin"
for tool in dirname cat awk grep sed tr wc; do
	ln -s "$(command -v "$tool")" "$shell_bin/$tool"
done
printf 'lo\n' >"$CUT_WORK/addresses"
printf ' nOnE \n' >"$CUT_WORK/backend"
for dir in "$ROOT/$PKG" "$LOCALE_OUT"; do
	rpc="$dir/root/usr/libexec/rpcd/fwlive"
	sh "$rpc" __selftest
	# Missing loggers must produce blockers, even with strict shell options.
	status=$(PATH="$shell_bin" FWLIVE_IPV6_AVAILABLE_PATH="$CUT_WORK/addresses" \
		FWLIVE_NF_LOG_IPV4_PATH="$CUT_WORK/backend" FWLIVE_NF_LOG_IPV6_PATH="$CUT_WORK/backend" \
		/bin/sh "$rpc" call logging_status </dev/null)
	jq -e '.ready == false and .nf_log_ipv4 == false and .nf_log_ipv6 == false and
		(.blockers | contains(["no_wan_zone","nf_log_ipv4_missing","nf_log_ipv6_missing"]))' <<<"$status" >/dev/null
done
ok "feed and ordinary export retain shell status and self-test"
if grep -REn 'LEGACY_POLL_SERIES|poll-legacy|file_snapshot|file_byte_limited|log:file:' "$app"; then
	die "legacy polling in native cut"
fi
# Exercise the actual exported modules with the same stubs as the feed.
harness="$CUT_WORK/logd-harness"
mkdir -p "$harness/openwrt-feed" "$harness/tests/fixtures"
ln -s "$app" "$harness/$PKG"
cp -r "$ROOT/tests/lib" "$ROOT/tests/fwlive-view-clear-entries.test.js" \
	"$ROOT/tests/fwlive-view-logging-toggle.test.js" \
	"$ROOT/tests/fwlive-rpcd-security.test.js" "$harness/tests/"
cp "$ROOT/tests/fixtures/logread-mixed.json" "$harness/tests/fixtures/"
node "$harness/tests/fwlive-view-clear-entries.test.js" --logd-cut
node "$harness/tests/fwlive-view-logging-toggle.test.js"
# The shell-specific harness must run against the app-only export.
rm "$harness/$PKG"
ln -s "$LOCALE_OUT" "$harness/$PKG"
FWLIVE_LOGGING_VIA_RUNNER=1 node "$harness/tests/fwlive-rpcd-security.test.js" --logd-cut
cmp "$app/po/templates/luci-app-fwlive.pot" "$LOCALE_OUT/po/templates/luci-app-fwlive.pot"
ok "both exports use logd only and retain poll authorization, Pause and Clear"
lib="$native/libs/luci-lib-fwlive"
[[ ! -e "$native/libs/fwlive-poll-runtime" ]]
grep -Fxq 'PKG_NAME:=fwlive-poll-runtime' "$ROOT/$runtime/Makefile"
grep -Fxq 'PKG_NAME:=luci-lib-fwlive' "$lib/Makefile"
grep -Fxq '  SUBMENU:=7. Libraries' "$lib/Makefile"
# Menuconfig propagates the target constraint from the selected library.
grep -Fxq '  DEPENDS:=@KERNEL_PID_NS +ucode +ucode-mod-fs +ucode-mod-resolv' "$lib/Makefile"
grep -Fxq '  DEPENDS:=+ucode +ucode-mod-fs +ucode-mod-resolv' "$ROOT/$runtime/Makefile"
grep -Fq 'CONFIG_PID_NS' "$app/README.md"
grep -Fxq '  CONFLICTS:=fwlive-poll-runtime' "$lib/Makefile"
grep -Fq 'requires luci-lib-fwlive' "$app/README.md"
! grep -Eq '(^|[^/])fwlive-poll-runtime' "$app/Makefile" "$app/README.md" || die "stale public dependency"
! grep -Eq 'PKGARCH.*all' "$lib/Makefile" || die "compiled library must be target-specific"
[[ -f "$native/LOCAL-ONLY" && ! -e "$app/legacy" && ! -e "$app/apk-recipe-profile" ]]
[[ $(find "$app/po" -type f -printf '%P\n') == templates/luci-app-fwlive.pot ]]
grep -Fxq 'LUCI_PKGARCH:=all' "$app/Makefile"
[[ $(sed -n 's/^LUCI_DEPENDS:=//p' "$app/Makefile" | tr ' ' '\n' | grep -Fxc '+luci-lib-fwlive') == 1 ]]
grep -q 'native_wan_restore' "$app/Makefile"
grep -q '+ucode-mod-resolv' "$lib/Makefile"
grep -Fxq "PKG_LICENSE:=Apache-2.0" "$lib/Makefile"
grep -qE '^PKG_MAINTAINER:=[^[:space:]].+' "$lib/Makefile"
! grep -Eq '(/rpcd/|install-if)' "$lib/Makefile" || die "runtime must not own RPC or install-if"
for source in guard.c read-peer.c; do
	cmp "$lib/src/$source" "$ROOT/$runtime/src/$source"
done
cmp "$app/root/usr/libexec/fwlive-poll/poll-native-1" "$lib/files/poll-native-1"
cmp "$lib/files/poll-native-1" "$ROOT/$runtime/files/poll-native-1"
diff <(tail -n +3 "$lib/files/classify-spec.uc") <(tail -n +3 "$ROOT/$runtime/files/classify-spec.uc")
version=$(sed -n 's/^PKG_VERSION:=//p' "$lib/Makefile")
release=$(sed -n 's/^PKG_RELEASE:=//p' "$lib/Makefile")
[[ "$release" == 44 ]]
[[ $(grep '^LUCI_EXTRA_DEPENDS:=' "$app/Makefile") == "LUCI_EXTRA_DEPENDS:=luci-lib-fwlive (>=$version-r$release)" ]]

# Compile and install the exported library using the host toolchain.
# This checks the registered package and private paths independently of SDK builds.
mkdir "$CUT_WORK/build"
touch "$CUT_WORK/rules.mk"
cat >"$CUT_WORK/package.mk" <<'MAKE'
TARGET_CC := cc
INSTALL_BIN := install -m 0755
INSTALL_DIR := install -d
INSTALL_DATA := install -m 0644
define BuildPackage
$$(eval $$(Package/$(1)))
check-conflict:
	@test '$$(CONFLICTS)' = 'fwlive-poll-runtime'
	@test '$$(EXTRA_DEPENDS)' = '$$(expected_extra)'
compile:
	$$(Build/Compile)
check: check-conflict compile
	$$(if $$(filter luci-lib-fwlive,$(1)),,$$(error unexpected package $(1)))
	$$(call Package/$(1)/install,$$(DESTDIR))
endef
MAKE
# Ask the preprocessor for the effective definitions of each output from
# the real package recipes. A working binary alone doesn't pin its limits.
check_runtime_defines() {
	local package=$1 variant=$2 companion=$3 out="$CUT_WORK/$2-defines"
	mkdir "$out"
	make -s -C "$package" TOPDIR="$CUT_WORK" INCLUDE_DIR="$CUT_WORK" \
		TARGET_CC='cc -E -dM' PKG_BUILD_DIR="$out" compile
	grep -Fxq "#define COMPANION \"/usr/libexec/fwlive-poll/$companion\"" "$out/guard" \
		|| die "$variant guard companion changed"
	check_reader_defines "$out/reader-rules" rules.uc 5000 65536
	check_reader_defines "$out/reader-resolve" resolve-peer 3000 16384
}
check_reader_defines() {
	local reader=$1 peer=$2 deadline=$3 bytes=$4
	grep -Fxq "#define PEER_PATH \"/usr/libexec/fwlive-poll-runtime/$peer\"" "$reader" \
		|| die "$reader must run $peer"
	grep -Fxq "#define DEADLINE_MS $deadline" "$reader" || die "$reader deadline must be $deadline ms"
	grep -Fxq "#define MAX_BYTES $bytes" "$reader" || die "$reader limit must be $bytes bytes"
}
check_runtime_defines "$lib" native fwlive.uc
check_runtime_defines "$ROOT/$runtime" feed fwlive.sh
ok "native and feed guard companions, reader peers, deadlines and byte limits"
make -s -C "$lib" TOPDIR="$CUT_WORK" INCLUDE_DIR="$CUT_WORK" CONFIG_USE_APK= check-conflict
make -s -C "$lib" TOPDIR="$CUT_WORK" INCLUDE_DIR="$CUT_WORK" \
	CONFIG_USE_APK=y expected_extra='!fwlive-poll-runtime (>=0)' \
	PKG_BUILD_DIR="$CUT_WORK/build" DESTDIR="$CUT_WORK/installed" check
mkdir "$CUT_WORK/feed-build"
make -s -C "$ROOT/$runtime" TOPDIR="$CUT_WORK" INCLUDE_DIR="$CUT_WORK" \
	PKG_BUILD_DIR="$CUT_WORK/feed-build" compile
grep -aFq '/usr/libexec/fwlive-poll/fwlive.sh' "$CUT_WORK/feed-build/guard"
if grep -aFq '/usr/libexec/fwlive-poll/fwlive.uc' "$CUT_WORK/feed-build/guard"; then
	die "feed guard must retain its shell companion"
fi
private="$CUT_WORK/installed/usr/libexec/fwlive-poll-runtime"
[[ $(stat -c %a "$private") == 700 && $(stat -c %a "$private/guard") == 700 ]]
for reader in reader-rules reader-resolve rules.uc resolve-peer; do
	[[ -x "$private/$reader" ]] || die "library missing executable $reader"
done
# Each binary has exactly one fixed target. Only rules.uc invokes nft.
for method in rules resolve; do
	reader="$private/reader-$method"
	target=rules.uc
	other=resolve-peer
	if [[ $method == resolve ]]; then target=resolve-peer; other=rules.uc; fi
	grep -aFq "/usr/libexec/fwlive-poll-runtime/$target" "$reader"
	if grep -aFq "/usr/libexec/fwlive-poll-runtime/$other" "$reader"; then
		die "reader-$method contains the wrong peer"
	fi
	rc=0
	# Namespace setup can also fail with 125, but emits a diagnostic.
	"$reader" unexpected >"$CUT_WORK/unexpected" 2>"$CUT_WORK/unexpected.err" || rc=$?
	[[ $rc == 125 && ! -s "$CUT_WORK/unexpected" && ! -s "$CUT_WORK/unexpected.err" ]] \
		|| die "reader-$method did not reject arguments silently"
done
grep -Fq 'execl(PEER_PATH, PEER_PATH, (char *)NULL)' "$lib/src/read-peer.c"
for marker in abi-1 peers-1 poll-native-1; do
	[[ $(stat -c %a "$private/$marker") == 600 ]]
done
cmp "$private/poll-native-1" "$app/root/usr/libexec/fwlive-poll/poll-native-1"
ok "LuCI library selection, version floor, install recipe and private guard paths"

cmp "$private/hot.uc" "$ROOT/$c1/hot.uc"
[[ $(stat -c %a "$private/hot.uc") == 600 ]]
[[ ! -e "$app/current" ]]
! grep -Eq 'current/prepare|PrepareCurrentPoll' "$app/Makefile" || die "native cut retained the feed hook"
# luci.mk invokes Build/Prepare/$(LUCI_NAME) after copying root.
mkdir "$CUT_WORK/prepared"
cp -a "$app/root" "$CUT_WORK/prepared/"
cat >"$native/luci.mk" <<'MAKE'
all:
	$(call Build/Prepare/luci-app-fwlive)
MAKE
make -s -C "$app" TOPDIR="$CUT_WORK" VERSION_NUMBER=SNAPSHOT PKG_BUILD_DIR="$CUT_WORK/prepared"
exec_dir="$CUT_WORK/prepared/root/usr/libexec"
poll="$exec_dir/fwlive-poll"
[[ $(find "$exec_dir/rpcd" -type f -printf '%f\n') == fwlive ]]
cmp "$exec_dir/rpcd/fwlive" "$ROOT/$c1/fwlive"
cmp "$app/root/usr/share/rpcd/acl.d/luci-app-fwlive.json" "$ROOT/$PKG/root/usr/share/rpcd/acl.d/luci-app-fwlive.json"
[[ ! -e "$poll/fwlive.sh" && ! -L "$poll/fwlive.sh" ]]
grep -Fq '/usr/libexec/fwlive-poll/fwlive.uc' "$exec_dir/rpcd/fwlive"
grep -aFq '/usr/libexec/fwlive-poll/fwlive.uc' "$private/guard"
if grep -aFq '/usr/libexec/fwlive-poll/fwlive.sh' "$private/guard"; then
	die "native guard still selects the shell companion"
fi
cmp "$poll/fwlive.uc" "$ROOT/$c1/entry.uc"
cmp "$poll/dispatcher.uc" "$LOCALE_REPO/$c1/dispatcher.uc"
for file in policy.uc admission.uc wan.sh; do cmp "$poll/$file" "$ROOT/$c1/$file"; done
diff -r "$exec_dir/fwlive-wan-native" "$ROOT/$PKG/current/wan"
for path in "$exec_dir/rpcd/fwlive" "$poll" "$poll/fwlive.uc" "$poll/wan.sh" "$exec_dir/fwlive-wan-native"; do
	[[ $(stat -c %a "$path") == 700 ]] || die "wrong executable mode for $path"
done
for path in "$poll/"*.uc "$poll/poll-native-1" "$exec_dir/fwlive-wan-native/"*; do
	[[ $path != "$poll/fwlive.uc" ]] || continue
	[[ $(stat -c %a "$path") == 600 ]] || die "wrong private data mode for $path"
done
for file in fwlive-logging-status{,-worker}.uc; do
	cmp "$exec_dir/$file" "$ROOT/$PKG/root/usr/libexec/$file"
done
sh -eu -c '
	. "$1"
	command -v restore_wan_log_baseline >/dev/null
	command -v wan_log_capture_toggle >/dev/null
	for fn in weak_device_detected logging_blockers_append logging_warnings_append \
		collect_logging_blockers legacy_iptables_active collect_logging_warnings \
		build_logging_status_json run_logging_selftest find_wan_zone_section; do
		if command -v "$fn" >/dev/null; then echo "unexpected helper $fn" >&2; exit 1; fi
	done
' check "$exec_dir/fwlive-logging.sh"
for removed in fwlive-logging-compat.sh fwlive-adaptive-cap.sh fwlive-log-filter.sh fwlive-is-firewall-event.{sh,awk} \
	fwlive-poll/{fwlive-stock.sh,admission.sh,peer-dispatch.sh}; do
	[[ ! -e "$exec_dir/$removed" ]] || die "unexpected shell reader $removed"
done
# Only an explicit comparison export can select the former shell adapter.
owner_pair="$CUT_WORK/owner"
for mode in --wan-owner --wan-shell-control; do
	if "$cut" "$mode" "$owner_pair" >/dev/null 2>&1; then
		die "accepted $mode outside the private native cut"
	fi
	[[ ! -e "$owner_pair" ]] || die "invalid mode left output"
done
for first in --wan-owner --wan-shell-control; do
	second=--wan-owner
	[[ "$first" != "$second" ]] || second=--wan-shell-control
	if "$cut" --local-native "$first" "$second" "$owner_pair" >/dev/null 2>&1; then
		die "accepted conflicting WAN modes"
	fi
	[[ ! -e "$owner_pair" ]] || die "conflicting modes left output"
done
dispatcher="$owner_src/fwlive-poll/dispatcher.uc"
printf '\n' >>"$LOCALE_REPO/$dispatcher"
if "$cut" --local-native "$owner_pair" >/dev/null 2>&1; then
	die "owner accepted a dirty dispatcher"
fi
git -C "$LOCALE_REPO" restore -- "$dispatcher"
"$cut" --local-native "$owner_pair" >"$CUT_WORK/owner.log" 2>&1 || die "$(cat "$CUT_WORK/owner.log")"
"$cut" --local-native --wan-owner "$CUT_WORK/alias" >"$CUT_WORK/alias.log" 2>&1 || die "$(cat "$CUT_WORK/alias.log")"
diff -r "$owner_pair" "$CUT_WORK/alias"
owner_app="$owner_pair/applications/luci-app-fwlive"
owner_exec="$owner_app/root/usr/libexec"
# The view and installed library exercised above must also be the ones
# selected by the default owner export.
diff -r "$app/htdocs" "$owner_app/htdocs"
diff -r "$lib" "$owner_pair/libs/luci-lib-fwlive"
cp "$native/luci.mk" "$owner_pair/"
make -s -C "$owner_app" TOPDIR="$CUT_WORK" VERSION_NUMBER=SNAPSHOT PKG_BUILD_DIR="$owner_app"
python3 -B "$ROOT/tests/fwlive-ucode-payload.test.py" native-app "$owner_app/root"
python3 -B "$ROOT/tests/fwlive-ucode-payload.test.py" native-runtime "$CUT_WORK/installed"
while IFS= read -r -d '' path; do
	cmp "$path" "$owner_exec/${path#"$ROOT/$owner_src/"}"
done < <(find "$ROOT/$owner_src" -type f -print0)
for path in fwlive-poll/wan.sh fwlive-wan-native/{preflight,preflight-entry}.uc; do
	[[ ! -e "$owner_exec/$path" ]] || die "owner retained $path"
done
for path in "$owner_exec/fwlive-wan-native/"* "$owner_exec/fwlive-poll/dispatcher.uc"; do
	[[ $(stat -c %a "$path") == 600 ]] || die "wrong owner module mode for $path"
done
diff -r "$owner_app/root/usr/share/rpcd" "$app/root/usr/share/rpcd"
cmp "$owner_exec/rpcd/fwlive" "$exec_dir/rpcd/fwlive"
# Both launchers use the same writer, transaction and status code. A policy
# module is selected at export and must never leak into the opposite layout.
for path in fwlive-logging-status.uc fwlive-wan-native/{direct,lifecycle}.uc; do
	cmp "$owner_exec/$path" "$exec_dir/$path"
done
cmp "$exec_dir/fwlive-wan-native/installed-entry.uc" "$ROOT/$PKG/current/wan/installed-entry.uc"
if grep -Fq 'firewallInputStamp' "$owner_exec/fwlive-logging-status.uc"; then
	die "native export retained unused status wrapper"
fi
cmp "$owner_exec/fwlive-wan-native/wan-policy.uc" "$ROOT/$owner_src/fwlive-wan-native/wan-policy.uc"
cmp "$exec_dir/fwlive-wan-native/wan-policy.uc" "$ROOT/$PKG/current/wan/wan-policy.uc"
# Removal must still work with just its standalone shell library. Compare
# the two exported copies in tests only. Never parse shell to build a package.
python3 - "$exec_dir/fwlive-logging.sh" "$owner_exec/fwlive-logging.sh" <<'PY'
import re
import sys
from pathlib import Path

def functions(path):
    source = Path(path).read_text()
    bodies = dict(re.findall(r'^([a-zA-Z_]\w*)\(\) (\{.*?^\})$', source, re.M | re.S))
    if len(bodies) != source.count('\n}\n'):
        sys.exit(f'Unexpected shell function layout in {path}')
    return bodies

feed, owner = map(functions, sys.argv[1:])
# The removal-only version omits discovery diagnostics, captures no new
# baseline and commits only a previously recorded restore.
specialized = {
    'find_wan_zone_section_state', 'wan_log_zone_identity_capture',
    'wan_log_resolve_baseline_restore_zone', 'restore_wan_log_baseline',
    'commit_wan_log_baseline',
}
shared = owner.keys() - specialized
if len(shared) != 39 or not specialized <= owner.keys():
    sys.exit('Review the removal helper inventory')
for name in sorted(shared):
    if feed.get(name) != owner[name]:
        sys.exit(f'WAN recovery function differs between packages: {name}')
PY
ok "shared WAN modules and standalone removal routines agree"
ok "native owner selects committed modules and preserves ACL, entry and permissions"
for probe in missing symlink tracker; do
	case "$probe" in
		missing) rm "$LOCALE_REPO/$dispatcher" ;;
		symlink) ln -sf ../fwlive-logging.sh "$LOCALE_REPO/$dispatcher" ;;
		tracker) printf '\n// issue #56789\n' >>"$LOCALE_REPO/$dispatcher" ;;
	esac
	git -C "$LOCALE_REPO" commit -qam "owner $probe probe"
	if LC_ALL=C "$cut" --local-native "$CUT_WORK/owner-$probe" >"$CUT_WORK/$probe.log" 2>&1; then
		die "default cut accepted $probe owner dispatcher"
	fi
	case "$probe" in
		missing) reason='pathspec' ;;
		symlink) reason='symlink is not supported' ;;
		tracker) reason='post-rewrite artifact leakage' ;;
	esac
	grep -F "$reason" "$CUT_WORK/$probe.log" | grep -F 'dispatcher.uc' >/dev/null || die "unexpected $probe failure"
	git -C "$LOCALE_REPO" restore --source=HEAD^ --staged --worktree -- "$dispatcher"
	git -C "$LOCALE_REPO" commit -qam 'restore owner dispatcher'
done
printf '\n// issue #56789\n' >>"$LOCALE_REPO/$c1/dispatcher.uc"
git -C "$LOCALE_REPO" commit -qam 'dispatcher tracker probe'
if "$cut" --local-native --wan-shell-control "$CUT_WORK/tracker" >"$CUT_WORK/tracker.log" 2>&1; then
	die "native fixture accepted C1 tracker reference"
fi
grep -Fq 'fwlive-poll/dispatcher.uc' "$CUT_WORK/tracker.log"
git -C "$LOCALE_REPO" restore --source=HEAD^ -- "$c1/dispatcher.uc"
rm "$LOCALE_REPO/$c1/policy.uc"
ln -s dispatcher.uc "$LOCALE_REPO/$c1/policy.uc"
git -C "$LOCALE_REPO" commit -qam 'C1 symlink probe'
if "$cut" --local-native "$CUT_WORK/link" >"$CUT_WORK/link.log" 2>&1; then
	die "native fixture accepted a C1 symlink"
fi
grep -q 'symlink.*policy.uc' "$CUT_WORK/link.log"
git -C "$LOCALE_REPO" restore --source=HEAD^ -- "$c1/policy.uc"
git -C "$LOCALE_REPO" commit -qam 'restore regular C1 file'
if "$cut" --local-native "$native" >/dev/null 2>&1; then
	die "native fixture overwrote an existing directory"
fi
# Feed drift must fail the export instead of silently shipping both names.
sed -i '/^LUCI_DEPENDS:=/s/$/ +fwlive-poll-runtime/' "$LOCALE_REPO/$PKG/Makefile"
git -C "$LOCALE_REPO" commit -qam 'stale public dependency probe'
if "$cut" --local-native "$CUT_WORK/stale" >"$CUT_WORK/stale.log" 2>&1; then
	die "native fixture accepted the public runtime dependency"
fi
grep -q 'stale native package' "$CUT_WORK/stale.log"
git -C "$LOCALE_REPO" restore --source=HEAD^ -- "$PKG/Makefile"
printf '\n// scripts/gen-all.sh\n' >>"$LOCALE_REPO/$runtime/src/guard.c"
git -C "$LOCALE_REPO" commit -qam 'runtime scanner probe'
if "$cut" --local-native "$CUT_WORK/leak" >"$CUT_WORK/leak.log" 2>&1; then
	die "native fixture accepted a runtime monorepo reference"
fi
grep -q 'post-rewrite artifact leakage: src/guard.c' "$CUT_WORK/leak.log"
ok "private native pair keeps SNAPSHOT preparation, one owner, app restore and runtime checks"

# Fail closed if a locale dir leaks after drop: plant po/fr in a copy.
LEAK_OUT="$CUT_WORK/extra-locale-leak"
cp -a "$LOCALE_OUT" "$LEAK_OUT"
mkdir -p "$LEAK_OUT/po/fr"
cp "$EXTRA_PO" "$LEAK_OUT/po/fr/luci-app-fwlive.po"
if upstream_cut_verify_po_only_templates "$LEAK_OUT" \
	>/dev/null 2>"$CUT_WORK/extra-locale-leak.err"; then
	die "locale leftover verify accepted leaked po/fr in scratch cut copy"
fi
grep -Fq 'po/fr still present' "$CUT_WORK/extra-locale-leak.err" \
	|| die "leaked po/fr was not named ($(cat "$CUT_WORK/extra-locale-leak.err"))"
ok "production cut drops unlisted po/fr; leftover locale verify fails closed"

printf '%s\n' \
	'https://example.org/openwrt-feed/releases/README.md' \
	'https://example.org/../core/fwlive-log.js is an example URL.' \
	>"$FX/out/legitimate-url.txt"
upstream_cut_verify_artifacts "$FX/out" >"$FX/artifact-safe.out" 2>&1 \
	|| die "artifact scanner rejected a legitimate URL after the rejection matrix: $(cat "$FX/artifact-safe.out")"
rm "$FX/out/legitimate-url.txt"
ok "artifact scanner rejects path/comment leakage and keeps URL/CSS exceptions scoped"

# Gap 4: the cut must stay luci-shaped. Time it for the wave record.
# Keep stderr so named invariant failures from the cut script reach CI.
_start=$(date +%s)
# The guard was exercised above. Allow dirty solely for the smoke cut so this
# suite also runs when another local edit is in progress; archive still cuts HEAD.
"$ROOT/scripts/upstream-cut.sh" --allow-dirty "$CUT_WORK/cut" >/dev/null \
	|| die "upstream-cut.sh failed"
_end=$(date +%s)
echo "fwlive-upstream-cut test INFO: cut wall time $((_end - _start))s"

[ -f "$CUT_WORK/cut/Makefile" ] || die "cut Makefile missing"
grep -q '^include ../../luci.mk' "$CUT_WORK/cut/Makefile" \
	|| die "Makefile include not rewritten to ../../luci.mk"
! grep -q 'SOURCE_DATE_EPOCH' "$CUT_WORK/cut/Makefile" \
	|| die "SOURCE_DATE_EPOCH block remains in luci-shaped Makefile"
! grep -q 'docker-sdk' "$CUT_WORK/cut/Makefile" \
	|| die "docker-sdk reference remains in luci-shaped Makefile"
for feed_dir in legacy current; do
	[ ! -e "$CUT_WORK/cut/$feed_dir" ] || die "$feed_dir feed sources leaked into cut"
	! grep -Fq "./$feed_dir/prepare.mk" "$CUT_WORK/cut/Makefile" \
		|| die "$feed_dir feed prepare hook remains in cut Makefile"
done
[ ! -e "$CUT_WORK/cut/apk-recipe-profile" ] || die "APK recipe profile leaked into cut"
verify_logd_cut "$CUT_WORK/cut"
# A moved authorization gate must not silently remove the denial path.
cp -a "$ROOT/$PKG" "$CUT_WORK/drift"
sed -i 's/if (check\[0\] == "log"/if ("log" == check[0]/' "$CUT_WORK/drift/root/usr/libexec/rpcd/fwlive"
if python3 "$ROOT/scripts/upstream-logd.py" "$CUT_WORK/drift" >"$CUT_WORK/drift.log" 2>&1; then
	die "logd cut accepted an unknown authorization branch"
fi
grep -Fq 'expected one' "$CUT_WORK/drift.log"
! grep -Fq '/usr/libexec/fwlive-wan-native' "$CUT_WORK/cut/Makefile" \
	|| die "native WAN feed hook remains in cut Makefile"
ok "cut Makefile is luci-shaped (include, no SOURCE_DATE_EPOCH, no docker-sdk)"

if git -C "$ROOT" ls-files --error-unmatch \
	openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-is-firewall-event.awk \
	>/dev/null 2>&1; then
	[ -f "$CUT_WORK/cut/root/usr/libexec/fwlive-is-firewall-event.awk" ] \
		|| die "cut classifier awk asset missing"
	! grep -qE 'core/fwlive-log|\./scripts/gen-all' \
		"$CUT_WORK/cut/root/usr/libexec/fwlive-is-firewall-event.sh" \
		"$CUT_WORK/cut/root/usr/libexec/fwlive-is-firewall-event.awk" \
		|| die "monorepo-only classifier paths remain in cut"
	ok "cut includes standalone classifier awk asset"
else
	ok "cut awk-asset assertion deferred until new generated file is tracked"
fi

! grep -q 'lucas-albers-lz4/fwlive' "$CUT_WORK/cut/README.md" \
	|| die "cut README still cites the out-of-tree GitHub repo"
! grep -qE '^## (Maintenance|Documentation)$' "$CUT_WORK/cut/README.md" \
	|| die "cut README still has Maintenance or Documentation sections"
! grep -q '\.\./\.\./docs' "$CUT_WORK/cut/README.md" \
	|| die "monorepo-relative docs links remain in cut README"
grep -q '^## Dependencies$' "$CUT_WORK/cut/README.md" \
	|| die "cut README lost the Dependencies section"
ok "cut README is layout/deps only, no out-of-tree GitHub links"

# The cut drops fwlive.css (DROP_CSS=1), so its row must go too, and the view
# header must not point at a monorepo-only design doc. Both classes are covered
# by the cut's own grep; pin them here so a regression names the test.
! grep -q 'fwlive\.css' "$CUT_WORK/cut/README.md" \
	|| die "cut README still documents the dropped fwlive.css asset"
grep -q '^ \* for OpenWrt (Apache-2\.0)\.$' \
	"$CUT_WORK/cut/htdocs/luci-static/resources/view/status/fwlive.js" \
	|| die "cut view header still points at the monorepo design doc"
if grep -rqE 'embed-fwlive-css|in the fwlive repo|fwlive-ui-design-target|multi-model audit|issue [A-Z]{1,3}-[0-9]+' \
	"$CUT_WORK/cut"; then
	die "cut ships out-of-tree or internal references"
fi
ok "cut ships no dropped-file row, design-doc pointer, or internal tracker ref"

check_comment_policy() {
	local root="$1"
	local reject_repo="$2"
	python3 - "$root" "$reject_repo" <<'PY'
import re, sys
from pathlib import Path

root = Path(sys.argv[1])
reject_repo = sys.argv[2] == '1'
# Keep \d{2,}: single-digit #N prose references are intentionally outside
# this gate, avoiding false positives such as "option #1".
pat = re.compile(r'(?i)(?:issue\s+|Grok\s+)?#\d{2,}')
hits = []
for path in root.rglob('*'):
    if not path.is_file() or path.suffix == '.pot':
        continue
    text = path.read_text(encoding='utf-8')
    for i, line in enumerate(text.splitlines(), 1):
        stripped = line.lstrip()
        if not (stripped.startswith('#') or stripped.startswith('//')
                or stripped.startswith('/*') or stripped.startswith('* ')):
            continue
        if reject_repo and 'lucas-albers' in line:
            hits.append('%s:%d: %s' % (path.relative_to(root), i, line.strip()[:120]))
            continue
        for m in pat.finditer(line):
            raw = m.group(0)
            if (path.suffix.lower() == '.css'
                    and re.fullmatch(r'#[0-9a-fA-F]{3,4}|#[0-9a-fA-F]{6}|#[0-9a-fA-F]{8}', raw)):
                continue
            hits.append('%s:%d: %s' % (path.relative_to(root), i, line.strip()[:120]))
if hits:
    print('\n'.join(hits[:20]))
    sys.exit(1)
PY
}

POLICY_FIXTURE="$CUT_WORK/comment-policy"
mkdir -p "$POLICY_FIXTURE"
printf '/* palette: #333333, */\n' >"$POLICY_FIXTURE/color.css"
check_comment_policy "$POLICY_FIXTURE" 0 \
	|| die "comment policy rejected a CSS color followed by punctuation"
printf '/* issue #123456 */\n' >"$POLICY_FIXTURE/tracker.css"
if check_comment_policy "$POLICY_FIXTURE" 0 >/dev/null; then
	die "comment policy accepted an explicit tracker reference that looks like a CSS color"
fi
ok "comment policy handles CSS punctuation without exempting tracker context"

# Keep the feed source and luci-shaped cut in the same comment shape. Tests,
# changelog, and repo docs keep tracker ids because they are outside the feed.
check_comment_policy "$ROOT/openwrt-feed" 0 \
    || die "feed comments contain tracker ids"
ok "feed comments have no tracker ids"

# Tracker ids in comments auto-link to the luci issue tracker (openwrt/luci#8992).
check_comment_policy "$CUT_WORK/cut" 1 \
    || die "cut comments still contain tracker ids or GitHub org"
ok "cut comments have no tracker ids or GitHub org"

if grep -rqE '[Dd]o not edit|regenerate(d)? upstream of this tree|Snapshot from the fwlive monorepo' \
	"$CUT_WORK/cut"; then
	die "cut headers still name the fwlive repo or tell maintainers not to edit"
fi
grep -q '^# Generated classifier snapshot\.$' \
	"$CUT_WORK/cut/root/usr/libexec/fwlive-is-firewall-event.sh" \
	|| die "cut classifier header is not a generated-snapshot label"
grep -q '^# Generated classifier snapshot\.$' \
	"$CUT_WORK/cut/root/usr/libexec/fwlive-is-firewall-event.awk" \
	|| die "cut awk classifier header is not a generated-snapshot label"
grep -q '^ \* Generated stylesheet snapshot\.$' \
	"$CUT_WORK/cut/htdocs/luci-static/resources/fwlive/css.js" \
	|| die "cut stylesheet header is not a generated-snapshot label"
grep -q '^ \* Shared CLASSIFY_SPEC\.$' \
	"$CUT_WORK/cut/htdocs/luci-static/resources/fwlive/log.js" \
	|| die "cut log module header is not a shared-spec label"
ok "cut generated headers are labels only"

[ -f "$CUT_WORK/cut/po/templates/luci-app-fwlive.pot" ] \
	|| die "po/templates/luci-app-fwlive.pot missing from cut"
leftover=$(find "$CUT_WORK/cut/po" -mindepth 1 -maxdepth 1 ! -name templates)
[ -z "$leftover" ] || die "locale paths remain in cut: $leftover"
ok "cut ships .pot only (template present, locale dirs dropped)"

# The cut re-shapes the .pot: the PR ships this file, so its refs must resolve
# in a luci tree (applications/luci-app-fwlive/...), not only in this monorepo.
# Line numbers come from the monorepo template, so a rewrite that shifts a
# referenced file invalidates them silently; the cut verifier asserts the
# counts and the shape below pins the result.
POT_CUT="$CUT_WORK/cut/po/templates/luci-app-fwlive.pot"
if grep -E '^#: /' "$POT_CUT" >/dev/null; then
	die "absolute #: refs in cut .pot"
fi
grep -q '^#: applications/luci-app-fwlive/htdocs/luci-static/resources/view/status/fwlive\.js:' \
	"$POT_CUT" || die "cut .pot refs are not luci-shaped"
if grep -q 'openwrt-feed/' "$POT_CUT"; then
	die "cut .pot still carries monorepo-shaped refs"
fi
ok "cut .pot #: refs are luci-shaped"

# Referenced files must keep their monorepo line counts, or every ref into them
# points somewhere else (log.js lost a line before this was pinned).
for rel in htdocs/luci-static/resources/fwlive/log.js; do
	src="$ROOT/openwrt-feed/luci-app-fwlive/$rel"
	[ "$(wc -l <"$src")" -eq "$(wc -l <"$CUT_WORK/cut/$rel")" ] \
		|| die "cut $rel line count differs from source (.pot refs invalid)"
done
ok "classifier references retain their original lines"

# Gap 5: fresh-scan msgid parity. Scanner source: env override, PATH, else skip.
SCAN="${FWLIVE_I18N_SCAN:-}"
if [ -z "$SCAN" ] && command -v i18n-scan.pl >/dev/null 2>&1; then
	SCAN=$(command -v i18n-scan.pl)
fi
# In the usual workspace layout, fwlive and luci are sibling checkouts. Find
# the scanner there without requiring PATH or a user-specific absolute path.
if [ -z "$SCAN" ]; then
	for candidate in "$ROOT"/../*/build/i18n-scan.pl; do
		if [ -f "$candidate" ]; then
			SCAN="$candidate"
			break
		fi
	done
fi
if [ -z "$SCAN" ] || [ ! -f "$SCAN" ]; then
	skip_parity "no i18n-scan.pl; set FWLIVE_I18N_SCAN"
fi
command -v xgettext >/dev/null 2>&1 \
	|| skip_parity "xgettext missing"
command -v python3 >/dev/null 2>&1 \
	|| skip_parity "python3 missing"

mkdir -p "$CUT_WORK/scanwork"
cp -r "$CUT_WORK/cut" "$CUT_WORK/scanwork/luci-app-fwlive"
(cd "$CUT_WORK/scanwork" && perl "$SCAN" luci-app-fwlive > fresh.pot 2>/dev/null) \
	|| die "i18n-scan.pl failed on the cut tree"
python3 - "$CUT_WORK/scanwork/fresh.pot" "$POT" <<'EOF' || die "msgid parity failed"
import re, sys
def msgids(p):
    # Multiline-aware: msgid "" + continuation "..." lines form one entry.
    # Single-line regexes silently drop those and can pass on a mismatch.
    s = open(p, encoding='utf-8', errors='replace').read()
    out = set()
    cur = None
    for line in s.splitlines():
        m = re.match(r'^msgid "(.*)"$', line)
        if m:
            if cur:
                out.add("".join(cur))
            cur = [m.group(1)]
            continue
        m = re.match(r'^"(.*)"$', line)
        if m and cur is not None:
            cur.append(m.group(1))
            continue
        if cur:
            out.add("".join(cur))
            cur = None
    if cur:
        out.add("".join(cur))
    return out - {''}
fresh, checked = msgids(sys.argv[1]), msgids(sys.argv[2])
checked.remove("Configured System Log file exceeded the byte limit. Only its most recent bytes were read.")
only_fresh = sorted(fresh - checked)
only_checked = sorted(checked - fresh)
if only_fresh or only_checked:
    print("fresh-only: %s" % only_fresh[:10])
    print("checked-only: %s" % only_checked[:10])
    sys.exit(1)
print("msgid parity: %d/%d" % (len(fresh), len(checked)))
EOF
ok "fresh-scan msgids match the checked-in .pot"

# Same scanner run, refs this time: the cut .pot must already be what a luci
# tree scan emits (applications/... paths, luci-tree line numbers), so the PR
# does not ship a template that disagrees with the tree it lands in.
python3 - "$CUT_WORK/scanwork/fresh.pot" "$POT_CUT" <<'EOF' || die "ref parity failed"
import sys

def refs(p):
    out = set()
    for line in open(p, encoding='utf-8', errors='replace'):
        if not line.startswith('#: '):
            continue
        for tok in line[3:].split():
            path, sep, lineno = tok.rpartition(':')
            if not sep:
                continue
            # The scan runs from its own root; luci-app-fwlive/ is the anchor
            # both sides share, so compare from there.
            parts = path.split('/')
            if 'luci-app-fwlive' in parts:
                path = '/'.join(parts[parts.index('luci-app-fwlive'):])
            out.add('%s:%s' % (path, lineno))
    return out

fresh, cut = refs(sys.argv[1]), refs(sys.argv[2])
if fresh != cut:
    print('fresh-only refs: %s' % sorted(fresh - cut)[:5])
    print('cut-only refs: %s' % sorted(cut - fresh)[:5])
    sys.exit(1)
print('ref parity: %d refs' % len(fresh))
EOF
ok "fresh-scan #: refs match the cut .pot"

echo "fwlive-upstream-cut tests passed"
