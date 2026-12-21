#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by the pinned, networkless guest setup in test-owner-guest.py.
# shellcheck shell=sh disable=SC2154
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] && [ "$3" = wan-transitions ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
install_pair newer Installing
native=/usr/libexec/fwlive-wan-native
config=/etc/config/firewall
cp -p "$config" "$work/clean"
limit=262144
absent /tmp/forecast

# Size the retained padding with this guest's serializer. Exclude only
# the export header. Inert sections exercise libuci without adding rules.
normalized() {
	uci -N export firewall >"$work/export"
	[ "$(head -n 1 "$work/export")" = 'package firewall' ]
	echo "$(( $(wc -c <"$work/export") - 17 ))"
}
fixture() {
	cp -p "$work/clean" "$config"
	if [ "$1" = missing ]; then
		uci delete "$zone.log"
	else
		uci set "$zone.log=$1"
	fi
	uci commit firewall
	awk 'BEGIN { for (i=0;i<1200;i++) print "config lab\noption item abcdefghijklmnopqrstuvwxyz" }' >>"$config"
	printf "config lab 'size_probe'\nlist note \"l'été\"\nlist note 'café'\noption pad x\n" >>"$config"
	bytes=$(normalized)
	fill=$(($2 - bytes))
	[ "$fill" -gt 0 ]
	sed -i '$d' "$config"
	printf 'option pad x' >>"$config"
	printf '%*s\n' "$fill" '' | tr ' ' x >>"$config"
	[ "$(wc -c <"$config")" -lt "${ceiling:-$limit}" ]
	[ "$(normalized)" = "$2" ]
}

ticks() { awk '{printf "%.0f\n",$1*100}' /proc/uptime; }
measure() {
	rm -f "$work/done"
	ucode -S -e '
		import { lstat, readfile } from "fs";
		let low = null, n = 0;
		while (true) {
			const line = match(readfile("/proc/meminfo"), /MemAvailable:\s+([0-9]+)/);
			assert(line);
			const value = int(line[1]);
			if (low === null || value < low) low = value;
			n++;
			sleep(50);
			if (lstat(ARGV[0]) || n >= 1100) break;
		}
		printf("min_available_kib=%d samples=%d", low, n);
	' "$work/done" >"$work/memory" &
	sampler=$!
	start=$(ticks)
	ubus -t 45 call fwlive "$1" >"$work/reply"
	end=$(ticks)
	touch "$work/done"
	wait "$sampler"
	echo "SAMPLE $2 $1 elapsed_cs=$((end-start)) $(cat "$work/memory")"
	cat "$work/reply"
}
success() {
	[ "$(jsonfilter -i "$work/reply" -e '@.ok')" = true ]
	[ "$(jsonfilter -i "$work/reply" -e '@.changed')" = true ]
}
refusal() {
	[ "$(jsonfilter -i "$work/reply" -e '@.ok')" = false ]
	[ "$(jsonfilter -i "$work/reply" -e '@.changed')" = false ]
	[ "$(jsonfilter -i "$work/reply" -e '@.error')" = "$1" ]
}
if [ -e ./owner-dense.sh ]; then
	# shellcheck disable=SC1091
	. ./owner-dense.sh
	exit 0
fi
if [ -e ./owner-recovery.sh ]; then
	# shellcheck disable=SC1091
	. ./owner-recovery.sh
	exit 0
fi
echo "missing recovery or dense fixture" >&2
exit 2
