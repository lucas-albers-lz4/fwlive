#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Only for the installed candidate on a disposable networkless 25.12.5 Q35 guest.
set -eu
[ "${1:-}" = --disposable-qemu ] && [ "$#" = 2 ] && [ "$(id -u)" = 0 ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
awk '
	$5 == "/mnt/fixture" { mounts++; readonly = index("," $6 ",", ",ro,") }
	END { exit !(mounts == 1 && readonly) }
' /proc/self/mountinfo || exit 2
case "$2" in
	/mnt/fixture/runtime.apk|--app-revisions) ;;
	*) exit 2 ;;
esac
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ] || exit 2
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
for interface in /sys/class/net/*; do [ ! -e "$interface/device" ] || exit 2; done

runtime=/usr/libexec/fwlive-poll-runtime
entry=/usr/libexec/rpcd/fwlive
pool=/var/run/fwlive-poll-admission
sentinel=/var/run/fwlive-adaptive-off
for path in "$sentinel" "$runtime/slot-one" "$runtime/slot-two"; do
	[ ! -e "$path" ] || exit 2
	[ ! -L "$path" ] || exit 2
done
[ -f "$runtime/guard" ] || exit 2
[ -x "$runtime/guard" ] || exit 2
[ ! -L "$runtime/guard" ] || exit 2
[ -f "$runtime/abi-1" ] || exit 2
[ ! -L "$runtime/abi-1" ] || exit 2
umask 077
work=$(mktemp -d /tmp/fwlive-active.XXXXXX)
stat_start() { awk '{ sub(/^.*\) /, ""); if (NF >= 20) print $20 }' "/proc/$1/stat" 2>/dev/null; }
ppid() { awk '{ sub(/^.*\) /, ""); if (NF >= 20) print $2 }' "/proc/$1/stat" 2>/dev/null; }
ticks() { awk '{ split($1,a,"."); printf "%.0f", a[1]*100+a[2] }' /proc/uptime; }
log_pid=$(pidof logd)
log_start=$(stat_start "$log_pid")
log_exe=$(readlink -f "$(command -v logd)")
log_state() {
	[ "$(pidof logd)" = "$log_pid" ] &&
	[ "$(readlink "/proc/$log_pid/exe")" = "$log_exe" ] &&
	awk -v start="$log_start" '$2 == "(logd)" && $22 == start { print $3 }' "/proc/$log_pid/stat"
}
resume() {
	[ -f "$work/paused" ] || return 0
	case "$(log_state)" in
		T) kill -CONT "$log_pid" || return 1 ;;
		S|R) ;;
		*) return 1 ;;
	esac
	rm "$work/paused"
}
sid=''
owned_sessions=''
clients=''
watchdog=''
sentinel_owned=0
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	resume || result=1
	if [ -n "$watchdog" ]; then wait "$watchdog" || result=1; fi
	for client in $clients; do wait "$client" || :; done
	for owned_session in $owned_sessions; do
		ubus call session destroy "{\"ubus_rpc_session\":\"$owned_session\"}" >/dev/null 2>&1 || :
	done
	if [ "$sentinel_owned" = 1 ]; then rm "$sentinel" || result=1; fi
	rm -r "$work" || result=1
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
(set -C; : >"$sentinel")
sentinel_owned=1
new_session() {
	local previous="$sid" created next
	created=$(ubus call session create '{"timeout":90}') || return 1
	next=$(printf '%s\n' "$created" | jsonfilter -e '@.ubus_rpc_session') || return 1
	case "$next" in ''|*[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
	[ "${#next}" = 32 ] && [ "$next" != "$previous" ] || return 1
	sid=$next
	owned_sessions="$owned_sessions $sid"
	ubus call session grant "{\"ubus_rpc_session\":\"$sid\",\"scope\":\"ubus\",\"objects\":[[\"fwlive\",\"poll\"],[\"log\",\"read\"]]}" >/dev/null || return 1
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","poll",{"addresses":["50"]}]}\n' "$sid" >"$work/request" || return 1
}
new_session
rpc() { uclient-fetch -T 8 -q -O "$1" --post-file="$work/request" http://127.0.0.1/ubus; }
healthy() {
	logger -t fw4 "DROP $1 IN=wan OUT= SRC=192.0.2.42 DST=198.51.100.42 PROTO=TCP SPT=12345 DPT=443"
	sleep 1
	rpc "$work/healthy"
	ucode -S -e '
		import { stdin } from "fs";
		let reply = json(stdin).result;
		let rows = reply?.[1]?.log ?? [];
		let matched = length(filter(rows, row => index(row.msg, ARGV[0]) >= 0));
		printf("Poll recovery status=%J error=%J rows=%d fixture=%d\n", reply?.[0], reply?.[1]?.error, length(rows), matched);
		assert(reply?.[0] == 0 && !reply[1].error && matched == 1);
	' "$1" <"$work/healthy"
}
identity() {
	ucode -S -e '
		import { stat } from "fs";
		const file = stat(ARGV[0]);
		if (file?.type != "file") exit(1);
		printf("%d:%d:%d", file.dev.major, file.dev.minor, file.inode);
	' "$1"
}
slot_ids() { identity "$pool/slot-one" && identity "$pool/slot-two"; }
slots_free() { ( flock -n -x 6 && flock -n -x 7 ) 6<"$pool/slot-one" 7<"$pool/slot-two"; }
apk_local() { apk --no-network --repositories-file /dev/null --allow-untrusted "$@"; }
installed() {
	local list
	list=$(apk_local list --installed "$1") || return 1
	printf '%s\n' "$list" | awk -v want="$1-$2" '$1 == want { found++ } END { exit !(found == 1 && NR == 1) }'
}
runtime_absent() {
	local list
	list=$(apk_local list --installed fwlive-poll-runtime) && [ -z "$list" ]
}
launch() {
	local started
	[ -n "$log_start" ] || return 1
	case "$(log_state)" in
		R|S) ;;
		*) return 1 ;;
	esac
	: >"$work/paused"
	(
		trap - EXIT
		for _ in 1 2 3 4 5 6 7; do
			[ -f "$work/paused" ] || exit 0
			sleep 1
		done
		if [ "$(log_state)" = T ]; then kill -CONT "$log_pid"; fi
	) </dev/null >/dev/null 2>&1 &
	watchdog=$!
	kill -STOP "$log_pid"
	started=$(ticks)
	until [ "$(log_state)" = T ]; do
		[ "$(( $(ticks) - started ))" -lt 50 ] || return 1
		ucode -e 'sleep(10)'
	done
	rpc "$work/one" &
	clients=$!
	rpc "$work/two" &
	clients="$clients $!"
}
pins() {
	local pid owner slot start
	for pid in $(pidof ucode || :); do
		[ "$(readlink "/proc/$pid/exe" 2>/dev/null)" = /usr/bin/ucode ] || continue
		tr '\000' '\n' <"/proc/$pid/cmdline" 2>/dev/null |
			awk -v script="$runtime/guarded-reply.uc" '
				NR==1 { name=($0=="ucode") }
				NR==2 { strict=($0=="-S") }
				NR==3 { file=($0==script) }
				NR==4 { lines=($0=="50") }
				END { exit !(NR==4 && name && strict && file && lines) }
			' || continue
		owner=$(ppid "$pid") || continue
		[ "$(ppid "$owner")" = "$rpcd_pid" ] || continue
		slot=$(identity "/proc/$pid/fd/6" 2>/dev/null) || continue
		case "$slot" in "$slot_one"|"$slot_two") ;; *) continue ;; esac
		start=$(stat_start "$pid") || continue
		[ -n "$start" ] || continue
		printf '%s %s %s\n' "$pid" "$start" "$slot"
	done | sort
}
prove_two_pins() {
	pinned=$(pins) || return 1
	printf '%s\n' "$pinned" |
		awk 'NF == 3 && !seen[$3]++ { n++ } END { exit !(NR == 2 && n == 2) }'
}
collectors_gone() {
	local pid start slot
	while read -r pid start slot; do
		[ -n "$slot" ] && [ "$(stat_start "$pid" || :)" != "$start" ] || return 1
	done <<EOF
$pinned
EOF
}
busy() {
	rpc "$work/busy"
	ucode -S -e '
		import { stdin } from "fs";
		let response = json(stdin);
		let reply = response.result;
		printf("Contending Poll status=%J transport=%J error=%J\n", reply?.[0], response.error?.code, reply?.[1]?.error);
		assert(reply?.[0] == 0 && reply[1].error == "poll_busy" && !length(reply[1].log));
	' <"$work/busy"
}
transition() {
	local action="$1" guard_before owner_before begun completed released outcome=complete
	guard_before=$(identity "$runtime/guard")
	rpcd_pid=$(pidof rpcd)
	rpcd_start=$(stat_start "$rpcd_pid")
	[ -n "$rpcd_start" ]
	launch
	begun=$(ticks)
	until prove_two_pins; do
		if [ "$(( $(ticks) - begun ))" -ge 200 ]; then
			echo "Two pinned native Poll collectors did not become ready for $action" >&2
			return 1
		fi
		ucode -e 'sleep(20)'
	done
	! slots_free || return 1
	case "$action" in
		replace)
			apk_local add --force-reinstall "$2"
			[ "$(identity "$runtime/guard")" != "$guard_before" ]
			;;
		purge)
			outcome=timeout
			apk_local del fwlive-poll-runtime
			runtime_absent
			[ ! -e "$runtime/guard" ]
			;;
		app-upgrade)
			installed luci-app-fwlive 0.1.61-r1603
			installed fwlive-poll-runtime 1-r1
			owner_before=$(identity "$entry")
			apk_local -X /mnt/fixture/newer/packages.adb add luci-app-fwlive=0.1.61-r1604
			installed luci-app-fwlive 0.1.61-r1604
			installed fwlive-poll-runtime 1-r2
			[ "$(identity "$entry")" != "$owner_before" ]
			[ "$(identity "$runtime/guard")" != "$guard_before" ]
			! grep -q '^fwlive-poll-runtime' /etc/apk/world || return 1
			;;
		app-downgrade)
			outcome=timeout
			installed luci-app-fwlive 0.1.61-r1604
			installed fwlive-poll-runtime 1-r2
			owner_before=$(identity "$entry")
			apk_local -X /mnt/fixture/fallback/packages.adb add luci-app-fwlive=0.1.61-r1603
			installed luci-app-fwlive 0.1.61-r1603
			runtime_absent
			[ "$(identity "$entry")" != "$owner_before" ]
			[ ! -e "$runtime/guard" ]
			;;
		*) return 1 ;;
	esac
	[ "$(slot_ids)" = "$identities" ]
	[ "$(pidof rpcd)" = "$rpcd_pid" ]
	[ "$(stat_start "$rpcd_pid")" = "$rpcd_start" ]
	[ "$(log_state)" = T ]
	[ "$(pins)" = "$pinned" ]
	case "$action" in app-*) new_session ;; esac
	busy
	[ "$(pins)" = "$pinned" ]
	completed=$(ticks)
	printf 'PASS %s retained both active native pins and both slot inodes; new Poll busy (%s cs)\n' \
		"$action" "$((completed - begun))"
	if [ "$outcome" = complete ]; then resume; fi
	until collectors_gone && slots_free; do
		if [ "$(( $(ticks) - begun ))" -ge 650 ]; then
			echo "Timed out waiting for original collectors and slot release after $action" >&2
			return 1
		fi
		ucode -e 'sleep(20)'
	done
	released=$(ticks)
	if [ "$outcome" = timeout ]; then
		[ "$(log_state)" = T ] || { echo "logd resumed before $action slot release" >&2; return 1; }
		[ "$((released - begun))" -lt 650 ]
		resume
	fi
	printf 'PASS %s old collectors and slots released (%s cs)\n' "$action" "$((released - begun))"
	for client in $clients; do
		client_status=0
		wait "$client" || client_status=$?
		printf 'old Poll client exit=%s\n' "$client_status"
	done
	clients=''
	ucode -S -e '
		import { readfile } from "fs";
		const outcome = shift(ARGV), action = shift(ARGV);
		for (let path in ARGV) {
			let response;
			try { response = json(readfile(path)); } catch (err) {}
			let reply = response?.result;
			if (index(action, "app-") == 0 && !reply) {
				printf("old Poll: HTTP transport outcome %J\n", response?.error?.code);
				continue;
			}
			assert(reply?.[0] == 0 && type(reply[1]?.log) == "array");
			if (outcome == "timeout") {
				assert(reply[1].error == "log_read_failed");
				print("old Poll: log_read_failed\n");
			} else {
				assert(!reply[1].error);
				print("old Poll: completed\n");
			}
		}
	' "$outcome" "$action" "$work/one" "$work/two"
	wait "$watchdog"
	watchdog=''
	[ "$(slot_ids)" = "$identities" ]
	healthy "FWLIVE_TRANSITION_$action"
	echo "PASS $action original native workers released slots and fresh Poll recovered"
}
healthy FWLIVE_TRANSITION_initial
identities=$(slot_ids)
slot_one=$(identity "$pool/slot-one")
slot_two=$(identity "$pool/slot-two")
[ "$slot_one" != "$slot_two" ]
slots_free
if [ "$2" = --app-revisions ]; then
	transition app-upgrade
	transition app-downgrade
else
	transition replace "$2"
	transition purge
fi
