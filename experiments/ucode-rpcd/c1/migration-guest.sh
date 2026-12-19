#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Only from the read-only migration.py fixture. Package hooks run as root.
set -eu
[ "$#" = 3 ]
[ "$1" = --disposable-qemu ]
phase=$3
case "$phase" in migration|migration-prepare|migration-resume) ;; *) exit 2 ;; esac
[ "$(id -u)" = 0 ]
[ "$(pwd -P)" = /mnt/fixture ]
arch=$2
case "$arch:$(uname -m):$(cat /tmp/sysinfo/board_name)" in
	x86_64:x86_64:qemu-standard-pc-q35-ich9-2009|aarch64_generic:aarch64:qemu-qemu-virtual-machine) ;;
	*) exit 2 ;;
esac
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do [ ! -e "$interface/device" ]; done
sha256sum -c SHA256SUMS
umask 077
scratch=$(mktemp -d /tmp/fwlive-migration.XXXXXX)
work=$scratch
if [ "$phase" != migration ]; then
	work=/root/fwlive-migration-reboot
	if [ "$phase" = migration-prepare ]; then mkdir -m 0700 "$work"; fi
	ucode -S -e 'import {lstat} from "fs";
		const dir = lstat(ARGV[0]);
		assert(dir?.type === "directory" && dir.uid === 0 && dir.mode === 0700);' "$work"
fi
app=luci-app-fwlive
version=$(sed -n '1p' versions)
private_runtime=$(sed -n '2p' versions)
case "$phase:$private_runtime" in migration:1-r5|migration-prepare:1-r6|migration-resume:1-r6) ;; *) exit 2 ;; esac
resolver='ucode-mod-resolv-2026.07.09~b885dd0f-r5'
marker=/etc/fwlive/wan-log-baseline-v2
generation=/var/run/fwlive/wan-log-generation
boot_id=/proc/sys/kernel/random/boot_id
base=/mnt/fixture/base/packages.adb
public=/mnt/fixture/public/packages.adb
private=/mnt/fixture/feed/packages.adb
helpers=/usr/libexec/fwlive-poll-runtime
pkg() { apk --no-progress --no-network --repositories-file /dev/null --keys-dir "$scratch/keys" "$@"; }
mkdir "$scratch/keys"
cp -a /etc/apk/keys/. "$scratch/keys/"
pkg verify "$base"
cp public/fwlive-feed.rsa.pub "$scratch/keys/"
pkg verify "$public"
if pkg verify "$private" > "$scratch/refused" 2>&1; then exit 1; fi
grep -F 'UNTRUSTED signature' "$scratch/refused"
cp fwlive-feed.rsa.pub "$scratch/keys/lab.rsa.pub"
pkg verify "$private"

inventory() {
	pkg list --installed > "$work/list"
	awk '{print $1, $2}' "$work/list" | sort > "$work/current"
}
check_packages() {
	cp "$work/initial" "$work/want"
	for entry in "$@"; do echo "$entry" >> "$work/want"; done
	sort "$work/want" > "$work/expected"
	inventory
	cmp "$work/expected" "$work/current"
}
# Check the full plan before applying anything, even an APK world-only change.
transaction() {
	plan=$1
	shift
	pkg --simulate "$@" > "$work/plan" 2>&1
	awk '/^\([0-9]+\/[0-9]+\)/ { print $2, $3 }' "$work/plan" | sort > "$work/actions"
	[ "$(cat "$work/actions")" = "$plan" ] || { cat "$work/plan" >&2; exit 1; }
	pkg "$@" > "$work/applied" 2>&1 || { cat "$work/applied" >&2; exit 1; }
	cat "$work/applied"
}
# ubus only exposes successful registrations. Also catch a second plugin file.
plugins() {
	# A stock image may lack /usr/libexec/rpcd until the first app install.
	for dir in /usr/libexec/rpcd /usr/share/rpcd/ucode /usr/lib/rpcd; do
		if [ -d "$dir" ]; then find "$dir" ! -type d; fi
	done > "$work/plugin-paths"
	sort "$work/plugin-paths" > "$work/plugins"
}
# Verify ownership of every private helper, including the dispatcher.
check_files() {
	plugins
	cmp "$work/with-app" "$work/plugins"
	find /usr/libexec/fwlive* /usr/libexec/rpcd/fwlive ! -type d > "$work/files"
	xargs apk --no-network --repositories-file /dev/null info --who-owns < "$work/files" > "$work/owners"
	awk -v lib="$companion-$runtime" -v app="$app-$version" '
		NR == FNR { paths[$0] = 1; next }
		{
			owner = index($1, "/usr/libexec/fwlive-poll-runtime/") == 1 ? lib : app
			if (paths[$1] != 1 || $5 != owner) exit 1
			delete paths[$1]
		}
		END { for (p in paths) exit 1 }
	' "$work/files" "$work/owners"
	[ -x /usr/libexec/rpcd/fwlive ]
	[ -x "$helpers/guard" ]
	[ -x "$helpers/reader-rules" ]
	[ -x "$helpers/reader-resolve" ]
	ucode -S -e 'import {lstat} from "fs";
		const paths = ["", "/guard", "/abi-1", "/peers-1", "/poll-native-1"];
		if (ARGV[1] === "1-r6") push(paths, "/hot.uc");
		for (let path in paths) {
			let info = lstat(ARGV[0] + path);
			assert(info.uid === 0 && info.type === (path ? "file" : "directory"));
			assert(info.mode === (path === "" || path === "/guard" ? 0700 : 0600));
		}' "$helpers" "$runtime"
	cmp /usr/libexec/fwlive-poll/poll-native-1 "$helpers/poll-native-1"
	pkg query --installed --format json --fields depends "$app" > "$work/deps"
	if [ "$companion" = luci-lib-fwlive ]; then
		grep -Fq "\"luci-lib-fwlive>=$runtime\"" "$work/deps"
	elif grep -Fq luci-lib-fwlive "$work/deps"; then exit 1; fi
	if [ "$runtime" = 1-r6 ]; then
		[ "$(head -n 1 /usr/libexec/fwlive-poll/fwlive.sh)" = '#!/usr/bin/ucode -S' ]
		[ ! -e /usr/libexec/fwlive-poll/fwlive-stock.sh ]
		[ ! -e /usr/libexec/fwlive-log-filter.sh ]
	fi
	echo "PASS $companion owns runtime, app identity and helper owners match"
}
wait_registration() {
	for _ in $(seq 1 15); do
		if ubus list > "$work/objects" && grep -qx session "$work/objects" &&
			[ "$(grep -cx fwlive "$work/objects" || true)" = "$1" ]; then
			echo "PASS expected $1 fwlive registrations"
			return
		fi
		sleep 1
	done
	echo "Expected $1 fwlive registrations" >&2
	exit 1
}
restart() {
	/etc/init.d/rpcd restart
	wait_registration "$1"
}
wan() {
	echo "Checking WAN mask $1"
	[ "$(uci -q get 'firewall.@zone[1].log')" = "$1" ]
	delta=$(uci changes firewall)
	[ -z "$delta" ]
	nft list chain inet fw4 forward_wan > "$work/rules"
	awk -v count="$2" 'index($0, "log prefix \"reject wan forward: \"") { n++ } END {exit n+0 != count}' "$work/rules"
	if [ "$2" = 1 ]; then [ -s "$marker" ]; else [ ! -e "$marker" ]; [ ! -L "$marker" ]; fi
	[ ! -e /var/run/fwlive/wan-log-reload-intent ]
	[ ! -L /var/run/fwlive/wan-log-reload-intent ]
}
clean() {
	check_packages
	plugins
	cmp "$work/without-app" "$work/plugins"
	for path in /usr/libexec/fwlive* /usr/libexec/rpcd/fwlive /usr/share/rpcd/acl.d/luci-app-fwlive.json; do
		[ ! -e "$path" ]
		[ ! -L "$path" ]
	done
	sha256sum -c "$work/baseline"
	restart 0
}
# Exercise the installed registration via the loopback HTTP bridge.
request() {
	echo "Checking $2.$3"
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$@" > "$scratch/request"
	uclient-fetch -T 20 -q -O "$scratch/reply" --header='Content-Type: application/json' \
		--post-file="$scratch/request" http://127.0.0.1/ubus
	[ "$(jsonfilter -i "$scratch/reply" -e '@.result[0]')" = 0 ]
}
toggle() {
	request "$sid" fwlive "$1" '{}'
	ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(r.ok===true && r.changed===true);' < "$scratch/reply"
	wan "$2" "$3"
}
exercise_reads() {
	request 00000000000000000000000000000000 session login "{\"username\":\"migration\",\"password\":\"$password\"}"
	sid=$(jsonfilter -i "$scratch/reply" -e '@.result[1].ubus_rpc_session')
	[ "${#sid}" = 32 ]
	[ "$sid" != 00000000000000000000000000000000 ]
	tag="MIGRATE-$1: DROP IN=wan"
	logger -t fw4 "$tag OUT= SRC=192.0.2.10 DST=198.51.100.10 PROTO=TCP SPT=12345 DPT=443 LEN=52"
	sleep 1
	request "$sid" fwlive poll '{"addresses":["50"]}'
	ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1];
		assert(!r.error && length(filter(r.log, (row) => index(row.msg, ARGV[0]) >= 0))>0);' "$tag" < "$scratch/reply"
	request "$sid" fwlive rules '{}'
	ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(r.backend==="nft" && type(r.rules)==="object");' < "$scratch/reply"
	request "$sid" fwlive resolve '{"addresses":["127.0.0.1"]}'
	ucode -S -e 'import {stdin} from "fs"; assert(match(json(stdin).result[1].names["127.0.0.1"],/^localhost([.]lan)?$/));' < "$scratch/reply"
	request "$sid" fwlive logging_status '{}'
	[ "$(jsonfilter -i "$scratch/reply" -e '@.result[1].wan_zone')" = '@zone[1]' ]
}
exercise() {
	restart 1
	exercise_reads "$round"
	toggle enable_wan_logging 3 1
	toggle disable_wan_logging 2 0
	# Leave a fresh marker for the real pre-deinstall hook.
	toggle enable_wan_logging 3 1
	echo 'PASS one registration, all six methods, active logging before removal'
}

wait_http() {
	for _ in $(seq 1 40); do
		if [ "$(ubus list session 2>/dev/null)" = session ] && netstat -ltn | grep -qE '[.:]80[[:space:]]'; then return; fi
		sleep 1
	done
	echo 'Timed out waiting for rpcd and uhttpd' >&2
	exit 1
}
setup() {
	pending=$(uci changes)
	[ -z "$pending" ]
	plugins
	cp "$work/plugins" "$work/without-app"
	{ cat "$work/without-app"; echo /usr/libexec/rpcd/fwlive; } | sort > "$work/with-app"
	inventory
	cp "$work/current" "$work/initial"
	if grep -E 'fwlive|^ucode-mod-resolv-' "$work/initial"; then exit 1; fi
	sha256sum /etc/apk/world /etc/config/network > "$work/baseline"
	sha256sum /etc/config/firewall /etc/config/rpcd > "$work/config"
	cp -p /etc/config/rpcd /etc/config/firewall "$work/"
	clean
	password=$(cat /proc/sys/kernel/random/uuid)
	section=$(uci add rpcd login)
	uci set "rpcd.$section.username=migration"
	uci set "rpcd.$section.password=$(uhttpd -m "$password")"
	uci add_list "rpcd.$section.read=luci-app-fwlive"
	uci add_list "rpcd.$section.read=luci-mod-status-logs"
	uci add_list "rpcd.$section.write=luci-app-fwlive"
	uci commit rpcd
	uci set 'firewall.@zone[1].log=2'
	uci commit firewall
	fw4 check
	/etc/init.d/firewall reload
	wan 2 0
	sha256sum /etc/config/firewall > "$work/before"
}

select_source() {
	source=$1
	if [ "$source" = public ]; then
		companion=fwlive-poll-runtime
		runtime=1-r5
		index=$public
		other=$private
	else
		companion=luci-lib-fwlive
		runtime=$private_runtime
		index=$private
		other=$public
	fi
}
install_round() {
	echo "Installing from $source"
	expected=$(printf 'Installing %s\n' "$app" "$companion" ucode-mod-resolv | sort)
	transaction "$expected" -X "$index" -X "$base" add "$app=$version"
	check_packages "$app-$version noarch" "$companion-$runtime $arch" "$resolver $arch"
	check_files
	if pkg --simulate -X "$other" -X "$base" add fwlive-poll-runtime luci-lib-fwlive > "$work/conflict" 2>&1; then exit 1; fi
	grep -F "breaks: luci-lib-fwlive-${private_runtime}[!fwlive-poll-runtime>=0]" "$work/conflict"
	# APK can auto-purge the optional runtime before the app. Retain it explicitly.
	echo 'Default removal simulation only'
	pkg --simulate del "$app"
	transaction '' add "$companion"
	exercise
}
remove_round() {
	transaction "Purging $app" del "$app"
	grep -Fq "Executing $app-$version.pre-deinstall" "$work/applied"
	wan 2 0
	sha256sum -c "$work/before"
	check_packages "$companion-$runtime $arch" "$resolver $arch"
	[ -x "$helpers/guard" ]
	echo 'PASS hook restored WAN before runtime removal'
	transaction "$(printf 'Purging %s\n' "$companion" ucode-mod-resolv | sort)" del "$companion"
	clean
	echo "PASS $source removal, no stale helpers or registration, all unrelated packages preserved"
}
checkpoint() {
	cat "$boot_id" > "$work/boot-id"
	[ -s "$work/boot-id" ]
	[ -s "$generation" ]
	sha256sum /etc/apk/world /etc/config/firewall /etc/config/rpcd "$marker" > "$work/active"
	printf '%s\n' "$password" > "$work/password"
	sync
	echo 'PASS installed private C1 pair and committed WAN baseline ready for reboot'
}
resume() {
	before=$(cat "$work/boot-id")
	after=$(cat "$boot_id")
	[ -n "$before" ] && [ -n "$after" ] && [ "$before" != "$after" ] || {
		echo 'Expected a new Linux boot ID' >&2
		exit 1
	}
	[ ! -e "$generation" ]
	[ ! -L "$generation" ]
	sha256sum -c "$work/active"
	check_packages "$app-$version noarch" "$companion-$runtime $arch" "$resolver $arch"
	check_files
	wait_registration 1
	wan 3 1
	password=$(cat "$work/password")
	rm "$work/password"
	exercise_reads 2-reboot
	sha256sum -c "$work/active"
	echo 'PASS clean reboot preserved the C1 pair, WAN baseline and applied log rule with fresh RPC reads'
}

wait_http
if [ "$phase" = migration-resume ]; then
	select_source private
	resume
	remove_round
else
	setup
	round=1
	select_source public
	install_round
	remove_round
	round=2
	select_source private
	install_round
	if [ "$phase" = migration-prepare ]; then
		checkpoint
		exit 0
	fi
	remove_round
fi
round=3
select_source public
install_round
remove_round
cp -p "$work/firewall" "$work/rpcd" /etc/config/
restart 0
/etc/init.d/firewall reload
sha256sum -c "$work/config"
echo "PASS $arch public -> private -> public"
