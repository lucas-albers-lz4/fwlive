#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Run only from the read-only fixture volume of a disposable 25.12.5 Q35 guest.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] && [ "$(id -u)" = 0 ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
awk '
	$5 == "/mnt/fixture" { mounts++; readonly = index("," $6 ",", ",ro,") }
	END { exit !(mounts == 1 && readonly) }
' /proc/self/mountinfo || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
for interface in /sys/class/net/*; do [ ! -e "$interface/device" ]; done
sha256sum -c SHA256SUMS
printf '%s  %s\n' 9af4b7dca443443cbedb5a571edca46ef58a2a938568f150195428cbef1e39a2 baseline.apk | sha256sum -c -
apk_local() { apk --no-network --repositories-file /dev/null --allow-untrusted "$@"; }
absent() {
	local list
	list=$(apk_local list --installed "$@") && [ -z "$list" ]
}
stock_ready() {
	pidof uhttpd >/dev/null && ubus list session 2>/dev/null | grep -qx session
}
attempt=0
until stock_ready; do
	[ "$attempt" -lt 45 ]
	attempt=$((attempt + 1))
	sleep 1
done
ip link set lo up
absent luci-app-fwlive fwlive-poll-runtime
[ ! -e /var/run/fwlive-poll-admission ]
[ ! -L /var/run/fwlive-poll-admission ]
apk_local add /mnt/fixture/baseline.apk
restart() {
	/etc/init.d/rpcd restart
	sleep 2
	ubus list fwlive | grep -qx fwlive
}
hashes() {
	sha256sum /usr/libexec/rpcd/fwlive /usr/share/rpcd/acl.d/luci-app-fwlive.json \
		/etc/config/rpcd /etc/config/firewall /etc/apk/world
}
signatures() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
restart
original=$(hashes)
sigs=$(signatures)
status=$(ubus call fwlive logging_status)
[ "$(printf '%s\n' "$sigs" | wc -l)" = 6 ]

apk_local -X /mnt/fixture/older/packages.adb add luci-app-fwlive=0.1.61-r1603
inventory=$(apk_local list --installed fwlive-poll-runtime)
printf '%s\n' "$inventory" | grep -q '^fwlive-poll-runtime-1-r1 x86_64 '
! grep -q '^fwlive-poll-runtime' /etc/apk/world || exit 1
restart
[ "$(signatures)" = "$sigs" ]
echo 'PASS the older trial app selected its exact optional runtime automatically'

mkdir -m 700 /tmp/fw1502
(
	cd /tmp/fw1502
	tar xf /mnt/fixture/roles.tar
	sh ./roles.sh --disposable-qemu --installed-reply-budget
)
sh ./active-runtime-transition.sh --disposable-qemu --app-revisions
absent fwlive-poll-runtime
[ "$(signatures)" = "$sigs" ]
(
	cd /tmp/fw1502
	sh ./roles.sh --disposable-qemu --installed-filter
)
apk_local add /mnt/fixture/baseline.apk
restart
[ "$(hashes)" = "$original" ]
[ "$(signatures)" = "$sigs" ]
[ "$(ubus call fwlive logging_status)" = "$status" ]
absent fwlive-poll-runtime
echo 'PASS exact pinned local r2 package, ACL, config, package world and six signatures restored'
