#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# One isolated Enable sample. stdout is: lock nanoseconds, Enable nanoseconds, locked UCI calls.
set -eu
helper=${1:?helper path}
fixture=${2:?small or quoted}
: "${FWLIVE_TEST_UCI_NATIVE:?absolute native uci path required}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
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
flock() {
	if [ "$*" = '-u 9' ]; then date +%s%N >"$WORK/end"; rm -f "$WORK/held"; fi
	command flock "$@" || return $?
	if [ "$*" = '-n 9' ]; then date +%s%N >"$WORK/start"; : >"$WORK/held"; fi
}
uci() {
	[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || return 125
	[ ! -e "$WORK/held" ] || printf '.\n' >>"$WORK/calls"
	"$FWLIVE_TEST_UCI_NATIVE" -c "$WORK/config" -C "$WORK/overrides" -t "$WORK/delta" "$@"
}
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
reload_firewall() { :; }
logger() { :; }
operation_start=$(date +%s%N)
result=$(enable_wan_logging)
operation_end=$(date +%s%N)
case "$result" in *'"ok":true'*'"changed":true'*) ;; *) echo "unexpected result: $result" >&2; exit 1 ;; esac
[ -f "$WORK/start" ] && [ -f "$WORK/end" ] || exit 1
printf '%s %s %s\n' "$(($(cat "$WORK/end") - $(cat "$WORK/start")))" "$((operation_end - operation_start))" "$(wc -l <"$WORK/calls")"
