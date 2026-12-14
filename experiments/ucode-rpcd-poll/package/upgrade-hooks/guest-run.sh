#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run only on a fresh, disposable networkless x86/64 Q35 guest.
set -eu
umask 077
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$1 == "/dev/vdb" && $2 == "/mnt/fixture" && $4 ~ /^ro(,|$)/ { found = 1 } END { exit !found }' /proc/mounts
for interface in /sys/class/net/*; do
	[ ! -e "$interface/device" ]
done
sha256sum -c SHA256SUMS

package=fwlive-apk-hook-probe
fixture=/tmp/fwlive-apk-hook-probe
payload=/usr/libexec/fwlive-apk-hook-probe
apk_local() { apk --no-network --repositories-file /dev/null "$@"; }
inventory() { apk_local list --installed "$package"; }

[ ! -e "$payload" ] && [ ! -L "$payload" ]
installed=$(inventory)
[ -z "$installed" ]
apk_local --version
original=$(sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/network /etc/apk/world)
mkdir "$fixture"
trap 'rm -rf "$fixture"' EXIT
trap 'exit 1' HUP INT TERM

apply() (
	revision="$1" expected="$2" result=0
	shift 2
	apk_local add --allow-untrusted "$@" "$PWD/probe-$revision.apk" || result="$?"
	printf 'APPLY version=%s rc=%s installed=%s\n' "$revision" "$result" "$(cat "$payload/marker")"
	[ "$result" = "$expected" ]
	[ "$(cat "$payload/marker")" = "$revision" ]
	installed=$(inventory)
	printf '%s\n' "$installed" | grep -q "^$package-0[.]0[.]1-r$revision "
)

apply 1 0
apply 2 0
apply 4 0
apply 2 0
apply 1 0
apply 2 0
apply 3 1
apply 4 0
apply 4 0 --force-reinstall
cat "$fixture/hooks"
cat > "$fixture/expected" <<'TRACE'
pre 0.0.1-r2 0.0.1-r1 installed=1
post 0.0.1-r2 0.0.1-r1 installed=2
pre 0.0.1-r4 0.0.1-r2 installed=2
post 0.0.1-r4 0.0.1-r2 installed=4
pre 0.0.1-r2 0.0.1-r4 installed=4
post 0.0.1-r2 0.0.1-r4 installed=2
pre 0.0.1-r2 0.0.1-r1 installed=1
post 0.0.1-r2 0.0.1-r1 installed=2
reject 0.0.1-r3 0.0.1-r2 installed=2
post 0.0.1-r3 0.0.1-r2 installed=3
pre 0.0.1-r4 0.0.1-r3 installed=3
post 0.0.1-r4 0.0.1-r3 installed=4
pre 0.0.1-r4 0.0.1-r4 installed=4
post 0.0.1-r4 0.0.1-r4 installed=4
TRACE
cmp "$fixture/expected" "$fixture/hooks"

apk_local del "$package"
[ ! -e "$payload" ] && [ ! -L "$payload" ]
installed=$(inventory)
[ -z "$installed" ]
[ "$original" = "$(sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/network /etc/apk/world)" ]
printf '%s\n' 'PASS incoming hook order, failed-hook replacement, and fixture removal'
