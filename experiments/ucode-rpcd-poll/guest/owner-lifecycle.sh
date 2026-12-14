#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Installed-reply owner-loss check. Run from the staged bundle on a private Q35 guest.
set -eu
native_reply=0
case "$#:${1:-}:${2:-}" in
	1:--disposable-qemu:) expect_unguarded=0 ;;
	2:--disposable-qemu:--expect-unguarded) expect_unguarded=1 ;;
	2:--disposable-qemu:--native-reply) expect_unguarded=0; native_reply=1 ;;
	*) exit 1 ;;
esac
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
[ -z "$(uci changes rpcd)" ]

owner_script=/tmp/fw1502-owner/fwlive.sh
collector_script=/tmp/fw1502/guarded-reply.uc
[ -x "$owner_script" ]
[ -r "$collector_script" ]
[ "$(awk '$5 == "/usr/libexec/rpcd/fwlive" { n++ } END { print n+0 }' /proc/self/mountinfo)" = 1 ]
adaptive_state=/var/run/fwlive-state.json
for path in "$adaptive_state" "$adaptive_state.lock"; do
	[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
rpcd_exe=$(readlink -f "$(command -v rpcd)")
logd_exe=$(readlink -f "$(command -v logd)")
shell_exe=$(readlink -f /bin/sh)
ucode_exe=$(readlink -f /usr/bin/ucode)
if [ "$native_reply" = 1 ]; then
	source_name=read-log
	source_exe=/tmp/fw1502/read-log
else
	source_name=ubus
	source_exe=$(readlink -f /bin/ubus)
fi

umask 077
work=$(mktemp -d /tmp/fw1502-owner-lifecycle.XXXXXX)
cp -p /etc/config/rpcd "$work/original"
before=$(sha256sum /etc/config/rpcd /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json)
signatures=$(ubus -v list fwlive | sed '1d')
[ "$(printf '%s\n' "$signatures" | wc -l)" -eq 6 ]
restore_rpcd=0
log_pid=''
log_start=''
watchdog=''
client=''
chain_pinned=0
stop_issued=0
owns_adaptive=0

# /proc stat's comm can contain spaces; remove both leading fields first.
proc_fields() {
	entry=$(cat "/proc/$1/stat" 2>/dev/null) || return 1
	printf '%s\n' "${entry##*) }"
}
proc_start() { proc_fields "$1" | awk 'NF >= 20 { print $20 }'; }
proc_ppid() { proc_fields "$1" | awk 'NF >= 20 { print $2 }'; }
proc_state() { proc_fields "$1" | awk 'NF >= 20 { print $1 }'; }
same_pid() {
	[ -n "$2" ] && [ "$(proc_start "$1")" = "$2" ]
}
ticks() { awk '{printf "%.0f\n", $1 * 100}' /proc/uptime; }
any_worker_alive() {
	same_pid "$owner" "$owner_start" || same_pid "$collector" "$collector_start" ||
		same_pid "$leaf" "$leaf_start"
}
rpcd_stopped() {
	! same_pid "$daemon" "$daemon_start" && [ -z "$(pidof rpcd || :)" ]
}
wait_worker_exit() {
	wait_start=$(ticks)
	while any_worker_alive; do
		[ "$(( $(ticks) - wait_start ))" -lt "$1" ] || return 1
		ucode -e 'sleep(20)'
	done
}
signal_worker() {
	if ! same_pid "$1" "$2"; then return 0; fi
	rpcd_stopped || return 1
	[ "$(readlink "/proc/$1/exe" 2>/dev/null)" = "$3" ] || return 1
	same_pid "$1" "$2" || return 0
	kill "-$4" "$1" 2>/dev/null || ! same_pid "$1" "$2"
}
stop_workers() {
	[ "$chain_pinned" -eq 1 ] && [ "$stop_issued" -eq 1 ] && rpcd_stopped || return 1
	for signal in TERM KILL; do
		# Stop the owner first so it cannot act on a deliberately interrupted child.
		signal_worker "$owner" "$owner_start" "$shell_exe" "$signal" || :
		signal_worker "$collector" "$collector_start" "$ucode_exe" "$signal" || :
		signal_worker "$leaf" "$leaf_start" "$source_exe" "$signal" || :
		if wait_worker_exit 40; then return 0; fi
	done
	return 1
}

logd_state() {
	[ "$(pidof logd)" = "$log_pid" ] || return 1
	[ "$(readlink "/proc/$log_pid/exe" 2>/dev/null)" = "$logd_exe" ] || return 1
	same_pid "$log_pid" "$log_start" || return 1
	proc_state "$log_pid"
}
resume_logd() {
	[ -f "$work/paused" ] || return 0
	case "$(logd_state)" in
		T) kill -CONT "$log_pid" || return 1 ;;
		R|S|D) ;;
		*) return 1 ;;
	esac
	rm "$work/paused"
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	restored=0
	if [ "$chain_pinned" -eq 1 ] && [ "$stop_issued" -eq 1 ] &&
		rpcd_stopped && any_worker_alive; then
		stop_workers || restored=1
	fi
	resume_logd || restored=1
	if [ -n "$watchdog" ]; then wait "$watchdog" || restored=1; fi
	if [ -n "$client" ]; then wait "$client" || :; fi
	if [ "$chain_pinned" -eq 1 ]; then wait_worker_exit 600 || restored=1; fi
	if [ "$restore_rpcd" -eq 1 ]; then
		uci revert rpcd || restored=1
		cp -p "$work/original" /etc/config/rpcd || restored=1
		if ubus -t 1 list session 2>/dev/null | grep -qx session; then
			/etc/init.d/rpcd restart || restored=1
		else
			/etc/init.d/rpcd start || restored=1
		fi
		have_signatures=0
		for _ in 1 2 3 4 5; do
			if [ "$(ubus -t 1 -v list fwlive 2>/dev/null | sed '1d')" = "$signatures" ]; then
				have_signatures=1
				break
			fi
			sleep 1
		done
		[ "$have_signatures" = 1 ] || restored=1
	fi
	[ "$(sha256sum /etc/config/rpcd /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json)" = "$before" ] || restored=1
	if [ "$restored" -eq 0 ] && [ "$owns_adaptive" -eq 1 ]; then
		rm -f "$adaptive_state" "$adaptive_state.lock" || restored=1
	fi
	if [ "$restored" -eq 0 ]; then
		echo 'PASS restored rpcd config, ACL, firewall hashes and adaptive fixture state'
	else
		result=1
	fi
	if [ "$result" -eq 0 ]; then
		rm "$work/original" "$work/request" "$work/interrupted" "$work/interrupted.err"
		rmdir "$work"
	else
		printf 'Owner lifecycle evidence retained in %s\n' "$work" >&2
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

password=$(cat /proc/sys/kernel/random/uuid)
username="fw1502-owner-${password%%-*}"
hash=$(uhttpd -m "$password")
case "$hash" in '$'*) ;; *) exit 1 ;; esac
restore_rpcd=1
section=$(uci add rpcd login)
case "$section" in cfg*) ;; *) exit 1 ;; esac
uci set "rpcd.$section.username=$username"
uci set "rpcd.$section.password=$hash"
uci add_list "rpcd.$section.read=luci-base"
uci add_list "rpcd.$section.read=luci-app-fwlive"
uci add_list "rpcd.$section.read=luci-mod-status-logs"
uci commit rpcd
/etc/init.d/rpcd restart
sleep 1

prepare_request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' \
		"$1" "$2" "$3" "$4" >"$work/request"
}
fetch() {
	uclient-fetch -T 5 -q -O - --header='Content-Type: application/json' \
		--post-file="$work/request" http://127.0.0.1/ubus
}
login() {
	prepare_request 00000000000000000000000000000000 session login \
		"{\"username\":\"$username\",\"password\":\"$password\"}" || return 1
	login_reply=$(fetch) || return 1
	session=$(printf '%s' "$login_reply" | jsonfilter -e '@.result[1].ubus_rpc_session') || return 1
	case "$session" in *[!0-9a-f]*) return 1 ;; esac
	[ "${#session}" -eq 32 ] || return 1
	[ "$session" != 00000000000000000000000000000000 ] || return 1
	printf '%s\n' "$session"
}
sample() {
	logger -t fw4 "$2: DROP IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.10 PROTO=TCP"
	prepare_request "$1" fwlive poll '{"addresses":["50"]}'
	response=$(fetch)
	printf '%s' "$response" | ucode -S -e '
		import { stdin } from "fs";
		const result = json(stdin)?.result;
		assert(result?.[0] == 0 && type(result?.[1]?.log) == "array" && !result[1].error);
		assert(filter(result[1].log, (row) => index(row.msg, ARGV[0]) >= 0)[0]);
	' "$2"
}
sid=$(login)
owns_adaptive=1
sample "$sid" "FWLIVE_OWNER_BEFORE_${section}"

daemon=$(pidof rpcd)
case "$daemon" in ''|*[!0-9]*|0|1) exit 1 ;; esac
[ "$(readlink "/proc/$daemon/exe")" = "$rpcd_exe" ]
daemon_start=$(proc_start "$daemon")
[ -n "$daemon_start" ]
log_pid=$(pidof logd)
case "$log_pid" in ''|*[!0-9]*|0|1) exit 1 ;; esac
log_start=$(proc_start "$log_pid")
case "$(logd_state)" in R|S) ;; *) exit 1 ;; esac

# Retry the pinned resume independently if the initiating connection is interrupted.
: >"$work/paused"
(
	trap - EXIT
	trap '' HUP INT TERM
	for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
		sleep 1
		[ -f "$work/paused" ] || exit 0
	done
	if [ "$(logd_state)" = T ] && [ -f "$work/paused" ]; then
		kill -CONT "$log_pid"
	fi
) </dev/null >/dev/null 2>&1 &
watchdog=$!
case "$(logd_state)" in R|S) ;; *) exit 1 ;; esac
kill -STOP "$log_pid"
pause_started=$(ticks)
until [ "$(logd_state)" = T ]; do
	[ "$(( $(ticks) - pause_started ))" -lt 100 ]
	ucode -e 'sleep(20)'
done
ubus list log | grep -qx log
if [ "$native_reply" = 1 ]; then
	timeout_begin=$(ticks)
	source_status=0
	"$source_exe" 50 >"$work/source-timeout" || source_status=$?
	timeout_elapsed=$(( $(ticks) - timeout_begin ))
	# Pinned libubus UBUS_STATUS_TIMEOUT. The paused logd cannot produce data.
	[ "$source_status" -eq 7 ]
	[ ! -s "$work/source-timeout" ]
	[ "$timeout_elapsed" -ge 480 ]
	[ "$timeout_elapsed" -lt 650 ]
	[ "$(logd_state)" = T ]
	rm "$work/source-timeout"
	printf 'PASS native source returned timeout without stdout at %s cs\n' "$timeout_elapsed"
fi

cmdline() { tr '\000' '\n' <"/proc/$1/cmdline" 2>/dev/null; }

source_matches() {
	if [ "$native_reply" = 1 ]; then
		cmdline "$1" | awk '
			NR==1 { program=($0=="read-log") }
			NR==2 { lines=($0=="50") }
			END { exit !(program && lines && NR==2) }
		'
		return $?
	fi
	cmdline "$1" | awk '
		NR==1 { first=($0=="ubus") }
		NR==2 { flag=($0=="-t") }
		NR==3 { timeout=($0=="5") }
		NR==4 { call=($0=="call") }
		NR==5 { object=($0=="log") }
		NR==6 { method=($0=="read") }
		NR==7 { gsub(/[[:space:]]/, ""); args=($0=="{\"lines\":50,\"stream\":false}") }
		END { exit !(first && flag && timeout && call && object && method && args && NR==7) }
	'
}

collector_matches() {
	[ "$(readlink "/proc/$collector/exe" 2>/dev/null)" = "$ucode_exe" ] || return 1
	cmdline "$collector" | awk -v script="$collector_script" '
		NR==1 { binary=($0=="ucode") }
		NR==2 { strict=($0=="-S") }
		NR==3 { path=($0==script) }
		NR==4 { lines=($0=="50") }
		END { exit !(binary && strict && path && lines && NR==4) }
	' || return 1
}

# Locate the fixed source call first and walk backwards only through its parents.
find_chain() {
	for leaf in $(pidof "$source_name" || :); do
		[ "$(readlink "/proc/$leaf/exe" 2>/dev/null)" = "$source_exe" ] || continue
		source_matches "$leaf" || continue
		parent=$(proc_ppid "$leaf")
		case "$parent" in ''|*[!0-9]*|0|1) continue ;; esac
		collector=''
		collector_start=''
		if [ "$native_reply" = 1 ]; then
			owner=$parent
		else
			collector=$parent
			collector_matches || continue
			collector_start=$(proc_start "$collector")
			[ -n "$collector_start" ] || continue
			owner=$(proc_ppid "$collector")
		fi
		case "$owner" in ''|*[!0-9]*|0|1) continue ;; esac
		[ "$(readlink "/proc/$owner/exe" 2>/dev/null)" = "$shell_exe" ] || continue
		cmdline "$owner" | awk -v script="$owner_script" '
			NR==2 { path=($0==script) }
			NR==3 { call=($0=="call") }
			NR==4 { poll=($0=="poll") }
			END { exit !(path && call && poll && NR==4) }
		' || continue
		[ "$(proc_ppid "$owner")" = "$daemon" ] || continue
		same_pid "$daemon" "$daemon_start" || continue
		leaf_start=$(proc_start "$leaf")
		owner_start=$(proc_start "$owner")
		if [ -n "$leaf_start" ] && [ -n "$owner_start" ]; then
			return 0
		fi
	done
	return 1
}

prepare_request "$sid" fwlive poll '{"addresses":["50"]}'
launch=$(ticks)
fetch >"$work/interrupted" 2>"$work/interrupted.err" &
client=$!
until find_chain; do
	[ "$(( $(ticks) - launch ))" -lt 100 ]
	ucode -e 'sleep(20)'
done
same_pid "$leaf" "$leaf_start"
same_pid "$owner" "$owner_start"
if [ "$native_reply" = 1 ]; then
	[ "$(proc_ppid "$leaf")" = "$owner" ]
else
	same_pid "$collector" "$collector_start"
	[ "$(proc_ppid "$leaf")" = "$collector" ]
	[ "$(proc_ppid "$collector")" = "$owner" ]
fi
[ "$(proc_ppid "$owner")" = "$daemon" ]
same_pid "$daemon" "$daemon_start"
[ "$(logd_state)" = T ]
chain_pinned=1
if [ "$native_reply" = 1 ]; then
	printf 'PASS live PPID chain rpcd=%s@%s owner=%s@%s read-log=%s@%s\n' \
		"$daemon" "$daemon_start" "$owner" "$owner_start" "$leaf" "$leaf_start"
else
	printf 'PASS live PPID chain rpcd=%s@%s owner=%s@%s collector=%s@%s ubus=%s@%s\n' \
		"$daemon" "$daemon_start" "$owner" "$owner_start" "$collector" "$collector_start" "$leaf" "$leaf_start"
fi
stop=$(ticks)
[ "$(( stop - launch ))" -lt 100 ]
stop_issued=1
/etc/init.d/rpcd stop
until rpcd_stopped; do
	[ "$(( $(ticks) - stop ))" -lt 200 ]
	ucode -e 'sleep(20)'
done
if [ "$expect_unguarded" -eq 1 ]; then
	daemon_gone=$(ticks)
	while :; do
		rpcd_stopped
		[ "$(logd_state)" = T ]
		for pinned in "$owner:$owner_start" "$collector:$collector_start" "$leaf:$leaf_start"; do
			pid=${pinned%%:*}
			same_pid "$pid" "${pinned#*:}"
			case "$(proc_state "$pid")" in R|S|D) ;; *) exit 1 ;; esac
		done
		[ "$(proc_ppid "$collector")" = "$owner" ]
		[ "$(proc_ppid "$leaf")" = "$collector" ]
		observed=$(ticks)
		if [ "$((observed - daemon_gone))" -ge 200 ]; then break; fi
		ucode -e 'sleep(20)'
	done
	printf 'PASS unguarded control: all three pinned workers remained live for %s cs after observing rpcd exit, original logd still paused\n' \
		"$((observed - daemon_gone))"
	stop_workers
	echo 'PASS pinned unguarded workers gone before resuming original logd'
else
	while any_worker_alive; do
		if [ "$(( $(ticks) - stop ))" -ge 200 ]; then
			printf 'Old worker chain remained after rpcd stop: owner=%s source=%s\n' \
				"$(proc_state "$owner")" "$(proc_state "$leaf")" >&2
			exit 1
		fi
		ucode -e 'sleep(20)'
	done
	gone=$(ticks)
	[ "$(( gone - stop ))" -lt 200 ]
	[ "$(logd_state)" = T ]
	printf 'PASS old rpcd and worker tree gone by %s cs after rpcd stop, %s cs after request, original logd still paused\n' \
		"$((gone - stop))" "$((gone - launch))"
fi

resume_logd
wait "$watchdog"
watchdog=''
if wait "$client"; then
	if ucode -S -e '
		import { stdin } from "fs";
		let reply;
		try { reply = json(stdin); } catch (e) { exit(1); }
		const result = reply?.result;
		exit(result?.[0] == 0 && type(result?.[1]?.log) == "array" && !result[1].error ? 0 : 1);
	' <"$work/interrupted"; then
		echo 'Interrupted client unexpectedly received a successful poll' >&2
		exit 1
	fi
fi
client=''
/etc/init.d/rpcd start
sleep 1
new_daemon=$(pidof rpcd)
case "$new_daemon" in ''|*[!0-9]*|0|1) exit 1 ;; esac
[ "$(readlink "/proc/$new_daemon/exe")" = "$rpcd_exe" ]
! same_pid "$daemon" "$daemon_start" || exit 1
[ "$(ubus -v list fwlive | sed '1d')" = "$signatures" ]
case "$(logd_state)" in R|S|D) ;; *) exit 1 ;; esac
new_sid=$(login)
[ "$new_sid" != "$sid" ]
sample "$new_sid" "FWLIVE_OWNER_RECOVERY_${section}"
printf 'PASS fresh stock session recovered through rpcd PID %s after resuming original logd\n' "$new_daemon"
