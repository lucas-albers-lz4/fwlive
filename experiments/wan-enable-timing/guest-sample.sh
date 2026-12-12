#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Disposable OpenWrt only; isolated UCI and real reload of unchanged guest config.
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=experiments/wan-enable-timing/guest-guard.sh
. "$SCRIPT_DIR/guest-guard.sh"
guest_preflight "${1:-}"
shift
helper=${1:?helper path}
fixture=${2:?small or quoted}
guest_snapshot
: "${FWLIVE_TEST_UCI_NATIVE:=/sbin/uci}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
WORK=$(mktemp -d)
cleanup() {
	result=$?
	trap - EXIT
	rm -rf "$WORK"
	if ! guest_verify; then
		echo 'FAIL guest firewall or network state changed' >&2
		exit 1
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
umask 077
mkdir -p "$WORK/config" "$WORK/overrides" "$WORK/delta" "$WORK/state"
export FWLIVE_WAN_LOG_LOCK_FILE="$WORK/state/lock"
export FWLIVE_WAN_LOG_BASELINE_FILE="$WORK/state/baseline"
export FWLIVE_WAN_LOG_GENERATION_FILE="$WORK/state/generation"
case "$fixture" in
	quoted)
		printf 'config rule "quoted"\n\toption name "Guest\047s access"\n' >"$WORK/config/firewall"
		i=0
		while [ "$i" -lt 32 ]; do
			printf "config zone 'lan%s'\n\toption name 'lan%s'\n\tlist network 'lan%s'\n" "$i" "$i" "$i" >>"$WORK/config/firewall"
			[ "$i" -ne 0 ] || printf '\toption description "Guest\047s access"\n' >>"$WORK/config/firewall"
			i=$((i + 1))
		done ;;
	small) : >"$WORK/config/firewall" ;;
	*) exit 2 ;;
esac
printf "config zone\n\toption name 'wan'\n\tlist network 'wan'\n" >>"$WORK/config/firewall"
[ "$fixture" != quoted ] || printf '\toption description "Guest\047s access"\n' >>"$WORK/config/firewall"
. "$helper"
tick() { awk '{ printf "%.0f\n", $1 * 100 }' /proc/uptime; }
flock() {
	if [ "$*" = '-u 9' ]; then tick >"$WORK/end"; rm -f "$WORK/held"; fi
	command flock "$@" || return $?
	if [ "$*" = '-n 9' ]; then tick >"$WORK/start"; : >"$WORK/held"; fi
}
uci() {
	[ ! -s /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || return 125
	[ ! -e /tmp/.uci/firewall ] || [ -f /tmp/.uci/firewall ] || return 125
	[ ! -e "$WORK/held" ] || printf '.\n' >>"$WORK/calls"
	"$FWLIVE_TEST_UCI_NATIVE" -c "$WORK/config" -C "$WORK/overrides" -t "$WORK/delta" "$@"
}
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
reload_firewall() {
	start_reload=$(tick)
	if /etc/init.d/firewall reload >"$WORK/reload.out" 2>&1; then rc=0; else rc=$?; fi
	end_reload=$(tick)
	printf '%s\n' "$((end_reload - start_reload))" >"$WORK/reload"
	return "$rc"
}
logger() { :; }
operation_start=$(tick)
result=$(enable_wan_logging)
operation_end=$(tick)
case "$result" in *'"ok":true'*'"changed":true'*) ;; *) echo "unexpected result: $result" >&2; exit 1 ;; esac
[ -f "$WORK/start" ] && [ -f "$WORK/end" ] || exit 1
printf '%s %s %s %s\n' "$(($(cat "$WORK/end") - $(cat "$WORK/start")))" "$((operation_end - operation_start))" "$(cat "$WORK/reload")" "$(wc -l <"$WORK/calls")"
