#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Two boots of one fresh, networkless, disposable OpenWrt overlay.
set -eu
[ "$#" = 2 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$2" = prepare ] || [ "$2" = check ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do
	[ ! -e "$interface/device" ]
done
sha256sum -c SHA256SUMS
umask 077
work=/etc/fwlive-boot-test
marker=/etc/fwlive/wan-log-baseline-v2
intent=/var/run/fwlive/wan-log-reload-intent
generation=/var/run/fwlive/wan-log-generation
writer=/var/run/fwlive/wan-writer
boot_id=/proc/sys/kernel/random/boot_id
mask() { uci -q get 'firewall.@zone[1].log'; }
verify_rules() {
	nft list chain inet fw4 forward_wan > "$work/forward-wan"
	awk -v count="$1" 'index($0, "log prefix \"reject wan forward: \"") { logs++ } END { exit logs+0 != count }' "$work/forward-wan"
}
reload() { fw4 check >&2 && /etc/init.d/firewall reload >&2; }
absent() {
	for path in "$@"; do
		[ ! -e "$path" ] || return 1
		[ ! -L "$path" ] || return 1
	done
}

case "$2" in
prepare)
	absent /etc/fwlive /var/run/fwlive
	[ "$(uci -q get 'firewall.@zone[1].name')" = wan ]
	pending=$(uci changes firewall)
	[ -z "$pending" ]
	mkdir "$work"
	cp -p /etc/config/firewall "$work/firewall"
	sha256sum /etc/config/network /etc/config/rpcd > "$work/untouched"
	reload
	nft -s list ruleset > "$work/original-rules"
	cat "$boot_id" > "$work/boot-before"
	verify_rules 0
	uci set 'firewall.@zone[1].log=002'
	uci commit firewall
	reload
	rc=0
	ucode -S -e '
		import { transactInstalled } from "./lifecycle.uc";
		const reply = transactInstalled("enable", () => exit(44));
		die("missed after-commit boundary: " + sprintf("%J", reply));
	' || rc=$?
	[ "$rc" = 44 ]
	[ "$(mask)" = 3 ]
	[ -s "$intent" ]
	[ -s "$marker" ]
	[ -s "$generation" ]
	[ ! -s "$writer/firewall" ]
	[ ! -L "$writer/firewall" ]
	absent /etc/fwlive/wan-log-reload-intent
	verify_rules 0
	echo 'PASS native process exited after commit and before reload with volatile intent'
	;;
check)
	before=$(cat "$work/boot-before")
	after=$(cat "$boot_id")
	[ -n "$before" ]
	[ -n "$after" ]
	[ "$before" != "$after" ]
	absent "$generation" "$intent" "$writer"
	[ -s "$marker" ]
	[ "$(mask)" = 3 ]
	verify_rules 1
	echo 'PASS a fresh OpenWrt boot applied the committed rule with the baseline intact'
	ucode -S -e '
		import { transactInstalled } from "./lifecycle.uc";
		const reply = transactInstalled("restore", () =>
			system(["/bin/sh", "-ec", "/sbin/fw4 check >&2; exec /etc/init.d/firewall reload >&2"]) === 0);
		assert(reply.changed === true && !exists(reply, "error"), sprintf("%J", reply));
	'
	[ "$(mask)" = 002 ]
	absent "$intent" "$marker"
	[ ! -s "$writer/firewall" ]
	[ ! -L "$writer/firewall" ]
	verify_rules 0
	cp -p "$work/firewall" /etc/config/firewall
	reload
	sha256sum -c "$work/untouched"
	cmp "$work/firewall" /etc/config/firewall
	nft -s list ruleset > "$work/final-rules"
	sync
	cmp "$work/original-rules" "$work/final-rules"
	rm -r "$work"
	echo 'PASS native Restore preserved 002 and the guest returned to its original nft rules'
	;;
esac
