#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Disposable x86/64 guest only. Uses real package hooks and firewall reloads.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ]
[ "$PWD" = /tmp/fw1505 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
if grep -qx "DISTRIB_RELEASE='24.10.8'" /etc/openwrt_release; then
	series=24.10
	base=release
elif grep -qx "DISTRIB_RELEASE='23.05.5'" /etc/openwrt_release; then
	series=23.05
	base=older
	[ -s older.ipk ]
else
	exit 2
fi
umask 077
artifacts=$PWD
[ -s release.ipk ] && [ -s candidate.ipk ] || exit 2
work=$(mktemp -d /tmp/fw1505.XXXXXX)
cd "$work"
echo "Testing $series. Discard the guest after the run. Evidence in $work"
package=luci-app-fwlive
zone='firewall.@zone[1]'
marker=/etc/fwlive/wan-log-baseline-v2
generation=/var/run/fwlive/wan-log-generation

# 23.05 drops the revision. Check the installed helper even when both
# packages report the same version. Digests identify the tested builds.
installed() {
	case "$1" in
		older) rev=0; digest=896f491c703adb68335eba4ef216f4fc3a74ad7b4ccaa66d65805b3af9e7f0cf ;;
		release) rev=1; digest=1e2b0fcd928340fa4ce5be70dd81ddb3bad73bdd8d222706a56dadce4179683d ;;
		candidate) rev=2; digest=d0c1bf47fc3a9867ed628a9be4a8cf6989fdc3f3bc2ab7a691d664bc3d482fa1 ;;
		*) return 1 ;;
	esac
	version=0.1.61
	if [ "$1" = older ]; then version=0.1.60; fi
	if [ "$series" = 24.10 ]; then version="$version-r$rev"; fi
	opkg status "$package" >package-info
	grep -Fxq "Version: $version" package-info
	grep -q '^Status: .* installed$' package-info
	printf '%s  /usr/libexec/fwlive-logging.sh\n' "$digest" | sha256sum -c -
	grep -Fxq "LEGACY_POLL_SERIES=$series" /usr/libexec/rpcd/fwlive
}
transition() {
	build=$1
	shift
	opkg install "$@" "$artifacts/$build.ipk"
	installed "$build"
	/etc/init.d/rpcd restart
	for _ in 1 2 3 4 5; do
		sleep 1
		if ubus list | grep -qx fwlive; then return 0; fi
	done
	return 1
}
clean() {
	changes=$(uci changes firewall)
	[ -z "$changes" ]
}
mask() {
	[ "$(uci get "$zone.log")" = "$1" ]
	status=$(ubus call fwlive logging_status)
	[ "$(jsonfilter -s "$status" -e '@.wan_zone')" = '@zone[1]' ]
	[ "$(jsonfilter -s "$status" -e '@.wan_log')" = "$2" ]
}
enable_logging() {
	clean
	mask 2 false
	reply=$(ubus call fwlive enable_wan_logging)
	[ "$(jsonfilter -s "$reply" -e '@.ok')" = true ]
	[ "$(jsonfilter -s "$reply" -e '@.changed')" = true ]
	mask 3 true
	clean
	[ -s "$marker" ] && [ -s "$generation" ] || exit 1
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
	mask 3 true
	echo "PASS $1 preserved configuration, staging, marker and generation"
}
restored() {
	clean
	[ ! -e "$marker" ]
	[ ! -e /etc/fwlive/wan-log-baseline ]
	uci export firewall >after
	cmp original after
	echo "PASS $1 restored original firewall and retired baseline"
}
remove_enabled() {
	clean
	opkg remove "$package"
	opkg list-installed >packages
	if grep -q "^$package - " packages; then exit 1; fi
	[ ! -e /usr/libexec/rpcd/fwlive ]
	[ ! -e /usr/libexec/fwlive-logging.sh ]
	restored "$1"
}

installed release
clean
[ ! -e "$marker" ]
[ ! -e /etc/fwlive/wan-log-baseline ]
[ "$(uci get "$zone.name")" = wan ]
if uci -q get "$zone.fw1505" >/dev/null; then exit 1; fi
uci export firewall >original

# The two 23.05 builds have the same version. Use the previous release
# for a genuine downgrade and upgrade in that series.
if [ "$series" = 23.05 ]; then transition older --force-downgrade; fi
enable_logging
uci set "$zone.fw1505=pending"
uci changes firewall >pending
[ -s pending ]
transition candidate
preserved staged-upgrade
transition "$base" --force-downgrade
preserved staged-downgrade
uci revert "$zone.fw1505"
# Repeat without staging, so it cannot mask an unintended restore.
clean
uci changes firewall >pending
transition candidate
preserved clean-upgrade
remove_enabled candidate-with-base-marker
transition candidate
enable_logging
transition "$base" --force-downgrade
preserved clean-downgrade
remove_enabled base-with-candidate-marker
transition release

# Unlike APK reinstall, opkg --force-reinstall removes the old package
# first. The old hook restores before the new helper is installed.
enable_logging
transition release --force-reinstall
restored release-reinstall
mask 2 false
if [ "$series" = 23.05 ]; then
	enable_logging
	transition candidate --force-reinstall
	restored same-version-replacement
else
	transition candidate
fi
enable_logging
transition candidate --force-reinstall
restored candidate-reinstall
enable_logging
remove_enabled candidate-removal
transition release
mask 2 false
restored final-release
