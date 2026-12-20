#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Host-only routing oracle. No installed entry, real UCI or writer is invoked.
set -eu
umask 077
pkg=$(CDPATH='' cd -- "$(dirname "$0")/../../openwrt-feed/luci-app-fwlive" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trace=$work/trace
# shellcheck source=/dev/null
. "$pkg/root/usr/libexec/fwlive-logging.sh"
# shellcheck source=/dev/null
. "$pkg/current/wan/toggle.sh"

record() { printf '%s ' "$1" >>"$trace"; }
unexpected() { record unexpected; exit 1; }
logger() { record log; }
# The sourced adapter consumes these capture fields.
# shellcheck disable=SC2034
wan_log_capture_toggle() {
	record capture
	[ "$1" = "$action" ] || unexpected
	zone='@zone[1]'
	zone_json='"@zone[1]"'
	_toggle_capture_error=''
	case "$scenario" in
		denied) wan_log_error_json "$zone_json" wan_zone_identity_changed; return 1 ;;
		refusal|busy|pending) _toggle_capture_error=baseline_snapshot_failed ;;
	esac
	_firewall_show=original
	WAN_LOG_OPERATION_WRITE_ID=cfgabc
	WAN_LOG_OPERATION_NAME=outside
	WAN_LOG_OPERATION_NETWORK='wan wan6'
	WAN_LOG_OPERATION_DEVICE=''
	WAN_LOG_OPERATION_SECTION=''
}
# Keep the actual preamble and refusal ordering. Only simulate the lock
# and staged-change probes. Successful admission would be a test failure.
acquire_wan_log_lock() { record lock; [ "$scenario" != busy ]; }
firewall_changes_pending() { record pending; [ "$scenario" = pending ]; }
release_wan_log_lock() { record unlock; }
stock() {
	[ "$1" = "$action" ] || unexpected
	[ "$2" = captured ] || unexpected
	record shell
	if [ -n "$_toggle_capture_error" ]; then
		if wan_log_toggle_preamble "$@"; then unexpected; fi
	else
		printf 'shell-response'
	fi
}
enable_wan_logging() { stock enable "$@"; }
disable_wan_logging() { stock disable "$@"; }
uci() {
	[ "$*" = '-q show firewall' ] || unexpected
	record snapshot
	case "$scenario" in
		stale) printf changed ;;
		unreadable) printf original; return 1 ;;
		*) printf original ;;
	esac
}
ucode() {
	[ "$1" = -S ] || unexpected
	case "$2" in
		/usr/libexec/fwlive-wan-native/preflight-entry.uc)
			[ "$#" = 3 ] || unexpected
			[ "$3" = "$action" ] || unexpected
			record preflight
			case "$scenario" in
				direct) printf '{"ok":true}' ;;
				failed) printf fallback; return 1 ;;
				empty) return 0 ;;
				partial) printf '{"ok":' ;;
				space) printf 'fallback ' ;;
				*) printf 'fallback\n' ;;
			esac
			return 0 ;;
		/usr/libexec/fwlive-wan-native/installed-entry.uc) shift 2 ;;
		*) unexpected ;;
	esac
	mode=transaction
	if [ "$1" = --check ]; then mode=check; shift; fi
	record "$mode"
	[ "$1" = "$action" ] || unexpected
	[ "$2" = '@zone[1]' ] || unexpected
	[ "$3" = cfgabc ] || unexpected
	[ "$4" = outside ] || unexpected
	[ "$5" = 'wan wan6' ] || unexpected
	[ -z "$6" ] || unexpected
	[ "$7" = - ] || unexpected
	if [ "$mode" = check ]; then
		[ "$#" = 7 ] || unexpected
		printf 'identity token'
		[ "$scenario" != unsupported ] || return 1
		return 0
	fi
	[ "$#" = 8 ] || unexpected
	[ "$8" = 'identity token' ] || unexpected
	case "$scenario" in
		worker-failed) printf '{"ok":true}'; return 1 ;;
		worker-empty) return 0 ;;
		worker-partial) printf '{"ok":' ;;
		worker-fallback) printf fallback ;;
		*) printf '{"ok":true}' ;;
	esac
}
check() {
	scenario=$1
	: >"$trace"
	actual=$(native_wan_toggle "$action")
	if [ "$(cat "$trace")" != "$2 " ] || [ "$actual" != "$3" ]; then
		printf 'FAIL %s %s calls=[%s] reply=[%s]\n' "$action" "$scenario" "$(cat "$trace")" "$actual" >&2
		exit 1
	fi
	count=$((count + 1))
}
count=0
failure='{"ok":false,"changed":false,"wan_zone":null,"error":"rollback_tracking_failed"}'
changed='{"ok":false,"changed":false,"wan_zone":"@zone[1]","error":"wan_zone_identity_changed"}'
path='preflight capture check snapshot'
for action in enable disable; do
	check direct preflight '{"ok":true}'
	check failed 'preflight log' "$failure"
	check empty 'preflight log' "$failure"
	check partial preflight '{"ok":'
	check space preflight 'fallback '
	check denied 'preflight capture' "$changed"
	if [ "$action" = enable ]; then
		check busy 'preflight capture shell lock' '{"ok":false,"changed":false,"wan_zone":"@zone[1]","error":"lock_failed"}'
		check pending 'preflight capture shell lock pending unlock' '{"ok":false,"changed":false,"wan_zone":"@zone[1]","error":"firewall_changes_pending"}'
		check refusal 'preflight capture shell lock pending unlock' '{"ok":false,"changed":false,"wan_zone":"@zone[1]","error":"baseline_snapshot_failed"}'
	fi
	check unsupported 'preflight capture check shell' shell-response
	check stale "$path" "$changed"
	check unreadable "$path" "$changed"
	check success "$path transaction" '{"ok":true}'
	check worker-failed "$path transaction log" '{"ok":false,"changed":false,"wan_zone":"@zone[1]","error":"rollback_tracking_failed"}'
	check worker-empty "$path transaction" ''
	check worker-partial "$path transaction" '{"ok":'
	check worker-fallback "$path transaction" fallback
done
printf 'PASS %s WAN adapter traces and replies\n' "$count"
