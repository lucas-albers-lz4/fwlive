#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Only invoked from the read-only disk of qemu-installed-native-smoke.py.
set -eu
[ "$#" = 3 ]
[ "$1" = --disposable-qemu ]
[ "$(id -u)" = 0 ]
[ "$(pwd -P)" = /mnt/fixture ]
[ "$2" = x86_64 ]
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
case "$3" in
	short-128|short-512) workload=short ;;
	long-128) workload=long ;;
	*) exit 2 ;;
esac
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do [ ! -e "$interface/device" ]; done
sha256sum -c SHA256SUMS
umask 077
work=$(mktemp -d /tmp/fwlive-baseline.XXXXXX)
for _ in $(seq 1 40); do
	if [ "$(ubus list session 2>/dev/null)" = session ] && netstat -ltn | grep -qE '[.:]80[[:space:]]'; then break; fi
	sleep 1
done
[ "$(ubus list session)" = session ]
[ -z "$(uci changes)" ]
mkdir "$work/keys"
cp -a /etc/apk/keys/. "$work/keys/"
cp fwlive-feed.rsa.pub "$work/keys/"
base=/mnt/fixture/base/packages.adb
feed=/mnt/fixture/feed/packages.adb
app=$(sed -n '1p' versions)
runtime=$(sed -n '2p' versions)

pkg() { apk --no-network --repositories-file /dev/null --keys-dir "$work/keys" "$@"; }
revision() {
	pkg query --installed --format json --fields name,version,arch "$1" > "$work/query"
	[ "$(jsonfilter -i "$work/query" -e '@[*].name')" = "$1" ]
	[ "$(jsonfilter -i "$work/query" -e '@[0].version')" = "$2" ]
	[ "$(jsonfilter -i "$work/query" -e '@[0].arch')" = "$3" ]
	echo "PASS $1 $2 $3"
}
absent() {
	if pkg info -e "$1"; then echo "Unexpected $1" >&2; exit 1; fi
}
absent luci-app-fwlive
absent fwlive-poll-runtime
absent ucode-mod-resolv
pkg verify "$base" "$feed"
pkg -X "$feed" -X "$base" add "luci-app-fwlive=$app"
revision fwlive-poll-runtime "$runtime" x86_64
[ -x /usr/libexec/fwlive-poll-runtime/guard ]
[ -f /usr/libexec/fwlive-poll-runtime/abi-1 ]
pkg info -e ucode-mod-resolv
ucode -S -e 'require("resolv");'
cmp /usr/libexec/fwlive-poll/poll-native-1 /usr/libexec/fwlive-poll-runtime/poll-native-1
revision luci-app-fwlive "$app" noarch

/etc/init.d/rpcd restart
for _ in 1 2 3 4 5; do
	if [ "$(ubus list fwlive 2>/dev/null)" = fwlive ]; then break; fi
	sleep 1
done
[ "$(ubus list fwlive)" = fwlive ]
mkdir /tmp/fw1502
cp reply-memory.sh /tmp/fw1502/
cd /tmp/fw1502
printf 'PACKAGE cell=%s cpus=%s\n' "$3" "$(grep -c '^processor' /proc/cpuinfo)"
uname -sr
awk '/^MemTotal:/{print}' /proc/meminfo
sha256sum /usr/libexec/rpcd/fwlive /mnt/fixture/sampler reply-memory.sh
for trial in 1 2 3; do
	printf 'TRIAL %s\n' "$trial"
	FWLIVE_PERF_WORKLOAD="$workload" sh reply-memory.sh --disposable-qemu stock /mnt/fixture/sampler
done
