#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# The sourced adapter calls the fixture functions indirectly.
# shellcheck disable=SC2329
# Isolated real-libuci transaction contract. Source override permits candidate adapters.
set -eu
: "${FWLIVE_TEST_UCI_NATIVE:?set to an absolute native uci executable}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
[ -x "$FWLIVE_TEST_UCI_NATIVE" ] || exit 2
ROOT=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
umask 077
mkdir -p "$WORK/config" "$WORK/overrides" "$WORK/delta" "$WORK/state"
export FWLIVE_WAN_LOG_BASELINE_FILE="$WORK/state/baseline"
export FWLIVE_WAN_LOG_LOCK_FILE="$WORK/state/lock"
export FWLIVE_WAN_LOG_GENERATION_FILE="$WORK/state/generation"
native() {
	[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || { echo 'ambient UCI delta; refusing' >&2; return 125; }
	"$FWLIVE_TEST_UCI_NATIVE" -c "$WORK/config" -C "$WORK/overrides" -t "$WORK/delta" "$@"
}
uci() { native "$@"; }
# shellcheck disable=SC1090
. "${FWLIVE_WAN_CONTRACT_ADAPTER:-$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh}"
# shellcheck disable=SC2034 # Consumed by the adapter.
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
reload_firewall() { printf '.\n' >> "$WORK/reloads"; }
logger() { :; }
fail() { echo "FAIL $scenario: $*" >&2; exit 1; }
assert_clean_delta() {
	changes=$(native -q changes firewall) || fail 'could not inspect staged state'
	[ -z "$changes" ] || fail "$1"
}
reset_fixture() {
	rm -f "$WORK/delta/firewall" "$WORK/state/baseline" "$WORK/state/generation" "$WORK/reloads"
	cat >"$WORK/config/firewall" <<'CONFIG'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '2'
config zone 'local'
	option name 'lan'
	list network 'lan'
	option log '4'
CONFIG
}
assert_pending_unchanged() {
	[ "$(native -q changes firewall)" = "$pending" ] || fail 'foreign delta changed'
	cmp -s "$WORK/config/firewall" "$WORK/committed" || fail 'committed firewall changed'
	[ ! -e "$WORK/reloads" ] || fail 'unexpected reload'
}
setup_enabled() {
	result=$(enable_wan_logging)
	case "$result" in *'"ok":true,"changed":true'*) ;; *) fail "setup: $result" ;; esac
	assert_clean_delta 'setup left staged state'
	cp "$FWLIVE_WAN_LOG_BASELINE_FILE" "$WORK/marker"
	rm -f "$WORK/reloads"
}

if [ "$#" -eq 1 ] && [ "$1" = --lock-wait ]; then
	# shellcheck source=experiments/wan-contract/lock-wait.sh
	. "$ROOT/experiments/wan-contract/lock-wait.sh"
	exit 0
fi

if [ "$#" -eq 1 ] && [ "$1" = --prerm ]; then
	# shellcheck source=experiments/wan-contract/prerm.sh
	. "$ROOT/experiments/wan-contract/prerm.sh"
	exit 0
fi

[ "$#" -le 1 ] || exit 2
if [ "${1:-}" = --concurrent ]; then
	# shellcheck source=experiments/wan-contract/concurrent.sh
	. "$ROOT/experiments/wan-contract/concurrent.sh"
	exit 0
fi
case "${1:-}" in ''|--disable-reorder|--enable-reorder) ;; *) exit 2 ;; esac

# Isolate the hooks in a subshell. A second administrator commits the
# #1490 or #1530 reorder at identity capture or while waiting for the logging lock.
check_toggle_reorder() (
	scenario="$1"
	rm -f "$WORK/reordered" "$WORK/selected"
	reset_fixture
	case "$scenario" in
		disable-*) old_mask=3; replacement_mask=5 ;;
		enable-already-on) old_mask=2; replacement_mask=5 ;;
		*) old_mask=2; replacement_mask=4 ;;
	esac
	sed -e 's/^config zone .*/config zone/' -e "s/option log '4'/option log '$replacement_mask'/" \
		"$WORK/config/firewall" >"$WORK/anonymous"
	mv "$WORK/anonymous" "$WORK/config/firewall"
	if [ "$old_mask" = 3 ]; then
		setup_enabled
		cp "$FWLIVE_WAN_LOG_GENERATION_FILE" "$WORK/generation"
	fi
	[ "$(native get 'firewall.@zone[0].log')" = "$old_mask" ] || fail 'unexpected WAN baseline'
	move_zone() {
		if [ "$scenario" != disable-reorder ]; then
			# Keep the selected name and ordinal but replace the bindings.
			native set 'firewall.@zone[0].name=oldwan' || return 1
			native set 'firewall.@zone[0].network=oldwan' || return 1
			native set 'firewall.@zone[1].name=wan' || return 1
			native set 'firewall.@zone[1].network=wan6' || return 1
			native set 'firewall.@zone[1].device=eth8' || return 1
		fi
		native reorder 'firewall.@zone[1]=0' || return 1
		native commit firewall || return 1
		cp "$WORK/config/firewall" "$WORK/reordered"
	}
	if [ "${scenario#*-}" = before-capture ]; then
		# The first type check selects WAN. Move it at the second check,
		# the first UCI read of the operation capture.
		uci() {
			if [ "$*" = '-q get firewall.@zone[0]' ] && [ ! -e "$WORK/reordered" ]; then
				if [ -e "$WORK/selected" ]; then
					move_zone || return 1
				else
					: >"$WORK/selected"
				fi
			fi
			native "$@"
		}
	else
		flock() {
			if [ "$*" = '-n 9' ] && [ ! -e "$WORK/reordered" ]; then
				move_zone || return 1
			fi
			command flock "$@"
		}
	fi
	case "$scenario" in
		enable-*) result=$(enable_wan_logging) ;;
		*) result=$(disable_wan_logging) ;;
	esac
	[ -f "$WORK/reordered" ] || fail 'reorder hook did not run'
	if [ "$scenario" != disable-reorder ]; then
		[ "$(native get 'firewall.@zone[0].name')" = wan ] || fail 'replacement WAN did not move'
		[ "$(native get 'firewall.@zone[0].device')" = eth8 ] || fail 'device did not change'
	else
		[ "$(native get 'firewall.@zone[0].name')" = lan ] || fail 'LAN did not move'
		[ "$(native get 'firewall.@zone[1].name')" = wan ] || fail 'WAN did not move'
	fi
	[ "$(native get 'firewall.@zone[0].log')" = "$replacement_mask" ] || fail "replacement mask changed: $result"
	[ "$(native get 'firewall.@zone[1].log')" = "$old_mask" ] || fail 'original mask changed'
	case "$result" in *'"error":"wan_zone_identity_changed"'*) ;; *) fail "unexpected reply: $result" ;; esac
	cmp -s "$WORK/reordered" "$WORK/config/firewall" || fail 'committed firewall changed'
	case "$scenario" in
		enable-*)
			[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker published'
			[ ! -e "$FWLIVE_WAN_LOG_GENERATION_FILE" ] || fail 'generation published' ;;
		*)
			cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'marker changed'
			cmp -s "$WORK/generation" "$FWLIVE_WAN_LOG_GENERATION_FILE" || fail 'generation changed' ;;
	esac
	assert_clean_delta 'staged state changed'
	[ ! -e "$WORK/reloads" ] || fail 'unexpected reload'
	echo "PASS $scenario"
)
if [ "${1:-}" != --enable-reorder ]; then
	check_toggle_reorder disable-reorder
	check_toggle_reorder disable-rebind
	check_toggle_reorder disable-before-capture
fi
[ "${1:-}" != --disable-reorder ] || exit 0
check_toggle_reorder enable-rebind
check_toggle_reorder enable-before-capture
check_toggle_reorder enable-already-on
# A mask-only edit during the wait must use the new value as the baseline.
(
	scenario=enable-mask-during-wait
	reset_fixture
	flock() {
		if [ "$*" = '-n 9' ] && [ ! -e "$WORK/mask-edited" ]; then
			native set firewall.wide.log=6 || return 1
			native commit firewall || return 1
			: >"$WORK/mask-edited"
		fi
		command flock "$@"
	}
	setup_enabled
	[ "$(native get firewall.wide.log)" = 7 ] || fail 'new mask lost'
	restore_wan_log_baseline || fail 'could not restore edited mask'
	[ "$(native get firewall.wide.log)" = 6 ] || fail 'restored stale mask'
	assert_clean_delta 'staging changed'
	echo "PASS $scenario"
)
[ "${1:-}" != --enable-reorder ] || exit 0

# A named section without option name uses its section ID as its name.
scenario=disable-implicit-name
reset_fixture
native rename firewall.wide=wan
native delete firewall.wan.name
native delete firewall.wan.network
native set firewall.wan.log=3
native commit firewall
result=$(disable_wan_logging)
case "$result" in *'"ok":true,"changed":true'*) ;; *) fail "unexpected reply: $result" ;; esac
[ "$(native get firewall.wan.log)" = 2 ] || fail 'implicit WAN mask not updated'
assert_clean_delta 'implicit WAN left staged state'
echo "PASS $scenario"

for scenario in enable-pending disable-pending uninstall-pending; do
	reset_fixture
	if [ "$scenario" != enable-pending ]; then
		setup_enabled
	fi
	native set firewall.local.input=REJECT
	pending=$(native -q changes firewall)
	[ -n "$pending" ] || fail 'fixture has no staged delta'
	cp "$WORK/config/firewall" "$WORK/committed"
	case "$scenario" in
		enable-pending) result=$(enable_wan_logging) ;;
		disable-pending) result=$(disable_wan_logging) ;;
		uninstall-pending) if restore_wan_log_baseline; then fail 'restore accepted staged changes'; fi ;;
	esac
	if [ "$scenario" != uninstall-pending ]; then
		case "$result" in *'"error":"firewall_changes_pending"'*) ;; *) fail "unexpected reply: $result" ;; esac
	fi
	assert_pending_unchanged
	if [ "$scenario" != enable-pending ]; then
		cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'marker changed'
	else
		[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'unexpected marker'
	fi
	echo "PASS $scenario"
done
scenario=disable-operator-edit
reset_fixture
result=$(enable_wan_logging)
case "$result" in *'"ok":true,"changed":true'*) ;; *) fail "setup: $result" ;; esac
native set firewall.wide.log=5
native set firewall.local.input=REJECT
native commit firewall
result=$(disable_wan_logging)
case "$result" in *'"ok":true,"changed":true'*) ;; *) fail "disable: $result" ;; esac
[ "$(native get firewall.wide.log)" = 4 ] || fail 'disable did not preserve other mask bits'
[ "$(native get firewall.local.input)" = REJECT ] || fail 'operator edit lost'
assert_clean_delta 'unexpected staged state'
echo "PASS $scenario"
# Inject a foreign option immediately after the writer stages its log bit.
for scenario in enable-concurrent-stage disable-concurrent-stage uninstall-concurrent-stage; do
	reset_fixture
	expected=2
	if [ "$scenario" != enable-concurrent-stage ]; then
		setup_enabled
		expected=3
	fi
	cp "$WORK/config/firewall" "$WORK/committed"
	uci() {
		case "$*" in
			'set firewall.'*'.log='*)
				native "$@" || return $?
				native set firewall.local.input=REJECT
				return $?
				;;
		esac
		native "$@"
	}
	case "$scenario" in
		enable-concurrent-stage) result=$(enable_wan_logging) ;;
		disable-concurrent-stage) result=$(disable_wan_logging) ;;
		uninstall-concurrent-stage) if restore_wan_log_baseline >"$WORK/restore-reply"; then fail 'restore accepted concurrent edit'; fi ;;
	esac
	uci() { native "$@"; }
	if [ "$scenario" != uninstall-concurrent-stage ]; then
		case "$result" in *'"error":"firewall_changes_pending"'*) ;; *) fail "unexpected reply: $result" ;; esac
	fi
	[ "$(native get firewall.wide.log)" = "$expected" ] || fail 'owned staged log not removed'
	[ "$(native get firewall.local.input)" = REJECT ] || fail 'concurrent staged edit lost'
	pending=$(native -q changes firewall)
	case "$pending" in *'firewall.local.input='*) ;; *) fail 'foreign delta absent' ;; esac
	case "$pending" in *'.log='*) fail 'owned delta remains' ;; esac
	cmp -s "$WORK/config/firewall" "$WORK/committed" || fail 'committed firewall changed'
	[ ! -e "$WORK/reloads" ] || fail 'reload ran on refused commit'
	[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'recovery marker lost'
	if [ "$scenario" != enable-concurrent-stage ]; then
		cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'recovery marker changed'
	fi
	echo "PASS $scenario"
done

scenario=repeat-enable-restore
reset_fixture
setup_enabled
result=$(enable_wan_logging)
case "$result" in *'"ok":true,"changed":false'*) ;; *) fail "second Enable: $result" ;; esac
cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'second Enable changed marker'
[ ! -e "$WORK/reloads" ] || fail 'second Enable reloaded'
restore_wan_log_baseline || fail 'restore failed'
[ "$(native get firewall.wide.log)" = 2 ] || fail 'wrong original mask'
[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'restored marker remained'
restore_wan_log_baseline || fail 'second restore failed'
[ "$(wc -l <"$WORK/reloads")" -eq 1 ] || fail 'expected one reload'
assert_clean_delta 'restore left staged state'
echo "PASS $scenario"

scenario=uninstall-reload-retry
reset_fixture
setup_enabled
reload_firewall() { printf '.\n' >> "$WORK/reloads"; return 1; }
if restore_wan_log_baseline; then fail 'reload failure ignored'; fi
cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'retry marker changed'
[ "$(native get firewall.wide.log)" = 2 ] || fail 'baseline not committed before reload'
assert_clean_delta 'failed reload left staged state'
cp "$WORK/config/firewall" "$WORK/committed"
reload_firewall() { printf '.\n' >> "$WORK/reloads"; }
restore_wan_log_baseline || fail 'retry failed'
cmp -s "$WORK/config/firewall" "$WORK/committed" || fail 'retry changed committed state'
[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'retry marker remained'
[ "$(wc -l <"$WORK/reloads")" -eq 2 ] || fail 'expected one failed reload and one retry'
assert_clean_delta 'retry left staged state'
echo "PASS $scenario"

scenario=enable-lock-contention
reset_fixture
cp "$WORK/config/firewall" "$WORK/committed"
# Hold the same inode using an independent open file description. The writer
# gets its own descriptor and must refuse before staging any real UCI change.
exec 8>"$FWLIVE_WAN_LOG_LOCK_FILE"
flock -n 8 || fail 'fixture could not hold lock'
# shellcheck disable=SC2031 # The timed fixture runs in a separate mode and exits.
old_wait=$WAN_LOG_LOCK_WAIT_SEC
WAN_LOG_LOCK_WAIT_SEC=0
result=$(enable_wan_logging)
WAN_LOG_LOCK_WAIT_SEC=$old_wait
flock -u 8
exec 8>&-
case "$result" in *'"error":"lock_failed"'*) ;; *) fail "unexpected reply: $result" ;; esac
cmp -s "$WORK/config/firewall" "$WORK/committed" || fail 'committed firewall changed'
assert_clean_delta 'staged state changed'
[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker created while locked'
[ ! -e "$WORK/reloads" ] || fail 'reload ran while locked'
echo "PASS $scenario"

scenario=enable-reload-rollback
reset_fixture
reload_firewall() { printf '.\n' >> "$WORK/reloads"; return 1; }
result=$(enable_wan_logging)
case "$result" in *'"error":"firewall_reload_failed"'*) ;; *) fail "unexpected reply: $result" ;; esac
[ "$(native get firewall.wide.log)" = 2 ] || fail 'enable rollback did not restore mask'
assert_clean_delta 'enable rollback left staged changes'
[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'recovery marker missing'
[ -s "$WORK/reloads" ] || fail 'reload was not attempted'
echo "PASS $scenario"

scenario=disable-reload-rollback
reset_fixture
reload_firewall() { printf '.\n' >> "$WORK/reloads"; }
result=$(enable_wan_logging)
case "$result" in *'"ok":true,"changed":true'*) ;; *) fail "setup: $result" ;; esac
cp "$FWLIVE_WAN_LOG_BASELINE_FILE" "$WORK/marker"
rm -f "$WORK/reloads"
reload_firewall() { printf '.\n' >> "$WORK/reloads"; return 1; }
result=$(disable_wan_logging)
case "$result" in *'"error":"firewall_reload_failed"'*) ;; *) fail "unexpected reply: $result" ;; esac
[ "$(native get firewall.wide.log)" = 3 ] || fail 'disable rollback did not restore mask'
assert_clean_delta 'disable rollback left staged changes'
cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'recovery marker changed'
[ -s "$WORK/reloads" ] || fail 'reload was not attempted'
echo "PASS $scenario"

# An operator commits a new mask between the forward commit and a failed
# reload. Compensation must not overwrite that newer committed value.
for scenario in enable-raced-reload disable-raced-reload; do
	reset_fixture
	reload_firewall() { printf '.\n' >> "$WORK/reloads"; }
	if [ "$scenario" = disable-raced-reload ]; then setup_enabled; fi
	reload_firewall() {
		printf '.\n' >> "$WORK/reloads"
		native set firewall.wide.log=6 || fail 'operator mask setup failed'
		native commit firewall || fail 'operator commit failed'
		return 1
	}
	case "$scenario" in
		enable-raced-reload) result=$(enable_wan_logging) ;;
		disable-raced-reload) result=$(disable_wan_logging) ;;
	esac
	case "$result" in *'"error":"firewall_reload_failed"'*) ;; *) fail "unexpected reply: $result" ;; esac
	[ "$(native get firewall.wide.log)" = 6 ] || fail 'operator mask overwritten'
	[ "$(wc -l <"$WORK/reloads")" -eq 1 ] || fail 'unexpected compensation reload'
	assert_clean_delta 'raced rollback left staged changes'
	[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker lost after raced reload'
	if [ "$scenario" = disable-raced-reload ]; then
		cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'marker changed'
	fi
	echo "PASS $scenario"
done
