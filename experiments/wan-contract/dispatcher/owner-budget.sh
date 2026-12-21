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
for sample in stock exact; do
	if [ "$sample" = exact ]; then fixture 2 "$limit"; fi
	measure enable_wan_logging "$sample"
	success
	wan 3 1
	cmp "$marker" "$work/v2"
	if [ "$sample" = exact ]; then [ "$(wc -c <"$config")" = "$limit" ]; fi
	measure logging_status "$sample"
	[ "$(jsonfilter -i "$work/reply" -e '@.wan_log')" = true ]
	measure disable_wan_logging "$sample"
	success
	wan 2 0
	absent "$marker"
	absent "$intent"
done
if [ ! -e "$native/projected-size.uc" ]; then
	echo 'PASS unguarded timing comparison'
else
	# The temporary init wrapper fails only the test reload.
	fixture 0002 "$limit"
	printf '#!/bin/sh\necho failed >>%s/fault\nexit 1\n' "$work" >"$work/fail"
	chmod 700 "$work/fail"
	mount --bind "$work/fail" /etc/init.d/firewall
	measure enable_wan_logging rollback
	umount /etc/init.d/firewall
	refusal firewall_reload_failed
	[ "$(cat "$work/fault")" = failed ]
	wan 0002 0
	[ "$(wc -c <"$config")" = "$limit" ]
	[ -s "$intent" ] && [ -s "$marker" ] || exit 1
	fixture 0002 "$((limit+1))"
	sha256sum "$config" "$marker" "$generation" "$intent" >"$work/frozen"
	stage
	measure enable_wan_logging staged
	refusal firewall_changes_pending
	cmp "$work/staged" /tmp/.uci/firewall
	sha256sum -c "$work/frozen"
	unstage
	measure enable_wan_logging over
	refusal wan_logging_unavailable
	sha256sum -c "$work/frozen"
	[ ! -s /var/run/fwlive/wan-writer/firewall ]
	fixture 0002 "$limit"
	measure disable_wan_logging retry
	[ "$(jsonfilter -i "$work/reply" -e '@.ok')" = true ]
	[ "$(jsonfilter -i "$work/reply" -e '@.changed')" = false ]
	wan 0002 0
	absent "$intent"
	absent "$marker"
	echo 'PASS failed reload, staged edit and preserved prior evidence'
	fixture missing "$((limit-15))"
	sha256sum "$config" "$generation" >"$work/frozen"
	measure enable_wan_logging missing_over
	refusal wan_logging_unavailable
	sha256sum -c "$work/frozen"
	absent "$marker"
	absent "$intent"
	fixture missing "$((limit-16))"
	measure enable_wan_logging missing_exact
	success
	[ "$(wc -c <"$config")" = "$limit" ]
	wan 1 1
	measure disable_wan_logging missing_exact
	success
	if uci -q get "$zone.log" >/dev/null; then exit 1; fi
	absent "$marker"
	absent "$intent"
	echo 'PASS missing option at normalized boundary'
fi
cp -p "$work/clean" "$config"
/etc/init.d/firewall reload
restored
enable_logging
# Simulate migration from an older, oversized enabled installation.
awk 'BEGIN { printf "#"; for (i=0;i<262144;i++) printf "x"; print "" }' >>"$config"
sha256sum "$config" "$marker" "$generation" >"$work/frozen"
measure disable_wan_logging oversized
refusal wan_logging_unavailable
sha256sum -c "$work/frozen"
absent "$intent"
wan 3 1
remove_pair
restored
absent /tmp/forecast
cp -p "$work/firewall" "$config"
/etc/init.d/firewall reload
echo 'PASS independent removal after oversized refusal'
