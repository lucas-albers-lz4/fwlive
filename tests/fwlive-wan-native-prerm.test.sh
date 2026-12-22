#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Exercise the prepared removal hook and its native and shell restore paths.
set -eu
: "${FWLIVE_NATIVE_UCI:?set to an absolute native UCI executable}"
case "$FWLIVE_NATIVE_UCI" in /*) ;; *) exit 2 ;; esac
[ -x "$FWLIVE_NATIVE_UCI" ] || exit 2
module_dir=${UCODE_MODULE_DIR:-}
case "$module_dir" in
	''|/*) ;;
	*) module_dir=$PWD/$module_dir ;;
esac
pkg=$(CDPATH='' cd -- "$(dirname "$0")/../openwrt-feed/luci-app-fwlive" && pwd)
umask 077
fixture=$(mktemp -d /tmp/fwlive-prerm.XXXXXXXX)
readonly fixture
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/config" "$fixture/overrides" "$fixture/delta" "$fixture/state" "$fixture/run" "$fixture/reload-observer"
scenario=setup
fail() { echo "FAIL native prerm $scenario: $*" >&2; exit 1; }
guard_uci() (
	# A package hook can catch a worker's exit status and continue.
	[ ! -e "$fixture/ambient-uci-refused" ] || fail 'earlier call refused ambient UCI state'
	# libuci can also read from its built-in delta directory.
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		if [ -e "$path" ] || [ -L "$path" ]; then
			: >"$fixture/ambient-uci-refused"
			fail "ambient UCI state: $path"
		fi
	done
)
guard_uci
native() {
	guard_uci || return 1
	"$FWLIVE_NATIVE_UCI" -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" "$@"
}

cp -R "$pkg/root" "$fixture/root"
(cd "$pkg" && sh current/prepare.sh "$fixture/root")
lib=$fixture/root/usr/libexec
wan=$lib/fwlive-wan-native
# The prerm hook and installed transaction modules are shared. Exercise
# the removal-only shell library, adapter and policy shipped by the owner.
layout=${1:-feed}
case "$layout" in
	feed) ;;
	owner)
		owner=$pkg/../../native/luci-app-fwlive/root/usr/libexec
		rm "$wan/preflight-entry.uc" "$wan/preflight.uc"
		cp "$owner/fwlive-logging.sh" "$lib/"
		cp "$owner/fwlive-wan-native/"*.uc "$owner/fwlive-wan-native/toggle.sh" "$wan/"
		;;
	*) exit 2 ;;
esac
staged_worker=$wan/installed-entry.uc
toggle=$wan/toggle.sh
baseline=$fixture/state/baseline
legacy=$baseline.legacy
generation=$fixture/run/wan-log-generation
intent=$fixture/run/wan-log-reload-intent
export FWLIVE_WAN_LOG_BASELINE_FILE="$baseline"
export FWLIVE_WAN_LOG_LOCK_FILE="$fixture/state/logging.lock"
export FWLIVE_WAN_LOG_GENERATION_FILE="$generation"
export FWLIVE_PRERM_FIXTURE="$fixture"

# Relocate the installed paths and substitute the fixture owner for root.
# Keep the selector and transaction code, including reload-result handling.
uid=$(id -u)
sed -i -e "s|uid: 0|uid: $uid|" \
	-e "s|'/etc/config'|'$fixture/config'|" \
	-e "s|'/var/run/uci'|'$fixture/overrides'|" \
	-e "s|'/tmp/.uci'|'$fixture/delta'|" \
	-e "s|/var/run/fwlive|$fixture/run|g" "$wan/direct.uc"
sed -i -e "s|uid: 0|uid: $uid|" \
	-e "s|/etc/fwlive/wan-log-baseline-v2|$baseline|" \
	-e "s|/etc/fwlive/wan-log-baseline|$legacy|" \
	-e "s|/etc/fwlive/logging.lock|$FWLIVE_WAN_LOG_LOCK_FILE|" \
	-e "s|/var/run/fwlive|$fixture/run|" "$wan/state.uc"
sed -i "s|/etc/fwlive/wan-log-baseline-v2|$baseline|g" "$toggle"
sed -i "s|/etc/init.d/firewall|$fixture/firewall|g" "$staged_worker" "$lib/fwlive-logging.sh"
cat >"$fixture/firewall" <<'EOF'
#!/bin/sh
set -eu
[ "$#" = 1 ] && [ "$1" = reload ] || exit 2
fixture=$FWLIVE_PRERM_FIXTURE
mask=$("$FWLIVE_NATIVE_UCI" -c "$fixture/config" -C "$fixture/overrides" \
	-t "$fixture/reload-observer" get firewall.wide.log)
printf '%s\n' "$mask" >>"$fixture/reloads"
# Fail just once. Replaying the restore could then retire its recovery marker.
if [ -e "$fixture/fail-reload" ]; then
	rm "$fixture/fail-reload"
	exit 1
fi
EOF
chmod 0700 "$fixture/firewall"

awk '
	$0 == "define Package/luci-app-fwlive/prerm" { active=1; next }
	active && $0 == "endef" { done=1; exit }
	active {
		gsub(/\$\$/, "$")
		gsub(/\/usr\/libexec\//, "\"$lib\"/")
		print
	}
	END { if (!done) exit 1 }
' "$pkg/Makefile" >"$fixture/prerm"

# These functions are called by the extracted hook and its dependencies.
# shellcheck disable=SC2329
logger() { printf '%s\n' "$*" >>"$fixture/messages"; }
# shellcheck disable=SC2329
uci() { echo uci >>"$fixture/shell-uci"; native "$@"; }
# shellcheck disable=SC2329
ucode() {
	[ "$1" = -S ] && [ "$2" = /usr/libexec/fwlive-wan-native/installed-entry.uc ] ||
		fail 'unexpected worker path'
	shift 2
	case "$1" in
		--check) echo "check $2" >>"$fixture/workers" ;;
		restore) echo restore >>"$fixture/workers" ;;
		*) fail 'unexpected worker action' ;;
	esac
	installed_worker "$@"
}
installed_worker() {
	guard_uci || return 1
	[ -f "$staged_worker" ] || return 1
	set -- -S -- "$staged_worker" "$@"
	if [ -n "$module_dir" ]; then set -- -L "$module_dir" "$@"; fi
	command "${UCODE_BIN:-ucode}" "$@" 2>>"$fixture/worker-errors"
}

run_hook() (
	export IPKG_INSTROOT=/ PKG_UPGRADE="$1"
	shift
	# shellcheck source=/dev/null
	. "$fixture/prerm"
)
reset() {
	rm -f "$legacy" "$intent" "$fixture/delta/firewall" "$fixture/run/wan-writer/firewall"
	for log in messages reloads workers worker-errors shell-uci; do : >"$fixture/$log"; done
	cat >"$fixture/config/firewall" <<'EOF'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '3'
config zone 'local'
	option name 'lan'
	option log '4'
EOF
	printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\nwide\n2\n' >"$fixture/saved"
	cp "$fixture/saved" "$baseline"
	printf '4\n' >"$generation"
}
assert_state() {
	[ "$(native get firewall.wide.log)" = "$1" ] || fail "expected WAN mask $1"
	[ "$(native get firewall.local.log)" = 4 ] || fail 'LAN mask changed'
	[ "$(cat "$generation")" = "$2" ] || fail "expected generation $2"
	[ "$(wc -l <"$fixture/reloads")" -eq "$3" ] || fail "expected $3 reloads"
	if grep -Fxv "$1" "$fixture/reloads" >/dev/null; then fail "reload saw a mask other than $1"; fi
	[ "$3" -ne 0 ] || [ ! -e "$intent" ] || fail 'unexpected reload intent'
	[ "$(native changes firewall)" = "${4:-}" ] || fail 'pending changes differ'
	[ ! -s "$fixture/run/wan-writer/firewall" ] || fail 'native writer left staged changes'
}
assert_workers() {
	if [ "$(cat "$fixture/workers")" != "$1" ]; then
		cat "$fixture/worker-errors" >&2
		fail "expected worker sequence [$1], got [$(cat "$fixture/workers")]"
	fi
}
assert_warning() {
	grep -Fq 'WAN log baseline restore failed during uninstall' "$fixture/messages" || fail 'missing uninstall warning'
}

reject_entry() {
	if installed_worker "$@" >"$fixture/reply"; then
		fail "unexpected entry success for $1"
	fi
	[ ! -s "$fixture/reply" ] || fail 'unexpected reply from rejected entry'
}

scenario=installed-entry
reset
identity=$(installed_worker --check restore)
[ -n "$identity" ] || fail 'restore check returned no identity'
if [ "$layout" = owner ]; then
	reject_entry restore
	reject_entry restore ''
	reject_entry restore "stale-$identity"
	reject_entry restore "$identity" extra
	reject_entry --check restore extra
fi
check_toggle_args() {
	if [ "$layout" = owner ]; then
		reject_entry --check "$@"
		reject_entry "$@"
		reject_entry "$@" "$identity"
	else
		selection=$(installed_worker --check "$@")
		[ "$selection" = "$identity" ] || fail 'feed toggle identity changed'
	fi
}
for action in enable disable; do
	check_toggle_args "$action" wide wide wan wan eth9 wide
done
assert_state 3 4 0
cmp "$fixture/saved" "$baseline"
echo 'PASS installed entry accepts only the actions for its layout'

scenario=upgrade-guards
reset
apk_version=0.1.67-r1
cp "$fixture/config/firewall" "$fixture/committed"
run_hook 0 wrapper upgrade
run_hook 1 "$apk_version"
assert_workers ''
assert_state 3 4 0
cmp "$fixture/committed" "$fixture/config/firewall"
cmp "$fixture/saved" "$baseline"
[ ! -s "$fixture/shell-uci" ] && [ ! -s "$fixture/messages" ] || fail 'upgrade entered restore'
echo 'PASS upgrade guards preserve the enabled firewall and v2 baseline'

scenario=native-reload-failure
: >"$fixture/fail-reload"
run_hook 0 "$apk_version"
assert_workers 'check restore
restore'
[ ! -s "$fixture/shell-uci" ] || fail 'failed native worker replayed in shell'
assert_warning
assert_state 2 5 1
cmp "$fixture/saved" "$baseline"
jq -e '.action == "restore" and .generation == 5 and .previous == "3" and .target == "2"' "$intent" >/dev/null
cp "$fixture/config/firewall" "$fixture/restored"
: >"$fixture/workers"
: >"$fixture/messages"
run_hook 0 "$apk_version"
assert_workers 'check restore
restore'
assert_state 2 6 2
cmp "$fixture/restored" "$fixture/config/firewall"
[ ! -e "$baseline" ] && [ ! -e "$intent" ] && [ ! -s "$fixture/messages" ] || fail 'explicit retry did not finish'
echo 'PASS native removal commits once before reload failure and retains recovery state for retry'

for scenario in absent-worker absent-adapter; do
	reset
	case "$scenario" in
		absent-worker) mv "$staged_worker" "$fixture/worker"; expected='check restore' ;;
		absent-adapter) mv "$toggle" "$fixture/adapter"; expected='' ;;
	esac
	run_hook 0 wrapper remove
	assert_workers "$expected"
	assert_state 2 5 1
	[ -s "$fixture/shell-uci" ] && [ ! -e "$baseline" ] && [ ! -s "$fixture/messages" ] || fail 'shell restore did not finish'
	case "$scenario" in
		absent-worker) mv "$fixture/worker" "$staged_worker" ;;
		absent-adapter) mv "$fixture/adapter" "$toggle" ;;
	esac
	echo "PASS incomplete installation $scenario restores the v2 baseline in shell"
done

scenario=shell-generation-exhausted
reset
mv "$toggle" "$fixture/adapter"
printf '2147483646\n' >"$generation"
cp "$fixture/config/firewall" "$fixture/committed"
run_hook 0 wrapper remove
assert_workers ''
assert_warning
grep -Fq 'commit generation unavailable' "$fixture/messages"
assert_state 3 2147483646 0
cmp "$fixture/committed" "$fixture/config/firewall"
cmp "$fixture/saved" "$baseline"
mv "$fixture/adapter" "$toggle"
echo 'PASS shell restore warns and preserves state when generation is exhausted'

scenario=operator-edits
reset
native set firewall.wide.log=7
native commit firewall
native set firewall.local.input=REJECT
pending=$(native changes firewall)
[ -n "$pending" ] || fail 'operator delta missing'
cp "$fixture/delta/firewall" "$fixture/staged"
cp "$fixture/config/firewall" "$fixture/committed"
run_hook 0 "$apk_version"
assert_workers 'check restore'
assert_warning
assert_state 7 4 0 "$pending"
cmp "$fixture/committed" "$fixture/config/firewall"
cmp "$fixture/staged" "$fixture/delta/firewall"
cmp "$fixture/saved" "$baseline"
native revert firewall.local.input
: >"$fixture/messages"
: >"$fixture/workers"
run_hook 0 "$apk_version"
assert_workers 'check restore
restore'
assert_warning
assert_state 7 4 0
cmp "$fixture/committed" "$fixture/config/firewall"
cmp "$fixture/saved" "$baseline"
echo 'PASS removal preserves staged changes and committed operator mask bits'

for scenario in legacy-only both-markers; do
	reset
	printf '002\n' >"$legacy"
	cp "$fixture/config/firewall" "$fixture/committed"
	if [ "$scenario" = legacy-only ]; then
		rm "$baseline"
		expected=''
	else
		expected='check restore'
	fi
	run_hook 0 "$apk_version"
	assert_workers "$expected"
	assert_warning
	grep -Fq 'legacy marker has no zone identity' "$fixture/messages"
	assert_state 3 4 0
	cmp "$fixture/committed" "$fixture/config/firewall"
	printf '002\n' | cmp - "$legacy"
	if [ "$scenario" = legacy-only ]; then
		[ ! -e "$baseline" ] || fail 'unexpected v2 baseline'
	else
		cmp "$fixture/saved" "$baseline"
	fi
	echo "PASS $scenario removal retains recovery markers and the committed firewall"
done
guard_uci
