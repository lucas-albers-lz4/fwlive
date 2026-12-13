#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Disposable OpenWrt QEMU guest only. This test restarts rpcd.
set -eu
[ "${1:-}" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1500 ]
[ "$(nft -j list ruleset | wc -c)" -gt 4096 ]
objects=$(ubus list)
if printf '%s\n' "$objects" | grep -qx fw1500; then exit 1; fi
plugin=/usr/libexec/rpcd/fw1500
plugin_created=0
mkdir -p /usr/libexec/rpcd
[ ! -e "$plugin" ] && [ ! -L "$plugin" ] || exit 1
umask 077
./fixture sink >queries &
sink=$!
cleanup() {
	result=$?
	trap - EXIT
	kill "$sink" 2>/dev/null || :
	wait "$sink" 2>/dev/null || :
	if [ "$plugin_created" = 1 ] && [ "$(readlink "$plugin")" = "$PWD/fw1500" ]; then
		rm "$plugin"
		/etc/init.d/rpcd restart
		for attempt in 1 2 3 4 5; do
			sleep 1
			objects=$(ubus list) || continue
			if printf '%s\n' "$objects" | grep -qx system &&
			   printf '%s\n' "$objects" | grep -qx session &&
			   ! printf '%s\n' "$objects" | grep -qx fw1500; then
				echo "Verified cleanup after $attempt s"
				exit "$result"
			fi
		done
		echo 'Failed to verify rpcd recovery' >&2
		exit 1
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
ln -s "$PWD/fw1500" "$plugin"
plugin_created=1
/etc/init.d/rpcd restart
sleep 1
kill -0 "$sink"
ubus list fw1500 | grep -qx fw1500
./rules.uc >direct.json
./reader-rules >supervised.json
cmp direct.json supervised.json
ubus -t 7 call fw1500 rules >rpc.json
ucode ./rules-check.uc direct.json rpc.json
for mode in rules-timeout rules-restart pair-timeout restart client-timeout rpcd-timeout; do
	./check.sh "$mode"
done
