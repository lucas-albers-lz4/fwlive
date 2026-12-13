#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Isolated real-libuci transaction contract. Source override permits candidate adapters.
set -eu
: "${FWLIVE_TEST_UCI_NATIVE:?set to an absolute native uci executable}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
[ -x "$FWLIVE_TEST_UCI_NATIVE" ] || exit 2
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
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
. "${FWLIVE_WAN_CONTRACT_ADAPTER:-$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh}"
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
for scenario in enable-pending disable-pending uninstall-pending; do
	reset_fixture
	if [ "$scenario" != enable-pending ]; then
		result=$(enable_wan_logging)
		case "$result" in *'"ok":true,"changed":true'*) ;; *) fail "setup: $result" ;; esac
		[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'setup marker missing'
		cp "$FWLIVE_WAN_LOG_BASELINE_FILE" "$WORK/marker"
		rm -f "$WORK/reloads"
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
scenario=enable-concurrent-stage
reset_fixture
# Inject a different option immediately after the writer stages its log bit.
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
result=$(enable_wan_logging)
case "$result" in *'"error":"firewall_changes_pending"'*) ;; *) fail "unexpected reply: $result" ;; esac
[ "$(native get firewall.wide.log)" = 2 ] || fail 'owned staged log not removed'
[ "$(native get firewall.local.input)" = REJECT ] || fail 'concurrent staged edit lost'
pending=$(native -q changes firewall)
case "$pending" in *'firewall.local.input='*) ;; *) fail 'foreign delta absent' ;; esac
case "$pending" in *'.log='*) fail 'owned delta remains' ;; esac
[ ! -e "$WORK/reloads" ] || fail 'reload ran on refused commit'
[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'recovery marker lost'
echo "PASS $scenario"
uci() { native "$@"; }

scenario=enable-lock-contention
reset_fixture
cp "$WORK/config/firewall" "$WORK/committed"
# Hold the same inode using an independent open file description. The writer
# gets its own descriptor and must refuse before staging any real UCI change.
exec 8>"$FWLIVE_WAN_LOG_LOCK_FILE"
flock -n 8 || fail 'fixture could not hold lock'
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
