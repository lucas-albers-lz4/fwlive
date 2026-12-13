#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Uses the guest firewall UCI lock and restarts rpcd. Disposable Q35 guest only.
set -eu
[ "${1:-}" = --disposable-qemu ]
[ "$(id -u)" -eq 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1504 ]
ucode -e 'const dir = require("fs").stat("."); assert(dir.uid == 0 && dir.mode == 448);'
if [ -e silent ] || [ -L silent ]; then
	printf '%s\n' 'Refusing to replace the existing silent marker' >&2
	exit 1
fi

plugin_dir=/usr/libexec/rpcd
plugin=$plugin_dir/fw1500shared
if [ -e "$plugin" ] || [ -L "$plugin" ]; then
	printf '%s\n' 'Refusing to replace the existing rpcd plugin' >&2
	exit 1
fi
objects=$(ubus list)
if printf '%s\n' "$objects" | grep -qx fw1500shared; then exit 1; fi
umask 077
created=0
created_dir=0
marker_created=0
sink=''
locked=0
cleanup() {
	result=$?
	trap - EXIT
	if [ "$locked" -eq 1 ]; then flock -u 8 || result=1; fi
	if [ -n "$sink" ]; then kill "$sink" 2>/dev/null || :; wait "$sink" 2>/dev/null || :; fi
	if [ "$marker_created" -eq 1 ]; then rm silent || result=1; fi
	if [ "$created" -eq 1 ]; then
		[ "$(readlink "$plugin")" = "$PWD/fw1500shared" ] || exit 1
		rm "$plugin"
		/etc/init.d/rpcd restart
		sleep 1
		objects=$(ubus list)
		if printf '%s\n' "$objects" | grep -qx fw1500shared; then exit 1; fi
		printf '%s\n' "$objects" | grep -qx session
		printf '%s\n' "$objects" | grep -qx system
		echo 'PASS temporary object removed and rpcd restored'
	fi
	if [ "$created_dir" -eq 1 ]; then rmdir "$plugin_dir" || exit 1; fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ ! -d "$plugin_dir" ]; then mkdir "$plugin_dir"; created_dir=1; fi
ln -s "$PWD/fw1500shared" "$plugin"
created=1
/etc/init.d/rpcd restart
sleep 1
ubus list fw1500shared | grep -qx fw1500shared
rpcd_pid=$(pidof rpcd)

known='{"addresses":["127.0.0.1","127.0.0.1","::1"]}'
slow='{"addresses":["192.0.2.1","192.0.2.2","192.0.2.3","192.0.2.4","192.0.2.5","192.0.2.6"]}'
rule_call() { ubus -t 8 call fw1500shared rules; }
resolve_call() { ubus -t "$1" call fw1500shared resolve "$2"; }
assert_busy() { [ "$(printf '%s\n' "$1" | jsonfilter -e '@.busy')" = true ]; }
ticks() { awk '{printf "%.0f\n", $1 * 100}' /proc/uptime; }
elapsed() { echo $(( $(ticks) - start )); }
timed_rules_call() {
	status=0
	rule_call >rules-timeout.out 2>rules-timeout.err || status=$?
	elapsed >rules-timeout.cs
	return "$status"
}
slot_free() { ( exec 9<"$1"; flock -n 9 ); }
reader_pid() {
	for pid in $(pidof "$1" || :); do
		if [ "$(readlink "/proc/$pid/exe" 2>/dev/null)" = "$PWD/$1" ]; then
			echo "$pid"
			return
		fi
	done
	return 1
}
namespace_init() {
	for pid in $(pidof ucode || :); do
		if [ "$(awk '/^PPid:/{print $2}' "/proc/$pid/status" 2>/dev/null)" = "$1" ] &&
			[ "$(awk '/^NSpid:/{print $NF}' "/proc/$pid/status")" -eq 1 ]; then
			echo "$pid"
			return
		fi
	done
	return 1
}
namespace_gone() {
	[ ! -e "/proc/$1" ] && [ ! -e "/proc/$2" ] || return 1
	for path in /proc/[0-9]*/ns/pid; do
		[ "$(readlink "$path" 2>/dev/null || :)" != "$3" ] || return 1
	done
}

./rules.uc >rules-direct.json
rule_call >rules-baseline.json
ucode ./rules-check.uc rules-direct.json rules-baseline.json
resolve_call 6 "$known" >resolve-baseline.json
ucode -S verify.uc local resolve-baseline.json
./fixture sink >queries &
sink=$!
sleep 1
kill -0 "$sink"
( set -C; : >silent )
marker_created=1
checksum=$(sha256sum /etc/config/firewall)
exec 8</etc/config/firewall
flock -n -x 8
locked=1
start=$(ticks)
timed_rules_call 8<&- &
rules_client=$!
until rules_reader=$(reader_pid reader-rules) && rules_init=$(namespace_init "$rules_reader"); do
	[ "$(elapsed)" -lt 100 ]
	ucode -e 'sleep(20)'
done
rules_ns=$(readlink "/proc/$rules_init/ns/pid")
until rules_uci=$(pidof uci) &&
	[ "$(awk '/^PPid:/{print $2}' "/proc/$rules_uci/status" 2>/dev/null)" = "$rules_init" ]; do
	[ "$(elapsed)" -lt 100 ]
	ucode -e 'sleep(20)'
done
resolve_start=$(ticks)
resolve_call 1 "$slow" 8<&- >resolve-timeout.out 2>resolve-timeout.err &
resolve_client=$!
until [ -s queries ] && resolver=$(reader_pid reader-resolve) && resolver_init=$(namespace_init "$resolver"); do
	[ "$(elapsed)" -lt 100 ]
	ucode -e 'sleep(20)'
done
resolver_ns=$(readlink "/proc/$resolver_init/ns/pid")
[ "$rules_ns" != "$resolver_ns" ]
assert_busy "$(resolve_call 2 "$known")"
assert_busy "$(rule_call)"
printf 'both methods reported busy at %s cs\n' "$(elapsed)"

if wait "$resolve_client"; then exit 1; fi
[ ! -s resolve-timeout.out ]
grep -q 'Request timed out' resolve-timeout.err
[ "$(( $(ticks) - resolve_start ))" -lt 200 ]
[ -e "/proc/$resolver" ]
[ -e "/proc/$resolver_init" ]
[ -e "/proc/$rules_uci" ]
[ -f slot-one ]
[ -f slot-two ]
if slot_free slot-one; then exit 1; fi
if slot_free slot-two; then exit 1; fi
assert_busy "$(rule_call)"
printf 'client timed out, both slots still held at %s cs, rpcd=%s\n' "$(elapsed)" "$rpcd_pid"

until namespace_gone "$resolver" "$resolver_init" "$resolver_ns" && slot_free slot-two; do
	[ "$(( $(ticks) - resolve_start ))" -lt 400 ]
	ucode -e 'sleep(20)'
done
resolver_finished=$(( $(ticks) - resolve_start ))
[ "$resolver_finished" -ge 285 ]
[ -e "/proc/$rules_reader" ]
[ -e "/proc/$rules_uci" ]
if slot_free slot-one; then exit 1; fi
rm silent
marker_created=0
resolve_call 2 "$known" >resolve-recovery.json
cmp resolve-baseline.json resolve-recovery.json
[ -e "/proc/$rules_reader" ]
[ -e "/proc/$rules_uci" ]
resolver_recovered=$(( $(ticks) - resolve_start ))
printf 'resolver namespace gone and slot two free at %s cs; PTR recovered at %s cs while rules still blocked\n' \
	"$resolver_finished" "$resolver_recovered"

if wait "$rules_client"; then exit 1; fi
[ ! -s rules-timeout.out ]
grep -q 'No response' rules-timeout.err
finished=$(cat rules-timeout.cs)
[ "$finished" -ge 480 ]
[ "$finished" -lt 620 ]
printf 'rules client returned No response at %s cs\n' "$finished"
namespace_gone "$rules_reader" "$rules_init" "$rules_ns"
[ ! -e "/proc/$rules_uci" ]
slot_free slot-one
[ "$rpcd_pid" = "$(pidof rpcd)" ]
printf 'rules namespace gone and slot one free at %s cs, same rpcd PID\n' "$(elapsed)"
flock -u 8
locked=0
exec 8<&-
[ "$(sha256sum /etc/config/firewall)" = "$checksum" ]
rule_call >rules-recovery.json
ucode ./rules-check.uc rules-direct.json rules-recovery.json
[ "$rpcd_pid" = "$(pidof rpcd)" ]
echo 'PASS both methods recovered with matching replies'
