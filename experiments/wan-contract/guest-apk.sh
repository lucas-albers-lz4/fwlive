#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Disposable guest only. Uses two trusted local APKs and real reloads.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ]
[ "$PWD" = /tmp/fw1505 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
umask 077
artifacts=$PWD
work=$(mktemp -d /tmp/fw1505.XXXXXX)
cd "$work"
echo "Comparisons in $work. Discard the disposable guest after the test."
package=luci-app-fwlive
marker=/etc/fwlive/wan-log-baseline-v2
generation=/var/run/fwlive/wan-log-generation
worker=/usr/libexec/fwlive-logging-status-worker.uc
zone='firewall.@zone[1]'
for rev in 1 2; do
	[ -s "$artifacts/$package-0.1.61-r$rev.apk" ]
done
clean() {
	changes=$(uci changes firewall)
	[ -z "$changes" ]
}
installed() {
	apk --no-network --repositories-file /dev/null list --installed "$package" | grep -q "^$package-0[.]1[.]61-r$1 "
	if [ "$1" = 2 ]; then [ -s "$worker" ]; else [ ! -e "$worker" ]; fi
}
check_action() {
	if [ "$2" = Reinstalling ]; then
		# apk-tools has reported both forms for same-version reinstall.
		version="0.1.61-r$1"
		grep -Fq -e ") Reinstalling $package ($version)" \
			-e ") Replacing $package ($version -> $version)" transaction
	else
		grep -Fq ") $2 $package (" transaction
	fi
}
install_revision() {
	echo "Installing r$1"
	apk --no-network --repositories-file /dev/null add --allow-untrusted --force-reinstall "$artifacts/$package-0.1.61-r$1.apk" >transaction 2>&1 || {
		cat transaction >&2
		return 1
	}
	cat transaction
	check_action "$1" "$2"
	installed "$1"
	/etc/init.d/rpcd restart
	for _ in 1 2 3 4 5; do
		sleep 1
		if ubus list | grep -qx fwlive; then return 0; fi
	done
	return 1
}
expect_mask() {
	[ "$(uci get "$zone.log")" = "$1" ]
	status=$(ubus call fwlive logging_status)
	[ "$(jsonfilter -s "$status" -e '@.wan_zone')" = '@zone[1]' ]
	value=$(jsonfilter -s "$status" -e '@.wan_log')
	[ "$value" = "$2" ]
}
enable_logging() {
	reply=$(ubus call fwlive enable_wan_logging)
	[ "$(jsonfilter -s "$reply" -e '@.ok')" = true ]
	[ "$(jsonfilter -s "$reply" -e '@.changed')" = true ]
	expect_mask 3 true
	[ -s "$marker" ] && [ -s "$generation" ] || exit 1
	clean
}
save_enabled() {
	cp /etc/config/firewall enabled
	cp "$marker" baseline
	cp "$generation" revision
	uci changes firewall >pending
}
preserved() {
	cmp enabled /etc/config/firewall
	cmp baseline "$marker"
	cmp revision "$generation"
	uci changes firewall >after
	cmp pending after
	expect_mask 3 true
	echo "PASS $1 preserved enabled config, marker, generation and staging"
}
remove_enabled() {
	clean
	apk --no-network --repositories-file /dev/null del "$package"
	list=$(apk --no-network --repositories-file /dev/null list --installed "$package")
	[ -z "$list" ]
	[ ! -e "$worker" ]
	[ ! -e /usr/libexec/rpcd/fwlive ]
	[ ! -e "$marker" ]
	[ ! -e /etc/fwlive/wan-log-baseline ]
	clean
	uci export firewall >restored
	cmp original restored
	echo "PASS r$1 removal restored original firewall export"
}

installed 1
clean
[ ! -e "$marker" ]
[ ! -e /etc/fwlive/wan-log-baseline ]
[ "$(uci get "$zone.name")" = wan ]
expect_mask 2 false
uci export firewall >original
enable_logging
save_enabled
# Preserve an unrelated, uncommitted edit across real package transitions.
if uci -q get "$zone.fw1505" >/dev/null; then exit 1; fi
uci set "$zone.fw1505=pending"
uci changes firewall >pending
[ -s pending ]
install_revision 2 Upgrading
preserved upgrade
install_revision 2 Reinstalling
preserved reinstall
install_revision 1 Downgrading
preserved downgrade
uci revert "$zone.fw1505"
remove_enabled 1

install_revision 2 Installing
expect_mask 2 false
enable_logging
# A pending delta alone could block a mistaken restore. Repeat without it.
save_enabled
install_revision 2 Reinstalling
preserved clean-reinstall
remove_enabled 2
# Each removal hook must also understand the other version's marker.
install_revision 1 Installing
enable_logging
save_enabled
install_revision 2 Upgrading
preserved r1-to-r2
remove_enabled 2
install_revision 2 Installing
enable_logging
save_enabled
install_revision 1 Downgrading
preserved r2-to-r1
remove_enabled 1
install_revision 1 Installing
expect_mask 2 false
clean
uci export firewall >restored
cmp original restored
echo 'PASS returned to r1 and the starting WAN mask'
