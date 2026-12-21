#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Dedicated test APK only; never install on a real router.
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw1505-hook-lab ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
ucode -S -e '
	import { lstat } from "fs";
	const d = lstat("/tmp/fw1505-hook-lab");
	assert(d?.type == "directory" && d.uid == 0 && d.mode == 0700);
	for (let n in ["installed-fixture.uc", "installed-map.uc", "direct.uc", "wan-policy.uc", "lifecycle.uc", "state.uc", "lock.uc", "guest-run.sh", "lab-1.apk", "lab-2.apk"]) {
		const f = lstat("/tmp/fw1505-hook-lab/" + n);
		assert(f?.type == "file" && f.uid == 0 && f.nlink == 1 && !(f.mode & 0022));
	}
'
apk --no-network --repositories-file /dev/null list --installed luci-app-fwlive | grep -q '^luci-app-fwlive-0[.]1[.]61-r2 '
for digest in "$2" "$3"; do
	case "$digest" in *[!0-9a-f]*|'') exit 2 ;; esac
	[ "${#digest}" = 64 ]
done
printf '%s  %s\n' "$2" lab-1.apk | sha256sum -c -
printf '%s  %s\n' "$3" lab-2.apk | sha256sum -c -
fixture=/tmp/fw1505.LAB00001
[ ! -e "$fixture" ] && [ ! -L "$fixture" ] || exit 1
package=fwlive-wan-hook-lab
hook=/usr/libexec/fwlive-wan-hook-lab
[ ! -e "$hook" ] && [ ! -L "$hook" ] || exit 1
printf '%s  %s\n' f4dbbfc52053581541eb068bf978e88e91ad7ea9c9816d0b2c7b1666407c1348 /usr/libexec/rpcd/fwlive | sha256sum -c -
printf '%s  %s\n' d0c1bf47fc3a9867ed628a9be4a8cf6989fdc3f3bc2ab7a691d664bc3d482fa1 /usr/libexec/fwlive-logging.sh | sha256sum -c -
printf '%s  %s\n' 6bfcb9ae2a9927969a11cd7fcf59e24ed92c44615d043cc61843402a7fd23d49 /usr/share/rpcd/acl.d/luci-app-fwlive.json | sha256sum -c -
[ -z "$(apk --no-network --repositories-file /dev/null list --installed "$package")" ]
for path in /tmp/.uci/firewall /var/run/uci/firewall; do
	[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
pending=$(uci changes firewall)
rpcd_pending=$(uci changes rpcd)
[ -z "$pending" ] && [ -z "$rpcd_pending" ] || exit 1
real_state() {
	for path in /etc/fwlive/wan-log-baseline-v2 /etc/fwlive/wan-log-baseline /var/run/fwlive/wan-log-generation; do
		[ ! -L "$path" ] || return 1
		if [ -e "$path" ]; then [ -f "$path" ] || return 1; sha256sum "$path"; else printf 'absent %s\n' "$path"; fi
	done
}
original=$(sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/system /etc/config/network /usr/libexec/rpcd/fwlive /usr/libexec/fwlive-logging.sh /usr/share/rpcd/acl.d/luci-app-fwlive.json /etc/apk/world)
original_real_state=$(real_state)
signatures() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
original_signatures=$(signatures)
[ "$(printf '%s\n' "$original_signatures" | wc -l)" = 6 ]
umask 077
mkdir -m 700 "$fixture"
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	[ "$original" = "$(sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/system /etc/config/network /usr/libexec/rpcd/fwlive /usr/libexec/fwlive-logging.sh /usr/share/rpcd/acl.d/luci-app-fwlive.json /etc/apk/world)" ] || result=1
	[ "$original_signatures" = "$(signatures)" ] || result=1
	[ "$original_real_state" = "$(real_state)" ] || result=1
	changes=$(uci changes firewall) || result=1
	rpcd_changes=$(uci changes rpcd) || result=1
	[ -z "$changes" ] && [ -z "$rpcd_changes" ] || result=1
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || result=1
	done
	if [ "$result" = 0 ]; then
		rm -rf "$fixture"
		echo 'PASS stock firewall, package world, RPC owner, ACL and signatures unchanged'
	else
		echo 'Private fixture retained; discard guest' >&2
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$fixture/config" "$fixture/overrides" "$fixture/delta" "$fixture/writer"
: >"$fixture/lock"
printf 'ok\n' >"$fixture/mode"
cat >"$fixture/config/firewall" <<'CONFIG'
config zone
	option name 'lan'
	list network 'lan'
config zone
	option name 'wan'
	list network 'wan'
	list network 'wan6'
	option log '002'
CONFIG
mask() { /sbin/uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" -q get 'firewall.@zone[1].log'; }
installed() { apk --no-network --repositories-file /dev/null list --installed "$package" | grep -q "^$package-$1-r1 "; }
add() {
	apk --no-network --repositories-file /dev/null add --allow-untrusted --force-reinstall "$PWD/lab-$1.apk" >"$fixture/apk.log" 2>&1 || { cat "$fixture/apk.log" >&2; return 1; }
	cat "$fixture/apk.log"
	installed "$2"
	if [ "$3" = Reinstalling ]; then
		grep -Fq -e ") Reinstalling $package ($2-r1)" -e ") Replacing $package ($2-r1 -> $2-r1)" "$fixture/apk.log"
	else
		grep -Fq ") $3 $package (" "$fixture/apk.log"
	fi
}
remove() {
	apk --no-network --repositories-file /dev/null del "$package" >"$fixture/apk.log" 2>&1 || { cat "$fixture/apk.log" >&2; return 1; }
	cat "$fixture/apk.log"
	grep -Fq "Executing $package-$1-r1.pre-deinstall" "$fixture/apk.log"
	[ -z "$(apk --no-network --repositories-file /dev/null list --installed "$package")" ]
	[ ! -e "$hook" ] && [ ! -L "$hook" ] || return 1
}
hook_calls() { awk -v n="$1" '$0 != "restore" { bad=1 } END { exit (bad || NR != n) }' "$fixture/hook.calls"; }
fixture_enable() {
	ucode -S -- ./installed-fixture.uc "$fixture" enable ok >"$fixture/enable.result"
	ucode -S -e 'import { readfile } from "fs"; const r=json(readfile(ARGV[0])); assert(r?.ok === true && r.changed === true && r.wan_zone === "@zone[1]");' "$fixture/enable.result"
	[ "$(mask)" = 3 ] && [ -s "$fixture/baseline" ] || exit 1
}
state() { sha256sum "$fixture/config/firewall" "$fixture/baseline" "$fixture/generation" "$fixture/reloads"; }
add 1 1.0 Installing
[ ! -e "$fixture/hook.calls" ]
fixture_enable
saved=$(state)
add 2 2.0 Upgrading
[ "$saved" = "$(state)" ] && [ ! -e "$fixture/hook.calls" ] || exit 1
echo 'PASS upgrade retained private marker and did not run restore'
add 2 2.0 Reinstalling
[ "$saved" = "$(state)" ] && [ ! -e "$fixture/hook.calls" ] || exit 1
echo 'PASS reinstall retained private marker and did not run restore'
add 1 1.0 Downgrading
[ "$saved" = "$(state)" ] && [ ! -e "$fixture/hook.calls" ] || exit 1
echo 'PASS downgrade retained private marker and did not run restore'
remove 1.0
[ "$(mask)" = 002 ] && [ ! -e "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 2 ] && [ "$(wc -l <"$fixture/reloads")" = 2 ] || exit 1
hook_calls 1
echo 'PASS removal invoked one private native restore and retired marker'
add 2 2.0 Installing
fixture_enable
printf 'fail\n' >"$fixture/mode"
remove 2.0
[ "$(mask)" = 002 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 4 ] && [ "$(wc -l <"$fixture/reloads")" = 4 ] || exit 1
hook_calls 2
echo 'PASS failed stub reload retained private retry marker after removal'
add 2 2.0 Installing
printf 'ok\n' >"$fixture/mode"
remove 2.0
[ "$(mask)" = 002 ] && [ ! -e "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 5 ] && [ "$(wc -l <"$fixture/reloads")" = 5 ] || exit 1
hook_calls 3
[ ! -s "$fixture/delta/firewall" ] && [ ! -s "$fixture/writer/firewall" ] || exit 1
echo 'PASS fresh removal retried native restore and retired marker'
