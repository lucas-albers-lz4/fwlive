#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run only on a disposable networkless Q35 overlay with the legacy IPK installed.
set -eu
[ "$#" -eq 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /tmp/fw1502 ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
release=$(sed -n "s/^DISTRIB_RELEASE='\(.*\)'$/\1/p" /etc/openwrt_release)
case "$release" in
	23.05.5) owner_sha=d7b5ed2bf478524bacf3b879626e514285988d2a4fcffd9d7f60aa7d6ba51023 ;;
	24.10.8) owner_sha=0d300f46f6b197affac2bb65bdca984135dc8dd2e52a0927624b1623e85370f3 ;;
	*) exit 1 ;;
esac
owner=/usr/libexec/rpcd/fwlive
legacy=/usr/libexec/fwlive-poll-legacy.uc
acl=/usr/share/rpcd/acl.d/luci-app-fwlive.json
system_acl=/usr/share/rpcd/acl.d/luci-mod-status.json
sentinel=/var/run/fwlive-adaptive-off
state=/var/run/fwlive-state.json
printf '%s  %s\n' "$owner_sha" "$owner" \
	5b027e9eb6241cbcc94db9e14d6b27359ed2a03786cfe430cf8579f2dfcca864 "$legacy" \
	6bfcb9ae2a9927969a11cd7fcf59e24ed92c44615d043cc61843402a7fd23d49 "$acl" | sha256sum -c -
rpcd_pending=$(uci changes rpcd)
system_pending=$(uci changes system)
[ -z "$rpcd_pending" ]
[ -z "$system_pending" ]
[ "$(awk -v p="$legacy" '$5==p { n++ } END { print n+0 }' /proc/self/mountinfo)" = 0 ]
for file in "$sentinel" "$state" "$state.lock"; do
	[ ! -e "$file" ] && [ ! -L "$file" ] || exit 1
done
umask 077
work=$(mktemp -d /tmp/fw1502-legacy.XXXXXX)
cp -p /etc/config/rpcd /etc/config/system "$work/"
hashes() { sha256sum "$owner" "$legacy" "$acl" "$system_acl" /etc/config/rpcd /etc/config/system; }
signatures() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
identity() {
	ucode -S -e '
		import { stat } from "fs";
		const info = stat(ARGV[0]);
		assert(info?.type == "file");
		printf("%d:%d:%d", info.dev.major, info.dev.minor, info.inode);
	' "$1"
}
pid_start() { awk -v name="($2)" '$2==name { print $22 }' "/proc/$1/stat"; }
ticks() { awk '{ printf "%d", $1*100 }' /proc/uptime; }
prior=$(hashes)
original_methods=$(signatures)
[ "$(printf '%s\n' "$original_methods" | wc -l)" -eq 6 ]
mount_id=''
sentinel_owned=0
log_pid=''
log_start=''
watchdog=''
log_state() {
	[ "$(pidof logd)" = "$log_pid" ] &&
		awk -v s="$log_start" '$2=="(logd)" && $22==s { print $3 }' "/proc/$log_pid/stat"
}
resume() {
	[ -e "$work/paused" ] || return 0
	case "$(log_state)" in
		T) kill -CONT "$log_pid" || return 1 ;;
		R|S) ;;
		*) return 1 ;;
	esac
	rm "$work/paused"
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	resume || result=1
	if [ -n "$watchdog" ]; then wait "$watchdog" || result=1; fi
	if [ -n "$mount_id" ]; then
		[ "$(identity "$legacy")" = "$mount_id" ] && umount "$legacy" || result=1
	fi
	uci revert rpcd && uci revert system || result=1
	cp -p "$work/rpcd" "$work/system" /etc/config/ || result=1
	if [ "$sentinel_owned" = 1 ]; then rm "$sentinel" || result=1; fi
	/etc/init.d/rpcd restart || result=1
	sleep 2
	[ "$(hashes)" = "$prior" ] && [ "$(signatures)" = "$original_methods" ] || result=1
	[ ! -e "$state" ] && [ ! -e "$state.lock" ] || result=1
	if [ "$result" = 0 ]; then
		rm -r "$work"
		echo 'PASS restored original installed source, ACL and configurations'
	else
		echo "Fixture failed with status $result. Discard this guest." >&2
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
(set -C; : >"$sentinel")
sentinel_owned=1
if [ "$release" = 24.10.8 ]; then
	uci set "system.@system[0].log_file=$work/absent.log"
	uci commit system
fi
password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
section=$(uci add rpcd login)
uci set "rpcd.$section.username=fw1502-legacy"
uci set "rpcd.$section.password=$hash"
uci add_list "rpcd.$section.read=luci-base"
uci add_list "rpcd.$section.read=luci-app-fwlive"
uci add_list "rpcd.$section.read=luci-mod-status-logs"
uci commit rpcd
/etc/init.d/rpcd restart
sleep 2
request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$@" >"$work/request"
}
fetch() { uclient-fetch -T 9 -q -O - --post-file="$work/request" http://127.0.0.1/ubus; }
request 00000000000000000000000000000000 session login "{\"username\":\"fw1502-legacy\",\"password\":\"$password\"}"
sid=$(fetch | jsonfilter -e '@.result[1].ubus_rpc_session')
case "$sid" in *[!0-9a-f]*|'') exit 1 ;; esac
[ "${#sid}" -eq 32 ]
echo "PASS authorized HTTP login"
request "$sid" log read '{"lines":1,"stream":false}'
[ "$(fetch | jsonfilter -e '@.error.code')" = -32002 ]
request "$sid" fwlive poll '{"addresses":["50"]}'
sample() {
	marker=$1
	logger -t fw1502-legacy "$marker IN=wan OUT= SRC=192.0.2.34 DST=198.51.100.34 PROTO=TCP"
	for _ in 1 2 3; do
		if fetch >"$work/sample" && ucode -S -e '
			import { stdin } from "fs";
			const response = json(stdin).result;
			assert(response[0] === 0 && !response[1].error && length(filter(response[1].log, row => index(row.msg, ARGV[0]) >= 0)) == 1);
		' "$marker" <"$work/sample" 2>/dev/null; then return 0; fi
		sleep 1
	done
	echo "Expected known event $marker" >&2
	return 1
}
sample FWLIVE1502_LEGACY_BASELINE
planned_id=$(identity "$PWD/overlay-legacy.uc")
mount -o bind "$PWD/overlay-legacy.uc" "$legacy"
mount_id=$planned_id
[ "$(identity "$legacy")" = "$mount_id" ]
sample FWLIVE1502_LEGACY_COLLECTOR
log_pid=$(pidof logd)
log_start=$(pid_start "$log_pid" logd)
rpcd_pid=$(pidof rpcd)
rpcd_start=$(pid_start "$rpcd_pid" rpcd)
[ -n "$rpcd_start" ] && [ -n "$log_start" ] || exit 1
: >"$work/paused"
(
	for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
		[ -e "$work/paused" ] || exit 0
		sleep 1
	done
	if [ "$(log_state)" = T ]; then kill -CONT "$log_pid"; fi
) &
watchdog=$!
kill -STOP "$log_pid"
[ "$(log_state)" = T ]
start=$(ticks)
fetch >"$work/timeout"
elapsed=$(( $(ticks) - start ))
ucode -S -e '
	import { stdin } from "fs";
	const response = json(stdin).result;
	assert(response[0] === 0 && response[1].error == "log_read_failed" && length(response[1].log) == 0);
' <"$work/timeout"
[ "$elapsed" -ge 470 ] && [ "$elapsed" -lt 650 ] || exit 1
[ "$(log_state)" = T ]
[ "$(pid_start "$rpcd_pid" rpcd)" = "$rpcd_start" ]
printf 'PASS %s authorized legacy source returned typed failure at %s cs\n' "$release" "$elapsed"
resume
wait "$watchdog"
watchdog=''
sample FWLIVE1502_LEGACY_RECOVERY
[ "$(pid_start "$rpcd_pid" rpcd)" = "$rpcd_start" ]
[ "$(pid_start "$log_pid" logd)" = "$log_start" ]
echo 'PASS same authorized HTTP session recovered with original rpcd and logd'
