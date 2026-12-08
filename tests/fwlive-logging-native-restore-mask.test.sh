#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Opt-in native libuci proof for WAN uninstall mask ownership.
set -eu
[ -n "${FWLIVE_TEST_UCI_NATIVE:-}" ] || { echo 'SKIP: FWLIVE_TEST_UCI_NATIVE is not set'; exit 0; }
mode=${1:?operator-edit, already-on-edit, normal, leading-zero, or equivalent-off}
case "$mode" in operator-edit|already-on-edit|normal|leading-zero|equivalent-off) ;; *) exit 2 ;; esac
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
umask 077
mkdir -p "$WORK/config" "$WORK/overrides" "$WORK/delta" "$WORK/state"
export FWLIVE_WAN_LOG_BASELINE_FILE="$WORK/state/baseline"
export FWLIVE_WAN_LOG_LOCK_FILE="$WORK/state/lock"
export FWLIVE_WAN_LOG_GENERATION_FILE="$WORK/state/generation"

initial=2
[ "$mode" != already-on-edit ] || initial=3
[ "$mode" != leading-zero ] || initial=002
cat >"$WORK/config/firewall" <<UCI_CONFIG
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '$initial'
UCI_CONFIG

native() {
	[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || return 125
	"$FWLIVE_TEST_UCI_NATIVE" -c "$WORK/config" -C "$WORK/overrides" -t "$WORK/delta" "$@"
}
uci() { native "$@"; }
. "$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh"
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
reload_firewall() { printf '.\n' >>"$WORK/reloads"; }
logger() { printf '%s\n' "$*" >>"$WORK/logger"; }
fail() { echo "FAIL: native restore mask $mode: $*" >&2; exit 1; }
: >"$WORK/reloads"

result=$(enable_wan_logging)
case "$mode" in
	already-on-edit)
		case "$result" in *'"ok":true,"changed":false'*) ;; *) fail "already-on Enable changed state: $result" ;; esac
		;;
	*)
		case "$result" in *'"ok":true,"changed":true'*) ;; *) fail "Enable did not establish expected state: $result" ;; esac
		;;
esac
[ "$(native get firewall.wide.log)" = 3 ] || fail 'enabled mask differs'
[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'baseline marker absent'
marker_before=$(cat "$FWLIVE_WAN_LOG_BASELINE_FILE")
saved=$(tail -n 1 "$FWLIVE_WAN_LOG_BASELINE_FILE")
expected_baseline=2
[ "$mode" != leading-zero ] || expected_baseline=002
[ "$saved" = "$expected_baseline" ] || fail "saved baseline $saved differs from $expected_baseline"
before_reloads=$(wc -l <"$WORK/reloads")

case "$mode" in
	operator-edit|already-on-edit)
		native set firewall.wide.log=5 || fail 'operator edit staging failed'
		native commit firewall || fail 'operator edit commit failed'
		if restore_wan_log_baseline; then fail 'restore overwrote operator on-mask'; fi
		[ "$(native get firewall.wide.log)" = 5 ] || fail 'operator on-mask changed'
		[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'operator marker was lost'
		[ "$(cat "$FWLIVE_WAN_LOG_BASELINE_FILE")" = "$marker_before" ] || fail 'operator marker changed'
		[ "$(wc -l <"$WORK/reloads")" = "$before_reloads" ] || fail 'reload ran on refused restore'
		grep -q 'enabled mask differs from saved baseline' "$WORK/logger" || fail 'refusal lacked diagnostic'
		;;
	equivalent-off)
		native set firewall.wide.log=02 || fail 'off-mask staging failed'
		native commit firewall || fail 'off-mask commit failed'
		restore_wan_log_baseline || fail 'equivalent off-mask restore failed'
		[ "$(native get firewall.wide.log)" = 02 ] || fail 'equivalent off-mask raw spelling changed'
		;;
	normal|leading-zero)
		restore_wan_log_baseline || fail 'normal restore failed'
		[ "$(native get firewall.wide.log)" = "$expected_baseline" ] || fail 'baseline raw value not restored'
		;;
esac
case "$mode" in
	operator-edit|already-on-edit) ;;
	*)
		[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'restored marker remained'
		[ "$(wc -l <"$WORK/reloads")" -eq "$((before_reloads + 1))" ] || fail 'restore did not reload exactly once'
		;;
esac
[ -z "$(native -q changes firewall)" ] || fail 'staged changes remained'
[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || fail 'ambient UCI delta appeared'
echo "native restore mask $mode: passed"
