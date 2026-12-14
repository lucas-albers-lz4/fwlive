#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Exercise only the private native fixture and its stub reload.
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
umask 077
work=$(mktemp -d /tmp/fw1505.XXXXXXXX)
worker=
cleanup() {
	if [ -n "$worker" ]; then
		kill "$worker" 2>/dev/null || :
		wait "$worker" 2>/dev/null || :
	fi
	rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
original=$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd)
mkdir "$work/config" "$work/delta" "$work/overrides" "$work/writer"
: > "$work/lock"
cat > "$work/config/firewall" <<'CONFIG'
config zone
	option name 'lan'
	list network 'lan'

config zone
	option name 'wan'
	list network 'wan'
	list network 'wan6'
	option log '002'
CONFIG
mask() {
	/sbin/uci -c "$work/config" -C "$work/overrides" -t "$work/delta" -q get 'firewall.@zone[1].log'
}
start() {
	ucode -S -- ./test-lifecycle.uc "$work" enable hold-ok > "$work/first" &
	worker=$!
	attempt=0
	while [ "$attempt" -lt 50 ]; do
		if [ -s "$work/reloads" ]; then
			return
		fi
		kill -0 "$worker"
		ucode -e 'sleep(100)'
		attempt=$((attempt + 1))
	done
	echo 'could not observe reload callback' >&2
	return 1
}
start
[ "$(cat "$work/reloads")" = reload ]
[ "$(mask)" = 3 ]
[ -s "$work/baseline" ]
kill "$worker"
status=0
wait "$worker" || status=$?
worker=
[ "$status" = 143 ]
[ ! -s "$work/first" ]
printf 'Enable interrupted at reload callback with committed mask %s and worker exit %s\n' "$(mask)" "$status"
retry=$(ucode -S -- ./test-lifecycle.uc "$work" enable ok)
ucode -S -e 'const reply = json(ARGV[0]); assert(reply.changed === false && !exists(reply, "error"));' "$retry"
[ "$(cat "$work/reloads")" = reload ]
[ -s "$work/baseline" ]
[ "$(mask)" = 3 ]
printf 'Retry reply %s and callback count %s\n' "$retry" "$(wc -l < "$work/reloads")"
restore=$(ucode -S -- ./test-lifecycle.uc "$work" restore ok)
ucode -S -e 'const reply = json(ARGV[0]); assert(reply.changed === true && !exists(reply, "error"));' "$restore"
[ "$(mask)" = 002 ]
[ ! -e "$work/baseline" ]
[ "$(wc -l < "$work/reloads")" -eq 2 ]
[ ! -s "$work/writer/firewall" ]
[ ! -s "$work/delta/firewall" ]
[ "$original" = "$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd)" ]
printf 'PASS explicit Restore returned the private mask to %s\n' "$(mask)"
