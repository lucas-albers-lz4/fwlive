#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Private configuration only. Run on the disposable 25.12.5 x86/64 lab VM.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw-direct ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
helper=/usr/libexec/fwlive-logging.sh
digest=1e2b0fcd928340fa4ce5be70dd81ddb3bad73bdd8d222706a56dadce4179683d
printf '%s  %s\n' "$digest" "$helper" | sha256sum -c -
umask 077
work=$(mktemp -d /tmp/fw1505.XXXXXXXX)
readonly work
trap 'rm -rf "$work"' EXIT
mkdir "$work/config" "$work/overrides" "$work/delta" "$work/writer"
: >"$work/lock"
clean_host() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
	done
}
native() {
	clean_host
	/sbin/uci -c "$work/config" -C "$work/overrides" -t "$work/delta" "$@"
}
# The installed helper consumes the overrides and backend flags when sourced.
# shellcheck disable=SC2034
installed() (
	FWLIVE_WAN_LOG_BASELINE_FILE="$work/baseline"
	FWLIVE_WAN_LOG_LOCK_FILE="$work/lock"
	FWLIVE_WAN_LOG_GENERATION_FILE="$work/generation"
	# shellcheck disable=SC1090
	. "$helper"
	[ "$WAN_LOG_BASELINE_FILE" = "$work/baseline" ]
	[ "$WAN_LOG_LOCK_FILE" = "$work/lock" ]
	[ "$WAN_LOG_GENERATION_FILE" = "$work/generation" ]
	uci() ( native "$@" )
	logger() { :; }
	compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
	reload_firewall() { echo reload >>"$work/reloads"; }
	case "$1" in
		enable) enable_wan_logging >"$work/result"; [ "$(jsonfilter -i "$work/result" -e '@.ok')" = true ] ;;
		restore) restore_wan_log_baseline ;;
		*) exit 2 ;;
	esac
)
direct() {
	ucode -S -- ./test-lifecycle.uc "$work" "$1" "${2:-ok}" >"$work/result"
	ucode -S -e '
		import { readfile } from "fs";
		const reply = json(readfile(ARGV[0]));
		if (ARGV[1] == "ok")
			assert(reply.changed === true && !exists(reply, "error"), "expected change");
		else if (ARGV[1] == "fail")
			assert(reply.error == "firewall_reload_failed" && reply.rolledBack === true, "expected rollback");
		else
			assert(reply.error == "firewall_changes_pending", "expected refusal");
	' "$work/result" "${3:-${2:-ok}}"
	[ ! -s "$work/writer/firewall" ]
}
verify() {
	native show firewall >"$work/actual"
	cmp "$work/$1" "$work/actual"
	[ ! -s "$work/delta/firewall" ]
	[ ! -s "$work/writer/firewall" ]
	[ "$(cat "$work/generation")" = "$2" ]
	[ "$(wc -l <"$work/reloads")" -eq "$3" ]
	if [ "$1" = enabled ]; then
		cmp "$work/expected" "$work/baseline"
	else
		[ ! -e "$work/baseline" ]
	fi
}
clean_host
cp /etc/config/firewall "$work/original"
cp "$work/original" "$work/config/firewall"
wan='firewall.@zone[1]'
[ "$(native get "$wan.name")" = wan ]
[ "$(native get "$wan.network")" = 'wan wan6' ]
native set "$wan.log=002"
native commit firewall
native show firewall >"$work/before"
sed "s/^firewall[.]@zone\\[1\\][.]log='002'$/firewall.@zone[1].log='3'/" "$work/before" >"$work/enabled"
printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan wan6\n\n-\n002\n' >"$work/expected"

direct enable
verify enabled 1 1
installed restore
verify before 2 2
echo 'PASS direct Enable and installed shell restore'
installed enable
verify enabled 3 3
direct restore
verify before 4 4
echo 'PASS installed shell Enable and direct restore'

[ "$(native get "firewall.@zone[0].input")" = ACCEPT ]
native set 'firewall.@zone[0].input=REJECT'
[ -s "$work/delta/firewall" ]
cp "$work/delta/firewall" "$work/staged"
direct enable ok pending
cmp "$work/staged" "$work/delta/firewall"
native revert firewall
verify before 4 4
echo 'PASS pending LAN edit preserved'

direct enable fail
[ ! -s "$work/delta/firewall" ]
cmp "$work/expected" "$work/baseline"
native show firewall >"$work/actual"
cmp "$work/before" "$work/actual"
[ "$(cat "$work/generation")" = 6 ]
[ "$(wc -l <"$work/reloads")" -eq 5 ]
echo 'PASS failed reload restored padded mask'
clean_host
cmp "$work/original" /etc/config/firewall
echo 'PASS guest firewall file unchanged'
