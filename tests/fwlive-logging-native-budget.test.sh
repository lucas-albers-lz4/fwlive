#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Optional native-libuci regression: FWLIVE_TEST_UCI_NATIVE=/path/to/uci sh ...
set -eu
[ -n "${FWLIVE_TEST_UCI_NATIVE:-}" ] || { echo 'SKIP: FWLIVE_TEST_UCI_NATIVE is not set'; exit 0; }
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
umask 077
mkdir -p "$WORK/config" "$WORK/overrides" "$WORK/delta" "$WORK/state"
export FWLIVE_WAN_LOG_LOCK_FILE="$WORK/state/lock"
export FWLIVE_WAN_LOG_BASELINE_FILE="$WORK/state/baseline"
export FWLIVE_WAN_LOG_GENERATION_FILE="$WORK/state/generation"
printf "config zone\n\toption name 'wan'\n\tlist network 'wan'\n" >"$WORK/config/firewall"
. "$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh"
flock() {
	command flock "$@" || return $?
	[ "$*" != '-n 9' ] || touch "$WORK/held"
	[ "$*" != '-u 9' ] || rm -f "$WORK/held"
	return 0
}
uci() {
	[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || return 1
	[ ! -e "$WORK/held" ] || printf '.\n' >>"$WORK/calls"
	"$FWLIVE_TEST_UCI_NATIVE" -c "$WORK/config" -C "$WORK/overrides" -t "$WORK/delta" "$@"
}
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
reload_firewall() { :; }
logger() { :; }
result=$(enable_wan_logging)
case "$result" in *'"ok":true'*'"changed":true'*) ;; *) echo "FAIL: $result" >&2; exit 1 ;; esac
calls=$(wc -l <"$WORK/calls")
[ "$calls" -le 28 ] || { echo "FAIL: unset Enable used $calls locked UCI calls (limit 28)" >&2; exit 1; }
echo "native unset Enable: $calls locked UCI calls"
