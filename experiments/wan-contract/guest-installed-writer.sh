#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Fixture-only response comparison; no RPC overlay and no live firewall reload.
# Functions and variables below are consumed by the sourced shipped helper.
# shellcheck disable=SC1090,SC2034,SC2329
set -eu
[ "$#" = 2 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw-direct ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
case "$2" in *[!0-9a-f]*|'') exit 2 ;; esac
[ "${#2}" = 64 ]
helper=/usr/libexec/fwlive-logging.sh
[ -f "$helper" ] && [ ! -L "$helper" ] || exit 2
printf '%s  %s\n' "$2" "$helper" | sha256sum -c -
for path in /tmp/.uci/firewall /var/run/uci/firewall; do
	[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
before=$(sha256sum /etc/config/firewall /etc/config/rpcd /usr/share/rpcd/acl.d/luci-app-fwlive.json)
umask 077
shell_work=''
native_work=''
cleanup() {
	result=$?
	trap - EXIT
	[ -z "$shell_work" ] || rm -rf "$shell_work"
	[ -z "$native_work" ] || rm -rf "$native_work"
	[ "$before" = "$(sha256sum /etc/config/firewall /etc/config/rpcd /usr/share/rpcd/acl.d/luci-app-fwlive.json)" ] || result=1
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || result=1
	done
	if [ "$result" = 0 ]; then echo 'PASS installed config and ACL hashes unchanged'; fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
make_work() {
	work=$1
	mkdir "$work/config" "$work/overrides" "$work/delta" "$work/writer"
	: >"$work/lock"
	cat >"$work/config/firewall" <<'CONFIG'
config zone
	option name 'lan'
	list network 'lan'
config zone
	option name 'wan'
	list network 'wan'
	list network 'wan6'
	option log '002'
CONFIG
}
shell_work=$(mktemp -d /tmp/fw1505.XXXXXXXX)
make_work "$shell_work"
native_work=$(mktemp -d /tmp/fw1505.XXXXXXXX)
make_work "$native_work"
# Avoid positional slicing: this wrapper also runs on stock BusyBox ash.
show_config() { /sbin/uci -c "$1/config" -C "$1/overrides" -t "$1/delta" show firewall; }
shell_action() (
	work=$shell_work
	FWLIVE_WAN_LOG_BASELINE_FILE="$work/baseline"
	FWLIVE_WAN_LOG_LOCK_FILE="$work/lock"
	FWLIVE_WAN_LOG_GENERATION_FILE="$work/generation"
	. "$helper"
	if [ "$WAN_LOG_BASELINE_FILE" != "$work/baseline" ] ||
	   [ "$WAN_LOG_LEGACY_BASELINE_FILE" != "$work/baseline.legacy" ] ||
	   [ "$WAN_LOG_LOCK_FILE" != "$work/lock" ] ||
	   [ "$WAN_LOG_GENERATION_FILE" != "$work/generation" ]; then
		exit 2
	fi
	uci() { /sbin/uci -c "$work/config" -C "$work/overrides" -t "$work/delta" "$@"; }
	logger() { :; }
	compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
	# Capture mode in a variable because reload has its own positional args.
	reload_mode=$2
	reload_firewall() { echo reload >>"$work/reloads"; [ "$reload_mode" = ok ]; }
	case "$1" in
		enable) enable_wan_logging ;;
		disable) disable_wan_logging ;;
		restore) restore_wan_log_baseline ;;
		*) exit 2 ;;
	esac
)
compare() {
	action=$1
	mode=$2
	expected_changed=$3
	expected_mask=$4
	expected_rc=${5:-0}
	generation_policy=${6:-exact}
	if [ "$generation_policy" = restore-retry ]; then
		[ -f "$shell_work/baseline" ] && [ -f "$native_work/baseline" ] || return 1
		reload_count_before=$(wc -l <"$shell_work/reloads")
		generation_before=$(cat "$shell_work/generation")
		[ "$(cat "$native_work/generation")" = "$generation_before" ]
	fi
	shell_rc=0
	native_rc=0
	shell_action "$action" "$mode" >"$shell_work/result" || shell_rc=$?
	ucode -S -- ./installed-fixture.uc "$native_work" "$action" "$mode" >"$native_work/result" || native_rc=$?
	[ "$shell_rc" = "$expected_rc" ]
	[ "$native_rc" = "$expected_rc" ]
	if [ "$action" = restore ]; then
		[ ! -s "$shell_work/result" ] && [ ! -s "$native_work/result" ] || return 1
	else
		ucode -S -e '
			import { readfile } from "fs";
			const a = json(readfile(ARGV[0]));
			const b = json(readfile(ARGV[1]));
			assert(sprintf("%J", a) == sprintf("%J", b), "reply mismatch");
			assert(a.ok === (ARGV[2] == "ok") && a.changed === (ARGV[3] == "true"));
			assert(a.wan_zone == "@zone[1]");
			if (ARGV[2] == "fail") assert(a.error == "firewall_reload_failed");
		' "$shell_work/result" "$native_work/result" "$mode" "$expected_changed"
	fi
	show_config "$shell_work" >"$shell_work/show"
	show_config "$native_work" >"$native_work/show"
	cmp "$shell_work/show" "$native_work/show"
	grep -Fxq "firewall.@zone[1].log='$expected_mask'" "$shell_work/show"
	for name in baseline reloads; do
		if [ -e "$shell_work/$name" ]; then
			[ -f "$native_work/$name" ]
			[ ! -L "$native_work/$name" ]
			cmp "$shell_work/$name" "$native_work/$name"
		else
			[ ! -e "$native_work/$name" ]
			[ ! -L "$native_work/$name" ]
		fi
	done
	if [ "$generation_policy" = restore-retry ]; then
		[ ! -e "$shell_work/baseline" ] && [ ! -e "$native_work/baseline" ] || return 1
		[ "$(cat "$shell_work/generation")" = "$generation_before" ]
		[ "$(cat "$native_work/generation")" = "$((generation_before + 1))" ]
		[ "$(wc -l <"$shell_work/reloads")" = "$((reload_count_before + 1))" ]
		echo 'PASS restore retry preserved the mask, retired the marker and advanced only the native generation'
	else
		cmp "$shell_work/generation" "$native_work/generation"
	fi
	[ ! -s "$shell_work/delta/firewall" ]
	[ ! -s "$native_work/delta/firewall" ]
	[ ! -s "$native_work/writer/firewall" ]
	echo "PASS fixture response, exit and state: $action $mode"
}
compare enable ok true 3
compare enable ok false 3
compare disable ok true 2
compare disable ok false 2
compare enable ok true 3
compare restore ok true 2
compare enable fail false 2
compare enable ok true 3
compare disable fail false 3
compare restore fail false 2 1
compare restore ok false 2 0 restore-retry
