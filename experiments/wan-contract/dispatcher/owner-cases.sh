#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by the disposable C1 guest setup in test-owner-guest.py.
# shellcheck shell=sh disable=SC2154
set -eu
[ "$#" -eq 3 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] && [ "$3" = wan-transitions ] || exit 2
install_pair newer Installing
[ "$(uci get rpcd.@rpcd[0].timeout)" = 30 ]
[ -s /usr/libexec/fwlive-wan-native/reload-admission.uc ]
libexec=/usr/libexec
for file in "$libexec"/fwlive-wan-native "$libexec"/fwlive-wan-native/* \
	"$libexec"/fwlive-poll "$libexec"/fwlive-poll/* "$libexec"/fwlive-logging* \
	"$libexec"/rpcd/fwlive /usr/share/rpcd/acl.d/luci-app-fwlive.json; do
	case "$file" in
		"$libexec"/fwlive-poll|"$libexec"/fwlive-wan-native) want=directory:0700 ;;
		"$libexec"/fwlive-poll/fwlive.uc|"$libexec"/rpcd/fwlive) want=file:0700 ;;
		"$libexec"/fwlive-poll/*|"$libexec"/fwlive-wan-native/*) want=file:0600 ;;
		*) want='file' ;;
	esac
	ucode -S -e 'import {lstat} from "fs"; const f=lstat(ARGV[0]);
		assert(f.uid===0 && f.gid===0 && !(f.mode & 022));
		assert(ARGV[1]===f.type || ARGV[1]===sprintf("%s:%04o",f.type,f.mode));' "$file" "$want"
done

# Hold only the guest's stock fw4 lock. Fail closed if the fixture stops
# advancing and let the helper exit independently even on test failure.
hold_firewall() {
	(
		flock -x 8
		touch "$work/held"
		for _ in $(seq 1 100); do
			[ ! -f "$work/release" ] || exit 0
			sleep 1
		done
		exit 1
	) 8>/var/run/fw4.lock &
	holder=$!
	for _ in $(seq 1 15); do [ ! -e "$work/held" ] || break; sleep 1; done
	[ -e "$work/held" ]
}

check_busy() {
	sha256sum /etc/config/firewall "$marker" "$intent" "$generation" >"$work/frozen"
	ubus -t 10 call fwlive "${1}_wan_logging" >"$work/refused"
	ucode -S -e 'import {stdin} from "fs"; const r=json(stdin);
		assert(r.ok===false && r.changed===false && r.error==="wan_logging_unavailable");' <"$work/refused"
	sha256sum -c "$work/frozen"
}

for first in enable disable; do
	if [ "$first" = disable ]; then
		enable_logging
		second=enable
	else
		restored
		second=disable
	fi
	hold_firewall
	rc=0
	ubus -t 55 call fwlive "${first}_wan_logging" >"$work/result" 2>&1 || rc=$?
	[ "$rc" -ne 0 ]
	grep 'No response' "$work/result"
	if [ "$first" = enable ]; then wan 3 0; else wan 2 1; fi
	cmp "$work/v2" "$marker"
	[ -s "$intent" ]
	original=$(cat "$generation")
	check_busy "$first"
	flock -n /etc/fwlive/logging.lock true
	ubus -t 45 call fwlive "${second}_wan_logging" >"$work/next" 2>&1 &
	next=$!
	if [ "$second" = enable ]; then target=3; else target=2; fi
	# The generation advances before the intent and committed mask.
	for _ in $(seq 1 10); do
		if [ "$(uci get "$zone.log")" = "$target" ] &&
			[ "$(jsonfilter -i "$intent" -e '@.generation')" = "$((original+1))" ] &&
			[ "$(jsonfilter -i "$intent" -e '@.action')" = "$second" ]; then break; fi
		sleep 1
	done
	[ "$(cat "$generation")" = "$((original+1))" ]
	[ "$(uci get "$zone.log")" = "$target" ]
	[ "$(jsonfilter -i "$intent" -e '@.generation')" = "$((original+1))" ]
	[ "$(jsonfilter -i "$intent" -e '@.action')" = "$second" ]
	check_busy "$second"
	check_busy "$first"
	ubus -t 10 call system board >/dev/null
	ubus -t 10 call fwlive logging_status >"$work/status"
	kill -0 "$next"
	if [ "$both_timeout" = 1 ]; then
		rc=0
		wait "$next" || rc=$?
		[ "$rc" -ne 0 ]
		grep 'No response' "$work/next"
		sha256sum /etc/config/firewall "$marker" "$intent" "$generation" >"$work/both"
		registration 1
		ubus -t 10 call system board >/dev/null
		ubus -t 10 call fwlive logging_status >"$work/status"
		check_busy "$first"
		check_busy "$second"
		sha256sum -c "$work/both"
		kill -0 "$holder"
		echo "PASS both timed out, status available after restart $first $second"
	fi
	touch "$work/release"
	wait "$holder"
	if [ "$both_timeout" = 0 ]; then
		wait "$next"
		ucode -S -e 'import {stdin} from "fs"; const r=json(stdin);
			assert(r.ok===true && r.changed===true);' <"$work/next"
	fi
	for _ in $(seq 1 15); do
		if flock -n /var/run/fwlive-wan-enable true && flock -n /var/run/fwlive-wan-disable true; then break; fi
		sleep 1
	done
	flock -n /var/run/fwlive-wan-enable true
	flock -n /var/run/fwlive-wan-disable true
	[ "$(cat "$generation")" = "$((original+1))" ]
	absent "$intent"
	if [ "$second" = enable ]; then
		wan 3 1
		cmp "$work/v2" "$marker"
		toggle disable
	fi
	restored
	rm "$work/held" "$work/release"
	echo "PASS two admitted actions, duplicates refused, drain $first $second"
done
enable_logging
remove_pair
restored
cp -p "$work/firewall" /etc/config/firewall
/etc/init.d/firewall reload
echo "PASS active removal after contention"
