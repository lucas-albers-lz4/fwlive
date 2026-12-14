#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Installed poll admission comparison. Run from a private, disposable Q35 guest.
set -eu
case "$#:${1:-}:${2:-}:${3:-}" in
	2:--disposable-qemu:dedicated:) pool=/tmp/fw1502-owner ;;
	2:--disposable-qemu:shared:) pool=/tmp/fw1504 ;;
	2:--disposable-qemu:packaged-dedicated:|3:--disposable-qemu:packaged-dedicated:--upgrade-lab-apk|3:--disposable-qemu:packaged-dedicated:--downgrade-lab-apk)
		pool=/usr/libexec/fwlive-poll-lab ;;
	*) exit 1 ;;
esac
mode=$2
transition=${3:-}
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
pending=$(uci changes rpcd)
[ -z "$pending" ]

if [ -n "$transition" ]; then
	for iface in /sys/class/net/*; do
		[ ! -e "$iface/device" ] || exit 1
	done
	awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
	case "$transition" in
		--upgrade-lab-apk) installed_release=1503; next_release=1504 ;;
		--downgrade-lab-apk) installed_release=1504; next_release=1503 ;;
	esac
	package=luci-app-fwlive
	next_apk="/mnt/fixture/$package-0.1.61-r$next_release.apk"
	[ -f "$next_apk" ]
	[ ! -L "$next_apk" ]
	package_is_installed() {
		local inventory
		inventory=$(apk --no-network --repositories-file /dev/null list --installed "$package") || return 1
		printf '%s\n' "$inventory" | grep -q "^$package-0[.]1[.]61-r$1 "
	}
	package_is_installed "$installed_release"
fi

owner_script=/tmp/fw1502-owner/fwlive.sh
collector_script=/tmp/fw1502/guarded-reply.uc
mount_count=1
if [ "$mode" = packaged-dedicated ]; then
	owner_script=$pool/fwlive.sh
	collector_script=$pool/guarded-reply.uc
	mount_count=0
fi
[ -x "$owner_script" ]
[ -r "$collector_script" ]
[ "$(awk '$5 == "/usr/libexec/rpcd/fwlive" { n++ } END { print n+0 }' /proc/self/mountinfo)" = "$mount_count" ]
[ -d "$pool" ] && [ ! -L "$pool" ] || exit 1
adaptive_state=/var/run/fwlive-state.json
adaptive_lock=$adaptive_state.lock
for path in "$adaptive_state" "$adaptive_lock"; do
	[ ! -L "$path" ] || exit 1
	[ ! -e "$path" ] || [ -f "$path" ] || exit 1
done
rpcd_exe=$(readlink -f "$(command -v rpcd)")
logd_exe=$(readlink -f "$(command -v logd)")
shell_exe=$(readlink -f /bin/sh)
ucode_exe=$(readlink -f /usr/bin/ucode)
ubus_exe=$(readlink -f /bin/ubus)

umask 077
work=$(mktemp -d /tmp/fw1502-admission.XXXXXX)
cp -p /etc/config/rpcd "$work/original"
before=$(sha256sum /etc/config/rpcd /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json)
signatures=$(ubus -v list fwlive | sed '1d')
[ "$(printf '%s\n' "$signatures" | wc -l)" -eq 6 ]
restore_rpcd=0
log_pid=''
log_start=''
watchdog=''
client_one=''
client_two=''
trees_pinned=0
owns_adaptive=0

if [ -f "$adaptive_state" ]; then cp -p "$adaptive_state" "$work/adaptive.original"; fi
if [ -f "$adaptive_lock" ]; then lock_inode=$(ls -i "$adaptive_lock"); else lock_inode=''; fi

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
ref_live() { same_pid "${1%%:*}" "${1#*:}"; }
any_worker_alive() {
	for ref in "$owner_one" "$collector_one" "$leaf_one" "$owner_two" "$collector_two" "$leaf_two"; do
		if ref_live "$ref"; then return 0; fi
	done
	return 1
}
ticks() { awk '{printf "%.0f\n", $1 * 100}' /proc/uptime; }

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
	resume_logd || restored=1
	if [ -n "$watchdog" ]; then wait "$watchdog" || restored=1; fi
	if [ -n "$client_one" ]; then wait "$client_one" || :; fi
	if [ -n "$client_two" ]; then wait "$client_two" || :; fi
	if [ "$trees_pinned" -eq 1 ]; then
		wait_start=$(ticks)
		while any_worker_alive; do
			if [ "$(( $(ticks) - wait_start ))" -ge 600 ]; then
				restored=1
				break
			fi
			sleep 1
		done
	fi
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
		if [ -f "$work/adaptive.original" ]; then
			cp -p "$work/adaptive.original" "$adaptive_state" || restored=1
			cmp -s "$work/adaptive.original" "$adaptive_state" || restored=1
		else
			rm -f "$adaptive_state" || restored=1
		fi
		if [ -n "$lock_inode" ]; then
			[ "$(ls -i "$adaptive_lock")" = "$lock_inode" ] || restored=1
		else
			rm -f "$adaptive_lock" || restored=1
		fi
	fi
	if [ "$restored" -eq 0 ]; then
		echo 'PASS restored rpcd config, ACL, firewall hashes and adaptive fixture state'
	else
		result=1
	fi
	if [ "$result" -eq 0 ]; then
		rm -f "$work/original" "$work/request" "$work/poll.request" "$work/adaptive.original" \
			"$work/interrupted-one" "$work/interrupted-two" "$work/rules" "$work/resolve" \
			"$work/rules.idle" "$work/resolve.idle" "$work/peer-one" "$work/peer-two"
		rmdir "$work"
	else
		printf 'Poll admission evidence retained in %s\n' "$work" >&2
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

password=$(cat /proc/sys/kernel/random/uuid)
username="fw1502-admission-${password%%-*}"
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
app_user="$username-app"
app_section=$(uci add rpcd login)
case "$app_section" in cfg*) ;; *) exit 1 ;; esac
uci set "rpcd.$app_section.username=$app_user"
uci set "rpcd.$app_section.password=$hash"
uci add_list "rpcd.$app_section.read=luci-base"
uci add_list "rpcd.$app_section.read=luci-app-fwlive"
uci commit rpcd
/etc/init.d/rpcd restart
sleep 1

prepare_request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' \
		"$1" "$2" "$3" "$4" >"$work/request"
}
fetch() {
	uclient-fetch -T 5 -q -O - --header='Content-Type: application/json' \
		--post-file="${1:-$work/request}" http://127.0.0.1/ubus
}
login() {
	prepare_request 00000000000000000000000000000000 session login \
		"{\"username\":\"${1:-$username}\",\"password\":\"$password\"}" || return 1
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

peer_rules() { ubus -t 2 call fw1500shared rules '{}'; }
peer_resolve() { ubus -t 2 call fw1500shared resolve '{"addresses":["127.0.0.1","::1"]}'; }
peer_check() {
	peer_rules >"$work/rules"
	peer_resolve >"$work/resolve"
	ucode -S -e '
		import { readfile } from "fs";
		const rules = json(readfile(ARGV[0]));
		const ptr = json(readfile(ARGV[1]));
		assert(!rules.error && type(rules.rules) == "object" && length(keys(rules.rules)) > 0);
		assert(type(rules.targets) == "object" && length(keys(rules.targets)) > 0);
		for (let key in ["127.0.0.1", "::1"])
			assert(match(ptr?.names?.[key] ?? "", /^localhost([.]lan)?$/));
	' "$work/rules" "$work/resolve"
}
assert_poll_error() {
	ucode -S -e '
		import { stdin } from "fs";
		const reply = json(stdin)?.result;
		assert(reply?.[0] == 0 && type(reply[1]) == "object" && length(keys(reply[1])) == 2);
		assert(type(reply[1].log) == "array" && length(reply[1].log) == 0);
		assert(reply[1].error == ARGV[0]);
	' "$1"
}
assert_peer_busy() {
	ucode -S -e '
		import { stdin } from "fs";
		const reply = json(stdin);
		assert(type(reply) == "object" && length(keys(reply)) == 1 && reply.busy === true);
	'
}
state_identity() {
	for path in "$adaptive_state" "$adaptive_lock"; do
		if [ -f "$path" ] && [ ! -L "$path" ]; then
			ls -i "$path" && sha256sum "$path" || return 1
		elif [ ! -e "$path" ] && [ ! -L "$path" ]; then
			printf 'absent %s\n' "$path"
		else
			return 1
		fi
	done
}

slot_free() { ( exec 9<"$1"; flock -n 9 ); }

both_rules_waiting() {
	local child init reader count=0
	for child in $(pidof uci || :); do
		init=$(proc_ppid "$child") || continue
		reader=$(proc_ppid "$init") || continue
		[ "$(readlink "/proc/$reader/exe" 2>/dev/null)" = /tmp/fw1504/reader-rules ] || continue
		[ "$(readlink "/proc/$init/exe" 2>/dev/null)" = "$ucode_exe" ] || continue
		count=$((count + 1))
	done
	[ "$count" -eq 2 ] && ! slot_free /tmp/fw1504/slot-one && ! slot_free /tmp/fw1504/slot-two
}

check_peer_first() (
	# Existing #1560 rules workers both wait on the unchanged firewall file.
	# The held config descriptor is closed in each calling process.
	local before peer_one='' peer_two='' launch response state
	before=$(sha256sum /etc/config/firewall)
	exec 8</etc/config/firewall
	flock -n -x 8
	# shellcheck disable=SC2329 # Called by the subshell EXIT trap.
	cleanup_peers() {
		flock -u 8 || :
		if [ -n "$peer_one" ]; then wait "$peer_one" || :; fi
		if [ -n "$peer_two" ]; then wait "$peer_two" || :; fi
	}
	trap cleanup_peers EXIT
	ubus -t 7 call fw1500shared rules '{}' 8<&- >"$work/peer-one" &
	peer_one=$!
	ubus -t 7 call fw1500shared rules '{}' 8<&- >"$work/peer-two" &
	peer_two=$!
	launch=$(ticks)
	until both_rules_waiting; do
		[ "$(( $(ticks) - launch ))" -lt 100 ]
		ucode -e 'sleep(20)'
	done
	if [ "$mode" = shared ]; then
		state=$(state_identity)
		prepare_request "$sid" fwlive poll '{"addresses":["50"]}'
		response=$(fetch)
		printf '%s' "$response" | assert_poll_error poll_busy
		[ "$(state_identity)" = "$state" ]
	else
		sample "$sid" "FWLIVE_ADMISSION_PEERS_${section}"
	fi
	both_rules_waiting
	flock -u 8
	wait "$peer_one"
	peer_one=''
	wait "$peer_two"
	peer_two=''
	cmp -s "$work/peer-one" "$work/rules.idle"
	cmp -s "$work/peer-two" "$work/rules.idle"
	slot_free /tmp/fw1504/slot-one
	slot_free /tmp/fw1504/slot-two
	[ "$(sha256sum /etc/config/firewall)" = "$before" ]
	printf 'PASS %s installed poll policy with both peer slots held by real rules workers\n' "$mode"
)

sid=$(login)
app_sid=$(login "$app_user")
[ "$sid" != "$app_sid" ]
owns_adaptive=1
sample "$sid" "FWLIVE_ADMISSION_BEFORE_${section}"
prepare_request "$app_sid" fwlive poll '{"addresses":["50"]}'
response=$(fetch)
printf '%s' "$response" | assert_poll_error poll_access_denied
if [ "$mode" = packaged-dedicated ]; then
	slot_free "$pool/slot-one"
	slot_free "$pool/slot-two"
	echo 'PASS initial stock session, app-only denial and both installed slots free'
else
	peer_check
	cp "$work/rules" "$work/rules.idle"
	cp "$work/resolve" "$work/resolve.idle"
	check_peer_first
	echo 'PASS initial stock session, app-only denial and idle peer methods'
fi
saturation_state=$(state_identity)

daemon=$(pidof rpcd)
case "$daemon" in ''|*[!0-9]*|0|1) exit 1 ;; esac
[ "$(readlink "/proc/$daemon/exe")" = "$rpcd_exe" ]
daemon_start=$(proc_start "$daemon")
[ -n "$daemon_start" ]
log_pid=$(pidof logd)
case "$log_pid" in ''|*[!0-9]*|0|1) exit 1 ;; esac
log_start=$(proc_start "$log_pid")
case "$(logd_state)" in R|S) ;; *) exit 1 ;; esac

pause_logd() {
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
}

cmdline() { tr '\000' '\n' <"/proc/$1/cmdline" 2>/dev/null; }

# Locate the fixed source call first and walk backwards only through its parents.
find_chains() {
	for leaf in $(pidof ubus || :); do
		[ "$(readlink "/proc/$leaf/exe" 2>/dev/null)" = "$ubus_exe" ] || continue
		cmdline "$leaf" | awk '
			NR==1 { first=($0=="ubus") }
			NR==2 { flag=($0=="-t") }
			NR==3 { timeout=($0=="5") }
			NR==4 { call=($0=="call") }
			NR==5 { object=($0=="log") }
			NR==6 { method=($0=="read") }
			NR==7 { gsub(/[[:space:]]/, ""); args=($0=="{\"lines\":50,\"stream\":false}") }
			END { exit !(first && flag && timeout && call && object && method && args && NR==7) }
		' || continue
		collector=$(proc_ppid "$leaf")
		case "$collector" in ''|*[!0-9]*|0|1) continue ;; esac
		[ "$(readlink "/proc/$collector/exe" 2>/dev/null)" = "$ucode_exe" ] || continue
		cmdline "$collector" | awk -v script="$collector_script" '
			NR==1 { binary=($0=="ucode") }
			NR==2 { strict=($0=="-S") }
			NR==3 { path=($0==script) }
			NR==4 { lines=($0=="50") }
			END { exit !(binary && strict && path && lines && NR==4) }
		' || continue
		owner=$(proc_ppid "$collector")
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
		collector_start=$(proc_start "$collector")
		owner_start=$(proc_start "$owner")
		if [ -n "$leaf_start" ] && [ -n "$collector_start" ] && [ -n "$owner_start" ]; then
			printf '%s:%s %s:%s %s:%s\n' "$owner" "$owner_start" "$collector" "$collector_start" "$leaf" "$leaf_start"
		fi
	done
}

pin_chains() {
	# find_chains emits only PID and kernel start-time tuples.
	# shellcheck disable=SC2086
	set -- $1
	[ "$#" -eq 6 ] || return 1
	owner_one=$1 collector_one=$2 leaf_one=$3 owner_two=$4 collector_two=$5 leaf_two=$6
	[ "${owner_one%%:*}" != "${owner_two%%:*}" ] &&
		[ "${collector_one%%:*}" != "${collector_two%%:*}" ] &&
		[ "${leaf_one%%:*}" != "${leaf_two%%:*}" ]
}
chain_alive() {
	ref_live "$1" && ref_live "$2" && ref_live "$3" &&
		[ "$(proc_ppid "${1%%:*}")" = "$daemon" ] &&
		[ "$(proc_ppid "${2%%:*}")" = "${1%%:*}" ] &&
		[ "$(proc_ppid "${3%%:*}")" = "${2%%:*}" ]
}
owner_slot() {
	found=''
	for fd in "/proc/${1%%:*}"/fd/*; do
		slot=$(readlink "$fd" 2>/dev/null || :)
		case "$slot" in
			"$pool/slot-one"|"$pool/slot-two")
				[ -z "$found" ] || return 1
				found=$slot
				;;
		esac
	done
	[ -n "$found" ] || return 1
	printf '%s\n' "$found"
}
slot_identity() {
	[ -f "$1" ] && [ ! -L "$1" ] || return 1
	ls -i "$1"
}
check_saturation() {
	same_pid "$daemon" "$daemon_start" &&
		[ "$(logd_state)" = T ] &&
		chain_alive "$owner_one" "$collector_one" "$leaf_one" &&
		chain_alive "$owner_two" "$collector_two" "$leaf_two" &&
		[ "$(slot_identity "$slot_one")" = "$slot_one_inode" ] &&
		[ "$(slot_identity "$slot_two")" = "$slot_two_inode" ] &&
		! slot_free "$slot_one" && ! slot_free "$slot_two"
}

launch_polls() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","poll",{"addresses":["50"]}]}\n' "$sid" >"$work/poll.request"
	launch=$(ticks)
	fetch "$work/poll.request" >"$work/interrupted-one" 2>/dev/null &
	client_one=$!
	fetch "$work/poll.request" >"$work/interrupted-two" 2>/dev/null &
	client_two=$!
	until chains=$(find_chains) && pin_chains "$chains"; do
		[ "$(( $(ticks) - launch ))" -lt 100 ]
		ucode -e 'sleep(20)'
	done
	chain_alive "$owner_one" "$collector_one" "$leaf_one"
	chain_alive "$owner_two" "$collector_two" "$leaf_two"
	trees_pinned=1
	slot_one=$(owner_slot "$owner_one")
	slot_two=$(owner_slot "$owner_two")
	[ "$slot_one" != "$slot_two" ]
	slot_one_inode=$(slot_identity "$slot_one")
	slot_two_inode=$(slot_identity "$slot_two")
	check_saturation
	printf 'PASS %s live poll chains rpcd=%s:%s trees=%s,%s,%s and %s,%s,%s\n' \
		"$mode" "$daemon" "$daemon_start" "$owner_one" "$collector_one" "$leaf_one" \
		"$owner_two" "$collector_two" "$leaf_two"
}

pause_logd
launch_polls
busy_started=$(ticks)
busy=$(fetch "$work/poll.request")
busy_done=$(ticks)
printf '%s' "$busy" | assert_poll_error poll_busy
if [ "$mode" = packaged-dedicated ]; then
	[ "$((busy_done - busy_started))" -lt 100 ]
	printf 'PASS same-session third installed poll returned poll_busy in %s cs\n' "$((busy_done - busy_started))"
fi
prepare_request "$app_sid" fwlive poll '{"addresses":["50"]}'
denied=$(fetch)
printf '%s' "$denied" | assert_poll_error poll_access_denied
if [ "$mode" = shared ]; then
	busy_rules=$(peer_rules)
	busy_resolve=$(peer_resolve)
	printf '%s' "$busy_rules" | assert_peer_busy
	printf '%s' "$busy_resolve" | assert_peer_busy
	echo 'PASS shared pool refused both peer methods while both installed poll slots were occupied'
elif [ "$mode" = dedicated ]; then
	peer_check
	cmp -s "$work/rules.idle" "$work/rules"
	cmp -s "$work/resolve.idle" "$work/resolve"
	echo 'PASS dedicated pool left matching real peer rules and localhost PTR replies available'
fi
check_saturation
[ "$(state_identity)" = "$saturation_state" ]
echo 'PASS third poll busy, app-only still denied and adaptive state unchanged'

if [ "$mode" = packaged-dedicated ]; then
	resume_logd
	wait "$watchdog"
	watchdog=''
	wait "$client_one"
	client_one=''
	wait "$client_two"
	client_two=''
	for output in "$work/interrupted-one" "$work/interrupted-two"; do
		ucode -S -e '
			import { stdin } from "fs";
			const result = json(stdin)?.result;
			assert(result?.[0] == 0 && type(result?.[1]?.log) == "array" && !result[1].error);
		' <"$output"
	done
	! any_worker_alive || exit 1
	[ "$(slot_identity "$slot_one")" = "$slot_one_inode" ]
	[ "$(slot_identity "$slot_two")" = "$slot_two_inode" ]
	slot_free "$slot_one"
	slot_free "$slot_two"
	same_pid "$daemon" "$daemon_start"
	sample "$sid" "FWLIVE_ADMISSION_SAME_SESSION_${section}"
	slot_free "$slot_one"
	slot_free "$slot_two"
	printf 'PASS both original slot inodes returned and same-session retry succeeded on rpcd PID %s\n' "$daemon"

	saturation_state=$(state_identity)
	pause_logd
	launch_polls
fi

stop=$(ticks)
[ "$((stop - launch))" -lt 200 ]
/etc/init.d/rpcd stop
until ! same_pid "$daemon" "$daemon_start" && [ -z "$(pidof rpcd || :)" ] &&
	! any_worker_alive && slot_free "$slot_one" && slot_free "$slot_two"; do
	[ "$(( $(ticks) - stop ))" -lt 200 ]
	ucode -e 'sleep(20)'
done
gone=$(ticks)
[ "$((gone - stop))" -lt 200 ]
[ "$(slot_identity "$slot_one")" = "$slot_one_inode" ]
[ "$(slot_identity "$slot_two")" = "$slot_two_inode" ]
[ "$(logd_state)" = T ]
[ "$(state_identity)" = "$saturation_state" ]
printf 'PASS both pinned chains gone and both slots reusable within %s cs of stock rpcd stop; same logd still paused\n' "$((gone - stop))"

resume_logd
wait "$watchdog"
watchdog=''
assert_interrupted() {
	if wait "$1"; then
		if ucode -S -e '
			import { stdin } from "fs";
			let reply;
			try { reply = json(stdin); } catch (e) { exit(1); }
			const result = reply?.result;
			exit(result?.[0] == 0 && type(result?.[1]?.log) == "array" && !result[1].error ? 0 : 1);
		' <"$2"; then
			echo 'Interrupted client unexpectedly received a successful poll' >&2
			return 1
		fi
	fi
}
assert_interrupted "$client_one" "$work/interrupted-one"
client_one=''
assert_interrupted "$client_two" "$work/interrupted-two"
client_two=''
if [ -n "$transition" ]; then
	# Replace package-owned slot inodes only after the pinned worker trees
	# are gone and the old rpcd is stopped. The next daemon opens the new paths.
	[ -z "$(pidof rpcd || :)" ]
	! any_worker_alive || exit 1
	slot_free "$slot_one"
	slot_free "$slot_two"
	owner_before=$(sha256sum /usr/libexec/rpcd/fwlive)
	state_before=$(sha256sum /etc/config/firewall /etc/config/rpcd /usr/share/rpcd/acl.d/luci-app-fwlive.json)
	if [ "$transition" = --downgrade-lab-apk ]; then
		apk --no-network --repositories-file /dev/null add --allow-untrusted --force-reinstall "$next_apk"
	else
		apk --no-network --repositories-file /dev/null add --allow-untrusted "$next_apk"
	fi
	package_is_installed "$next_release"
	owner_after=$(sha256sum /usr/libexec/rpcd/fwlive)
	[ "$owner_after" != "$owner_before" ]
	[ "$(sha256sum /etc/config/firewall /etc/config/rpcd /usr/share/rpcd/acl.d/luci-app-fwlive.json)" = "$state_before" ]
	slot_identity "$slot_one" >/dev/null
	slot_identity "$slot_two" >/dev/null
	slot_free "$slot_one"
	slot_free "$slot_two"
	for path in reader-rules reader-resolve slot-one slot-two; do
		peer="$pool/peers/$path"
		if [ "$next_release" = 1504 ]; then
			[ -f "$peer" ]
			[ ! -L "$peer" ]
		else
			[ ! -e "$peer" ]
			[ ! -L "$peer" ]
		fi
	done
	echo "PASS APK r$installed_release to r$next_release after pinned worker drain with unchanged stock ACL and configuration"
fi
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
sample "$new_sid" "FWLIVE_ADMISSION_RECOVERY_${section}"
if [ "$mode" != packaged-dedicated ]; then peer_check; fi
slot_free "$slot_one"
slot_free "$slot_two"
if [ "$mode" = packaged-dedicated ]; then
	printf 'PASS fresh stock session recovered through rpcd PID %s\n' "$new_daemon"
else
	printf 'PASS fresh stock session and both peer methods recovered through rpcd PID %s\n' "$new_daemon"
fi
