#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by owner-budget.sh in the pinned disposable guest.
# shellcheck shell=sh disable=SC2154
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] && [ "$3" = wan-transitions ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ -s "$native/projected-size.uc" ]

audit_dense() {
	wan "$1" "$2"
	absent "$intent"
	nft list chain inet fw4 input_wan >"$work/input"
	[ "$(grep -c 'lab-active-' "$work/input")" = 150 ]
	if grep -q 'lab-off-' "$work/input"; then exit 1; fi
	echo "DENSE mask=$1 bytes=$(wc -c <"$config") active=150"
}

# Each rule has its own section and options. No retained padding.
awk 'BEGIN { for (i=1; i<=150; i++)
	printf "\nconfig rule\noption name lab-active-%d\noption src wan\noption proto tcp\noption dest_port %d\noption target DROP\n", i, 30000+i
}' >>"$config"
uci -N export firewall >"$work/export"
sed '1d' "$work/export" >"$config"
[ "$(wc -c <"$config")" -lt "$limit" ]
/etc/init.d/firewall reload
audit_dense 2 0
measure enable_wan_logging active
success
audit_dense 3 1
cmp "$marker" "$work/v2"

# Simulate a committed configuration import after Enable.
mode=dense
disabled=4500
addresses=0
if [ "${dense_lists:-0}" = 1 ]; then
	mode=lists
	disabled=900
	addresses=13
fi
awk -v n="$disabled" -v count="$addresses" 'BEGIN { for (i=1; i<=n; i++) {
	printf "\nconfig rule\noption name lab-off-%d\noption enabled 0\noption target DROP\n", i;
	for (j=1; j<=count; j++) printf "list src_ip 192.0.2.%d\n", j;
}
}' >>"$config"
uci -N export firewall >"$work/export"
sed '1d' "$work/export" >"$config"
size=$(wc -c <"$config")
[ "$size" -gt "$limit" ] && [ "$size" -le "$((2 * limit))" ] || exit 1
echo "DENSE input=$size disabled=$disabled addresses=$addresses"
measure logging_status dense
[ "$(jsonfilter -i "$work/reply" -e '@.wan_log')" = true ]
# One write only. If rpcd stops waiting, observe the owner independently
# and require the committed mask, applied rules and retired evidence.
start=$(ticks)
rc=0
ubus -t 45 call fwlive disable_wan_logging >"$work/reply" 2>"$work/error" || rc=$?
end=$(ticks)
echo "DISABLE elapsed_cs=$((end-start)) rc=$rc"
if [ "$rc" = 0 ]; then
	success
else
	grep -F 'No response' "$work/error"
	[ -s "$intent" ] && [ -s "$marker" ] || exit 1
	[ "$(uci get "$zone.log")" = 2 ]
	ubus -t 5 call system board >/dev/null
	for _ in $(seq 1 900); do
		[ -e "$intent" ] || break
		sleep 1
	done
	echo "LATE elapsed_cs=$(($(ticks)-start))"
fi
audit_dense 2 0
[ "$(wc -c <"$config")" = "$size" ]
absent "$marker"
# Isolate the service cost from the fwlive transaction. Keep the
# configuration unchanged and avoid filling the serial log with warnings.
if [ "$rc" = 0 ]; then
	sha256sum "$config" "$generation" >"$work/frozen"
	start=$(ticks)
	/etc/init.d/firewall reload >"$work/reload" 2>&1
	end=$(ticks)
	echo "CONTROL direct_reload elapsed_cs=$((end-start))"
	sha256sum -c "$work/frozen"
	audit_dense 2 0
fi
measure logging_status recovered
[ "$(jsonfilter -i "$work/reply" -e '@.blockers[0]')" = wan_enable_size_limit ]
sha256sum "$config" "$generation" >"$work/frozen"
measure enable_wan_logging refused
refusal wan_logging_unavailable
sha256sum -c "$work/frozen"
absent "$marker"
absent "$intent"
cp -p "$work/clean" "$config"
/etc/init.d/firewall reload
restored
remove_pair
restored
cp -p "$work/firewall" "$config"
/etc/init.d/firewall reload
echo "PASS $mode recovery and applied rule counts"
