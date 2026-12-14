#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run the installed UCI layout in private mount and network namespaces.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
sha256sum -c SHA256SUMS
for interface in /sys/class/net/*; do
	[ ! -e "$interface/device" ]
done

work=/tmp/fw1505-rpc
umask 077
mkdir "$work"
created_etc=0 created_delta=0
cleanup() {
	rc=$?
	trap - EXIT
	if [ "$created_etc" = 1 ]; then rmdir /etc/fwlive || rc=1; fi
	if [ "$created_delta" = 1 ]; then rmdir /tmp/.uci || rc=1; fi
	rm -rf "$work"
	exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ ! -d /etc/fwlive ]; then
	mkdir /etc/fwlive
	created_etc=1
fi
if [ ! -d /tmp/.uci ]; then
	mkdir /tmp/.uci
	created_delta=1
fi
[ ! -L /etc/fwlive ] && [ ! -L /tmp/.uci ] || exit 1
original=$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd)
original_delta=$(uci changes firewall)
nft -s list ruleset > "$work/stock.before"
cp applied-ns applied-reader "$work/"
cp guest-installed-uci-worker.sh "$work/guest-applied-worker.sh"
chmod 700 "$work/applied-ns" "$work/applied-reader"
"$work/applied-reader"
[ "$original" = "$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd)" ]
pending=$(uci changes firewall)
[ "$original_delta" = "$pending" ]
nft -s list ruleset > "$work/stock.after"
cmp "$work/stock.before" "$work/stock.after"
echo 'PASS installed UCI layout left the stock guest config, delta and nft rules unchanged'
