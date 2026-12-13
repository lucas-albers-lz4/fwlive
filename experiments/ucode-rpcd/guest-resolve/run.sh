#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Restarts rpcd. Use only on a private, disposable QEMU image.
set -eu
[ "${1:-}" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1504 ]
umask 077
plugin=/usr/libexec/rpcd/fw1504
[ ! -e "$plugin" ] && [ ! -L "$plugin" ] || exit 1
objects=$(ubus list)
if echo "$objects" | grep -qx fw1504; then exit 1; fi
created=0
sink=''
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	if [ -n "$sink" ]; then
		kill "$sink" 2>/dev/null || :
		wait "$sink" 2>/dev/null || :
	fi
	rm -f hot silent
	if [ "$created" = 1 ]; then
		[ "$(readlink "$plugin")" = "$PWD/fw1504" ] || exit 1
		rm "$plugin"
		/etc/init.d/rpcd restart
		sleep 2
		objects=$(ubus list)
		if echo "$objects" | grep -qx fw1504; then exit 1; fi
		echo "$objects" | grep -qx session || exit 1
		echo "$objects" | grep -qx fwlive || exit 1
		echo 'PASS temporary resolver removed and rpcd restored'
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
rm -f hot silent
ln -s "$PWD/fw1504" "$plugin"
created=1
/etc/init.d/rpcd restart
sleep 2
ubus list fw1504 | grep -qx fw1504
call() {
	ubus -t 9 call fw1504 resolve "$1"
}
local_request='{"addresses":["127.0.0.1","127.0.0.1","::1"]}'
call "$local_request" >local.json
if [ ! -f /usr/lib/ucode/resolv.so ]; then
	ucode -S verify.uc missing local.json
	exit 0
fi
ucode -S verify.uc local local.json

# The receiver never answers. All fault queries stay on guest loopback.
./fixture sink >queries &
sink=$!
sleep 1
kill -0 "$sink"
touch silent
slow='{"addresses":["192.0.2.1","192.0.2.2","192.0.2.3","192.0.2.4","192.0.2.5","192.0.2.6"]}'
touch hot
call "$slow" >hot.json
ucode -S verify.uc hot hot.json
rm hot
invalid=$(ucode -e 'printf("%J", {addresses:[sprintf("%0129d", 0)]})')
call "$invalid" >invalid.json
ucode -S verify.uc invalid invalid.json
[ ! -s queries ]

ticks() {
	awk '{printf "%.0f\n", $1 * 100}' /proc/uptime
}
wait_queries() {
	until_cs=$(( $(ticks) + 90 ))
	while [ "$(wc -l <queries)" -lt "$1" ]; do
		[ "$(ticks)" -lt "$until_cs" ] || return 1
		ucode -e 'sleep(25)'
	done
}
start=$(ticks)
call "$slow" >one.json &
first=$!
call "$slow" >two.json &
second=$!
wait_queries 2
call "$local_request" >busy.json
[ "$(jsonfilter -i busy.json -e '@.busy')" = true ]
wait "$first"
wait "$second"
elapsed=$(( $(ticks) - start ))
[ "$elapsed" -ge 480 ] && [ "$elapsed" -lt 700 ] || exit 1
[ "$(wc -l <queries)" -eq 10 ]
ucode -S verify.uc slow one.json
ucode -S verify.uc slow two.json
echo "PASS two slow RPCs and third busy in $elapsed cs"

# Observe the exact supervised process identities before restarting rpcd.
before=$(wc -l <queries)
ubus -t 8 call fw1504 resolve "$slow" >interrupted.json 2>interrupted.err &
client=$!
wait_queries "$((before + 1))"
reader=''
for pid in $(pidof reader || :); do
	if [ "$(readlink "/proc/$pid/exe")" = "$PWD/reader" ]; then
		[ -z "$reader" ]
		reader=$pid
	fi
done
[ -n "$reader" ]
child=''
for pid in $(pidof ucode || :); do
	if [ "$(awk '/^PPid:/{print $2}' "/proc/$pid/status" 2>/dev/null)" = "$reader" ]; then
		[ -z "$child" ]
		child=$pid
	fi
done
[ -n "$child" ]
[ "$(awk '/^NSpid:/{print $NF}' "/proc/$child/status")" = 1 ]
start=$(ticks)
/etc/init.d/rpcd restart
sleep 1
[ ! -e "/proc/$reader" ] && [ ! -e "/proc/$child" ] || exit 1
rm silent
call "$local_request" >recovered.json
ucode -S verify.uc local recovered.json
elapsed=$(( $(ticks) - start ))
[ "$elapsed" -lt 400 ]
if wait "$client"; then exit 1; fi
[ ! -s interrupted.json ]
grep -q 'Request timed out' interrupted.err
echo "PASS restart cleared reader and native worker, recovered in $elapsed cs"

# A stalled stdin must hit the outer deadline, independently of DNS time.
fifo=$(mktemp -d)
mkfifo "$fifo/input"
exec 8<>"$fifo/input"
rm "$fifo/input"
rmdir "$fifo"
start=$(ticks)
rc=0
./reader <&8 8>&- >blocked.json || rc=$?
exec 8>&-
elapsed=$(( $(ticks) - start ))
[ "$rc" = 124 ] && [ ! -s blocked.json ] || exit 1
[ "$elapsed" -ge 690 ] && [ "$elapsed" -lt 850 ] || exit 1
echo "PASS stalled input deadline in $elapsed cs"
