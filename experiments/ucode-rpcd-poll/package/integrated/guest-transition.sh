#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Exercise the two private APK versions from a read-only disposable guest fixture.
set -eu
umask 077
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
for iface in /sys/class/net/*; do
	[ ! -e "$iface/device" ]
done
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
sha256sum -c SHA256SUMS

package=luci-app-fwlive
baseline="$PWD/$package-0.1.61-r2.apk"
first="$PWD/$package-0.1.61-r1503.apk"
owner=/usr/libexec/fwlive-poll-lab
view=/www/luci-static/resources/view/status/fwlive.js
apk_local() { apk --no-network --repositories-file /dev/null "$@"; }
package_is_installed() {
	local inventory
	inventory=$(apk_local list --installed "$package") || return 1
	printf '%s\n' "$inventory" | grep -q "^$package-0[.]1[.]61-r$1 "
}
files() {
	sha256sum /usr/libexec/rpcd/fwlive "$view" /usr/share/rpcd/acl.d/luci-app-fwlive.json \
		/etc/config/firewall /etc/config/rpcd /etc/config/system
}
signatures() {
	local all
	all=$(ubus -t 1 -v list fwlive) || return 1
	printf '%s\n' "$all" | sed -n '/^[[:space:]]/p'
}
check_original_status() {
	local tries=0 observed status
	while [ "$tries" -lt 12 ]; do
		if observed=$(signatures 2>/dev/null) && [ "$observed" = "$expected_signatures" ] &&
			status=$(ubus -t 1 call fwlive logging_status 2>/dev/null) && [ "$status" = "$expected_status" ]; then
			return 0
		fi
		sleep 1
		tries=$((tries + 1))
	done
	return 1
}
stop_and_check_slots() {
	/etc/init.d/rpcd stop
	[ -z "$(pidof rpcd || :)" ]
	if [ -d "$owner" ]; then
		for slot in "$owner/slot-one" "$owner/slot-two"; do
			[ -f "$slot" ]
			[ ! -L "$slot" ]
			(flock -n -x 9) 9<"$slot"
		done
	fi
}

package_is_installed 2
[ ! -e "$owner" ]
[ ! -L "$owner" ]
expected_files=$(files)
expected_signatures=$(signatures)
[ "$(printf '%s\n' "$expected_signatures" | wc -l)" = 6 ]
expected_status=$(ubus -t 1 call fwlive logging_status)

mkdir /tmp/fw1502
cp ./admission-check.sh /tmp/fw1502/
cd /tmp/fw1502
stop_and_check_slots
apk_local add --allow-untrusted "$first"
package_is_installed 1503
/etc/init.d/rpcd start
check_original_status

sh ./admission-check.sh --disposable-qemu packaged-dedicated --upgrade-lab-apk
package_is_installed 1504
check_original_status
sh ./admission-check.sh --disposable-qemu packaged-dedicated --downgrade-lab-apk
package_is_installed 1503
check_original_status

stop_and_check_slots
apk_local add --allow-untrusted --force-reinstall "$baseline"
package_is_installed 2
/etc/init.d/rpcd start
check_original_status
[ "$(files)" = "$expected_files" ]
[ ! -e "$owner" ]
[ ! -L "$owner" ]
echo 'PASS original r2 owner, view, ACL, configuration and RPC signatures restored after both transitions'
