#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Run only on a disposable networkless QEMU overlay with the legacy IPK installed.
set -eu
case "$#:"${1:-} in
	2:--disposable-qemu) installed=0 ;;
	4:--disposable-qemu) [ "$3" = --installed-package ] || exit 2; installed=1 ;;
	*) exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /tmp/fw1502 ] || exit 2
board=$(cat /tmp/sysinfo/board_name)
trusted_sessions=0
case "$(uname -m):$board" in
	x86_64:qemu-standard-pc-q35-ich9-2009) ;;
	aarch64:qemu-qemu-virtual-machine)
		[ "$installed" = 1 ] || exit 2
		grep -qx "DISTRIB_TARGET='armsr/armv8'" /etc/openwrt_release
		grep -qx "DISTRIB_ARCH='aarch64_generic'" /etc/openwrt_release
		trusted_sessions=1
		;;
	*) exit 2 ;;
esac
release=$(sed -n "s/^DISTRIB_RELEASE='\(.*\)'$/\1/p" /etc/openwrt_release)
case "$release" in
	23.05.5) owner_sha=d7b5ed2bf478524bacf3b879626e514285988d2a4fcffd9d7f60aa7d6ba51023 ;;
	24.10.8) owner_sha=0d300f46f6b197affac2bb65bdca984135dc8dd2e52a0927624b1623e85370f3 ;;
	*) exit 1 ;;
esac
candidate=/tmp/fw1502-legacy-owner
[ ! -e "$candidate" ] && [ ! -L "$candidate" ] || exit 1
owner=/usr/libexec/rpcd/fwlive
file_worker=/usr/libexec/fwlive-log-file.uc
legacy=/usr/libexec/fwlive-poll-legacy.uc
companion_dir=$candidate
if [ "$installed" = 1 ]; then
	[ "$2" = "$owner" ] || exit 2
	case "$4" in *[!0-9a-f]*|'') exit 2 ;; esac
	[ "${#4}" = 64 ] || exit 2
	owner_sha=$4
	companion_dir=/usr/libexec/fwlive-poll-lab
fi
acl=/usr/share/rpcd/acl.d/luci-app-fwlive.json
system_acl=/usr/share/rpcd/acl.d/luci-mod-status.json
sentinel=/var/run/fwlive-adaptive-off
state=/var/run/fwlive-state.json
printf '%s  %s\n' "$owner_sha" "$owner" \
	5b027e9eb6241cbcc94db9e14d6b27359ed2a03786cfe430cf8579f2dfcca864 "$legacy" \
	6bfcb9ae2a9927969a11cd7fcf59e24ed92c44615d043cc61843402a7fd23d49 "$acl" | sha256sum -c -
if [ "$release" = 24.10.8 ]; then
	printf '%s  %s\n' 7fe506482886c6c7016c33116b809dd6fb528b5df804d44b9e69fcc3ac71f6aa "$file_worker" | sha256sum -c -
fi
rpcd_pending=$(uci changes rpcd)
system_pending=$(uci changes system)
[ -z "$rpcd_pending" ]
[ -z "$system_pending" ]
mount_count() { awk -v p="$1" '$5==p { n++ } END { print n+0 }' /proc/self/mountinfo; }
for path in "$owner" "$legacy" "$file_worker"; do
	[ "$(mount_count "$path")" = 0 ]
done
for file in "$sentinel" "$state" "$state.lock"; do
	[ ! -e "$file" ] && [ ! -L "$file" ] || exit 1
done
umask 077
work=$(mktemp -d /tmp/fw1502-legacy.XXXXXX)
cp -p /etc/config/rpcd /etc/config/system "$work/"
hashes() {
	sha256sum "$owner" "$legacy" "$acl" "$system_acl" /etc/config/rpcd /etc/config/system || return 1
	if [ "$release" = 24.10.8 ]; then sha256sum "$file_worker"; fi
}
signatures() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
identity() {
	ucode -S -e '
		import { stat } from "fs";
		const info = stat(ARGV[0]);
		assert(info?.type == "file");
		printf("%d:%d:%d", info.dev.major, info.dev.minor, info.inode);
	' "$1"
}
remove_mount() {
	local mounts
	mounts=$(mount_count "$1") || return 1
	case "$mounts" in
		0) return 0 ;;
		1) [ "$(identity "$1")" = "$2" ] && umount "$1" ;;
		*) return 1 ;;
	esac
}
pid_start() { awk -v name="($2)" '$2==name { print $22 }' "/proc/$1/stat"; }
ticks() {
	awk '
		NR == 1 && NF == 2 && $1 ~ /^[0-9]+\.[0-9][0-9]$/ {
			split($1, uptime, ".")
			printf "%.0f", uptime[1] * 100 + uptime[2]
			valid = 1
		}
		END { exit !valid }
	' "${1:-/proc/uptime}"
}
prior=$(hashes)
original_methods=$(signatures)
[ "$(printf '%s\n' "$original_methods" | wc -l)" -eq 6 ]
mount_id=''
file_id=''
candidate_owned=0
client=''
kind=live
sentinel_owned=0
log_pid=''
log_start=''
watchdog=''
log_state() {
	[ "$(pidof logd)" = "$log_pid" ] &&
		[ "$(readlink "/proc/$log_pid/exe" 2>/dev/null)" = "$logd_exe" ] &&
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
	if [ -n "$client" ]; then wait "$client" || :; fi
	if pidof rpcd >/dev/null; then /etc/init.d/rpcd stop || result=1; fi
	if [ -z "$(pidof rpcd || :)" ]; then
		if [ -n "$file_id" ]; then
			if remove_mount "$file_worker" "$file_id"; then
				file_id=''
			else
				result=1
			fi
		fi
		if [ -n "$mount_id" ]; then
			if remove_mount "$owner" "$mount_id"; then
				mount_id=''
			else
				result=1
			fi
		fi
	else
		result=1
	fi
	if [ "$candidate_owned" = 1 ] && [ -z "$file_id$mount_id" ]; then
		rm -r "$candidate" || result=1
	fi
	uci revert rpcd && uci revert system || result=1
	cp -p "$work/rpcd" "$work/system" /etc/config/ || result=1
	if [ "$sentinel_owned" = 1 ]; then rm "$sentinel" || result=1; fi
	if [ -z "$file_id$mount_id" ] && [ -z "$(pidof rpcd || :)" ]; then
		/etc/init.d/rpcd start || result=1
	fi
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
if [ "$trusted_sessions" = 1 ]; then
	# shellcheck source=package/arm64-sessions.sh
	. ./arm64-sessions.sh
else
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
fi
request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$@" >"$work/request"
}
fetch() { uclient-fetch -T 9 -q -O - --post-file="$work/request" http://127.0.0.1/ubus; }
login() {
	if [ "$trusted_sessions" = 1 ]; then
		trusted_login || return 1
		request "$sid" fwlive poll '{"addresses":["50"]}'
		return
	fi
	request 00000000000000000000000000000000 session login "{\"username\":\"fw1502-legacy\",\"password\":\"$password\"}"
	sid=$(fetch | jsonfilter -e '@.result[1].ubus_rpc_session')
	case "$sid" in *[!0-9a-f]*|'') return 1 ;; esac
	[ "${#sid}" -eq 32 ] || return 1
	request "$sid" log read '{"lines":1,"stream":false}'
	[ "$(fetch | jsonfilter -e '@.error.code')" = -32002 ] || return 1
	request "$sid" fwlive poll '{"addresses":["50"]}'
}
sample() {
	marker=$1
	if [ "$kind" = file ]; then
		printf 'Sun Dec 13 12:00:00 2026 kern.warn kernel: %s IN=wan OUT= SRC=192.0.2.34 DST=198.51.100.34 PROTO=TCP\n' "$marker" >"$work/ordinary.log"
	else
		logger -t fw1502-legacy "$marker IN=wan OUT= SRC=192.0.2.34 DST=198.51.100.34 PROTO=TCP"
	fi
	for _ in 1 2 3; do
		if fetch >"$work/sample" && ucode -S -e '
			import { stdin } from "fs";
			const response = json(stdin).result;
			assert(response[0] === 0 && !response[1].error && length(filter(response[1].log, row => index(row.msg, ARGV[0]) >= 0)) == 1);
			assert((response[1].file_snapshot != null) == (ARGV[1] == "file"));
		' "$marker" "$kind" <"$work/sample" 2>/dev/null; then return 0; fi
		sleep 1
	done
	echo "Expected known event $marker" >&2
	return 1
}

# All signaled process identities belong to the disposable guest.
rpcd_exe=$(readlink -f /sbin/rpcd)
logd_exe=$(readlink -f "$(command -v logd)")
shell_exe=$(readlink -f /bin/sh)
ucode_exe=$(readlink -f /usr/bin/ucode)
ubus_exe=$(readlink -f /bin/ubus)
proc_fields() {
	entry=$(cat "/proc/$1/stat" 2>/dev/null) || return 1
	printf '%s\n' "${entry##*) }"
}
proc_pid_start() { proc_fields "$1" | awk 'NF >= 20 { print $20 }'; }
proc_ppid() { proc_fields "$1" | awk 'NF >= 20 { print $2 }'; }
same_pid() { [ -n "$2" ] && [ "$(proc_pid_start "$1")" = "$2" ]; }
cmdline() { tr '\000' '\n' <"/proc/$1/cmdline" 2>/dev/null; }

pause_logd() {
	case "$(log_state)" in R|S) ;; *) exit 1 ;; esac
	: >"$work/paused"
	(
		trap - EXIT
		trap '' HUP INT TERM
		for _ in 1 2 3 4 5 6 7 8; do
			[ -e "$work/paused" ] || exit 0
			sleep 1
		done
		if [ "$(log_state)" = T ]; then
			kill -CONT "$log_pid"
		fi
	) </dev/null >/dev/null 2>&1 &
	watchdog=$!
	kill -STOP "$log_pid"
	started=$(ticks)
	until [ "$(log_state)" = T ]; do
		[ "$(( $(ticks) - started ))" -lt 50 ]
		ucode -e 'sleep(10)'
	done
}

find_chain() {
	if [ "$kind" = live ]; then
		worker_exe=$ubus_exe
		pids=$(pidof ubus || :)
	else
		worker_exe=$ucode_exe
		pids=$(pidof ucode || :)
	fi
	for leaf in $pids; do
		[ "$(readlink "/proc/$leaf/exe" 2>/dev/null)" = "$worker_exe" ] || continue
		if [ "$kind" = live ]; then
			cmdline "$leaf" | awk '
				NR==1 { name=($0=="ubus") }
				NR==2 { flag=($0=="-t") }
				NR==3 { timeout=($0=="5") }
				NR==4 { call=($0=="call") }
				NR==5 { object=($0=="log") }
				NR==6 { method=($0=="read") }
				NR==7 { args=($0=="{\"lines\":50,\"stream\":false}") }
				END { exit !(NR==7 && name && flag && timeout && call && object && method && args) }
			' || continue
		else
			cmdline "$leaf" | awk -v path="$file_worker" '
				NR==1 { name=($0=="ucode") }
				NR==2 { strict=($0=="-S") }
				NR==3 { script=($0==path) }
				NR==4 { lines=($0=="50") }
				NR>=5 && $0 ~ /^[0-9]+$/ { identity++ }
				END { exit !(NR==7 && name && strict && script && lines && identity==3) }
			' || continue
		fi
		collector=$(proc_ppid "$leaf")
		[ "$(readlink "/proc/$collector/exe" 2>/dev/null)" = "$ucode_exe" ] || continue
		cmdline "$collector" | awk -v path="$companion_dir/guarded-legacy.uc" -v series="${release%.*}" '
			NR==1 { name=($0=="ucode") }
			NR==2 { strict=($0=="-S") }
			NR==3 { script=($0==path) }
			NR==4 { read=($0=="read") }
			NR==5 { version=($0==series) }
			NR==6 { lines=($0=="50") }
			END { exit !(NR==6 && name && strict && script && read && version && lines) }
		' || continue
		worker=$(proc_ppid "$collector")
		[ "$(readlink "/proc/$worker/exe" 2>/dev/null)" = "$shell_exe" ] || continue
		cmdline "$worker" | awk -v path="$companion_dir/fwlive.sh" '
			NR==2 { script=($0==path) }
			NR==3 { call=($0=="call") }
			NR==4 { poll=($0=="poll") }
			END { exit !(NR==4 && script && call && poll) }
		' || continue
		[ "$(proc_ppid "$worker")" = "$daemon" ] || continue
		worker_start=$(proc_pid_start "$worker")
		collector_start=$(proc_pid_start "$collector")
		leaf_start=$(proc_pid_start "$leaf")
		if [ -n "$worker_start" ] && [ -n "$collector_start" ] && [ -n "$leaf_start" ]; then return 0; fi
	done
	return 1
}

chain_alive() {
	# Check all four identity records in one process, before the file hold expires.
	awk -v ids="$daemon $worker $collector $leaf" \
		-v starts="$daemon_start $worker_start $collector_start $leaf_start" -v state="${1:-}" '
		BEGIN {
			split(ids, pid, " ")
			split(starts, start, " ")
			for (i = 1; i <= 4; i++) {
				path = "/proc/" pid[i] "/stat"
				if ((getline record < path) != 1) exit 1
				close(path)
				sub(/^.*\) /, "", record)
				if (split(record, field, " ") < 20 || field[20] != start[i]) exit 1
				if (i > 1 && field[2] != pid[i - 1]) exit 1
			}
			if (state != "" && field[1] != state) exit 1
		}
	'
}
chain_gone() {
	! same_pid "$daemon" "$daemon_start" && [ -z "$(pidof rpcd || :)" ] &&
		! same_pid "$worker" "$worker_start" && ! same_pid "$collector" "$collector_start" &&
		! same_pid "$leaf" "$leaf_start"
}
stop_guarded_request() {
	daemon=$(pidof rpcd)
	[ "$(readlink "/proc/$daemon/exe")" = "$rpcd_exe" ]
	daemon_start=$(proc_pid_start "$daemon")
	[ -n "$daemon_start" ]
	local ready_limit=80 launch_limit=120 source_started file_age collector_age
	# TCG can delay HTTP dispatch. Use tighter per-source checks below.
	if [ "$trusted_sessions" = 1 ]; then
		ready_limit=250
		launch_limit=350
	fi
	launch=$(ticks)
	fetch >"$work/interrupted" 2>/dev/null &
	client=$!
	until find_chain; do
		if [ "$(( $(ticks) - launch ))" -ge "$ready_limit" ]; then
				echo "Timed out waiting for exact $kind chain or source readiness" >&2
				return 1
		fi
		ucode -e 'sleep(10)'
	done
	if [ "$kind" = live ]; then
		chain_alive
		[ "$(log_state)" = T ]
	else
		until [ -s "$candidate/file-ready" ]; do
			if [ "$(( $(ticks) - launch ))" -ge "$ready_limit" ]; then
				echo "Timed out waiting for exact $kind chain or source readiness" >&2
				return 1
			fi
			ucode -e 'sleep(10)'
		done
		chain_alive S
		if [ "$trusted_sessions" = 1 ]; then
			source_started=$(ticks "$candidate/file-ready")
		fi
	fi
	printf 'PASS %s %s exact rpcd=%s:%s owner=%s:%s collector=%s:%s source=%s:%s\n' \
		"$release" "$kind" "$daemon" "$daemon_start" "$worker" "$worker_start" \
		"$collector" "$collector_start" "$leaf" "$leaf_start"
	stop=$(ticks)
	/etc/init.d/rpcd stop
	until chain_gone; do
		[ "$(( $(ticks) - stop ))" -lt 100 ]
		ucode -e 'sleep(10)'
	done
	gone=$(ticks)
	if [ "$((gone - launch))" -ge "$launch_limit" ]; then
		echo "Guarded $kind chain passed its fixture cutoff at $((gone - launch)) cs" >&2
		return 1
	fi
	if [ "$trusted_sessions" = 1 ] && [ "$kind" = file ]; then
		file_age=$((gone - source_started))
		# Linux reports proc starttime in 100 Hz user ticks on this target.
		collector_age=$((gone - collector_start))
		# Leave a full tick of margin for the centisecond sampling resolution.
		[ "$file_age" -ge 0 ] && [ "$file_age" -lt 149 ] &&
			[ "$collector_age" -ge 0 ] && [ "$collector_age" -lt 199 ] || {
				echo "Insufficient margin before file hold or collector expiry ($file_age cs / $collector_age cs)" >&2
				return 1
			}
		echo "PASS file chain gone $file_age cs into the 150 cs hold, $collector_age cs after collector start"
	fi
	if [ "$kind" = live ]; then [ "$(log_state)" = T ]; fi
	printf 'PASS %s %s original guarded chain gone in %s cs after stock rpcd stop, %s cs after launch\n' \
		"$release" "$kind" "$((gone - stop))" "$((gone - launch))"
	if wait "$client"; then
		if ucode -S -e '
			import { stdin } from "fs";
			let result;
			try { result = json(stdin)?.result; } catch (e) { exit(1); }
			exit(result?.[0] == 0 && type(result?.[1]?.log) == "array" && !result[1].error ? 0 : 1);
		' <"$work/interrupted"; then return 1; fi
	fi
	client=''
}
new_owner() {
	/etc/init.d/rpcd start
	if [ "$trusted_sessions" = 1 ]; then
		local ready_started
		ready_started=$(ticks)
		until [ "$(signatures)" = "$original_methods" ] &&
			ubus -v list session | grep -q '"create"'; do
			[ "$(( $(ticks) - ready_started ))" -lt 1000 ] || return 1
			sleep 1
		done
	else
		sleep 1
		[ "$(signatures)" = "$original_methods" ]
	fi
	! same_pid "$daemon" "$daemon_start" || exit 1
	previous_sid=$sid
	login
	[ "$sid" != "$previous_sid" ]
}

login
if [ "$installed" = 0 ]; then
	sample FWLIVE1502_LEGACY_BASELINE
fi
mkdir -m 700 "$candidate"
candidate_owned=1
if [ "$installed" = 0 ]; then
	sh stage.sh "$2"
	mount_id=$(identity "$candidate/guard")
	mount -o bind "$candidate/guard" "$owner"
	[ "$(mount_count "$owner")" = 1 ]
	[ "$(identity "$owner")" = "$mount_id" ]
	/etc/init.d/rpcd restart
	sleep 1
	[ "$(signatures)" = "$original_methods" ]
	login
fi
sample FWLIVE1502_LEGACY_GUARDED_LIVE
log_pid=$(pidof logd)
log_start=$(pid_start "$log_pid" logd)
[ -n "$log_start" ]
pause_logd
stop_guarded_request
resume
wait "$watchdog"
watchdog=''
new_owner
sample FWLIVE1502_LEGACY_RECOVERED_LIVE
[ "$(pid_start "$log_pid" logd)" = "$log_start" ]
echo 'PASS guarded live fallback recovered through a fresh authorized session'

if [ "$release" = 24.10.8 ]; then
	kind='file'
	uci set "system.@system[0].log_file=$work/ordinary.log"
	uci commit system
	sample FWLIVE1502_LEGACY_GUARDED_FILE
	# Hold the fixed file child before normal reading. Retain the real regular
	# source and installed worker code, with only the fixture wait prepended.
	{
		if [ "$trusted_sessions" = 1 ]; then
			printf '%s\n' 'import { readfile, writefile } from "fs";' \
				'assert(writefile("/tmp/fw1502-legacy-owner/file-ready", readfile("/proc/uptime")));'
		else
			printf '%s\n' 'import { writefile } from "fs";' \
				'assert(writefile("/tmp/fw1502-legacy-owner/file-ready", "ready"));'
		fi
		printf '%s\n' 'sleep(1500);'
		cat "$file_worker"
	} >"$candidate/held-file.uc"
	file_id=$(identity "$candidate/held-file.uc")
	mount -o bind "$candidate/held-file.uc" "$file_worker"
	[ "$(mount_count "$file_worker")" = 1 ]
	[ "$(identity "$file_worker")" = "$file_id" ]
	stop_guarded_request
	[ "$(identity "$file_worker")" = "$file_id" ]
	umount "$file_worker"
	file_id=''
	new_owner
	sample FWLIVE1502_LEGACY_RECOVERED_FILE
	echo 'PASS guarded configured regular file recovered through a fresh authorized session'
fi
