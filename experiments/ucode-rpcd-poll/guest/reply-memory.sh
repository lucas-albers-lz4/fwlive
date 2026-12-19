#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Measure the installed poll path on one private, disposable Q35 guest.
set -eu
case "$#:${1:-}:${2:-}" in
	3:--disposable-qemu:stock) expected_mounts=0 ;;
	3:--disposable-qemu:guarded|3:--disposable-qemu:mixed|3:--disposable-qemu:native) expected_mounts=1 ;;
	*) exit 1 ;;
esac
mode=$2
sampler=$3
case "${FWLIVE_PERF_WORKLOAD:-short}" in
	short) ring=1024; pad=0 ;;
	long) ring=4096; pad=256 ;;
	*) exit 2 ;;
esac
case "$sampler" in /*) ;; *) exit 1 ;; esac
[ -f "$sampler" ] && [ ! -L "$sampler" ] && [ -x "$sampler" ] || exit 1
sampler_exe=$(readlink -f "$sampler")
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
target=/usr/libexec/rpcd/fwlive
[ "$(awk -v target="$target" '$5 == target { n++ } END { print n+0 }' /proc/self/mountinfo)" = "$expected_mounts" ]
for config in rpcd system; do
	changes=$(uci changes "$config")
	[ -z "$changes" ] || exit 1
done
# Only change the stock daemon's effective log_size. Keep log forwarding and
# configured files outside this controlled sample.
case "$(uci -q get 'system.@system[0].log_buffer_size' || :)" in ''|0) ;; *) exit 1 ;; esac
[ -z "$(uci -q get 'system.@system[0].log_file' || :)" ]
[ -z "$(uci -q get 'system.@system[0].log_ip' || :)" ]

adaptive_state=/var/run/fwlive-state.json
adaptive_off=/var/run/fwlive-adaptive-off
absent() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
for path in "$adaptive_state" "$adaptive_state.lock" "$adaptive_off"; do
	absent "$path" || exit 1
done
if [ "$mode" = mixed ]; then
	# shellcheck source=/dev/null
	. ./mixed-peers.sh
fi

umask 077
work=$(mktemp -d /tmp/fw1502-reply-memory.XXXXXX)
cp -p /etc/config/rpcd "$work/rpcd.original"
cp -p /etc/config/system "$work/system.original"
before=$(sha256sum "$target" /etc/config/rpcd /etc/config/system /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json)
signatures() { ubus -v list fwlive | sed '1d'; }
before_signatures=$(signatures)
[ "$(printf '%s\n' "$before_signatures" | wc -l)" -eq 6 ]
rpcd_changed=0
system_changed=0
owns_adaptive=0
sampler_pid=''
sampler_start=''
clients=''

ticks() { awk '{printf "%.0f\n", $1 * 100}' /proc/uptime; }
proc_fields() {
	entry=$(cat "/proc/$1/stat" 2>/dev/null) || return 1
	printf '%s\n' "${entry##*) }"
}
proc_start() { proc_fields "$1" | awk 'NF >= 20 { print $20 }'; }
proc_state() { proc_fields "$1" | awk 'NF >= 20 { print $1 }'; }
sampler_live() {
	[ -n "$sampler_start" ] && [ "$(proc_start "$sampler_pid")" = "$sampler_start" ] &&
		[ "$(proc_state "$sampler_pid")" != Z ]
}
stop_sampler() {
	[ -n "$sampler_pid" ] || return 0
	if [ -z "$sampler_start" ]; then
		# On an interrupted startup, pin only the owned background job.
		if [ "$(readlink "/proc/$sampler_pid/exe" 2>/dev/null)" != "$sampler_exe" ]; then
			return 1
		fi
		sampler_start=$(proc_start "$sampler_pid")
		[ -n "$sampler_start" ] || return 1
	fi
	if sampler_live; then
		[ "$(readlink "/proc/$sampler_pid/exe" 2>/dev/null)" = "$sampler_exe" ] || return 1
		[ "$(proc_start "$sampler_pid")" = "$sampler_start" ] || return 1
		kill -TERM "$sampler_pid" 2>/dev/null || { if sampler_live; then return 1; fi; }
		stop_started=$(ticks)
		while sampler_live; do
			[ "$(( $(ticks) - stop_started ))" -lt 200 ] || return 1
			ucode -e 'sleep(20)'
		done
	fi
	code=0
	wait "$sampler_pid" || code=$?
	sampler_pid=''
	sampler_start=''
	return "$code"
}
drain_clients() {
	client_result=0
	for client in $clients; do wait "$client" || client_result=1; done
	clients=''
	return "$client_result"
}
reset_adaptive() {
	for path in "$adaptive_state" "$adaptive_state.lock"; do
		if ! absent "$path"; then
			[ -f "$path" ] && [ ! -L "$path" ] || return 1
			rm "$path" || return 1
		fi
	done
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	restored=0
	# Release an owned gate on early failure so every client can finish its bounded call.
	if [ -n "$clients" ]; then : >"$work/go"; drain_clients || :; fi
	stop_sampler || restored=1
	if [ "$mode" = mixed ]; then mixed_cleanup || restored=1; fi
	if [ "$owns_adaptive" -eq 1 ]; then reset_adaptive || restored=1; fi
	if [ "$system_changed" -eq 1 ]; then
		uci revert system || restored=1
		cp -p "$work/system.original" /etc/config/system || restored=1
		/etc/init.d/log restart || restored=1
	fi
	if [ "$rpcd_changed" -eq 1 ]; then
		uci revert rpcd || restored=1
		cp -p "$work/rpcd.original" /etc/config/rpcd || restored=1
		/etc/init.d/rpcd restart || restored=1
	fi
	ready=0
	for _ in 1 2 3 4 5; do
		if [ "$(signatures 2>/dev/null)" = "$before_signatures" ] &&
			ubus -t 2 call log read '{"lines":1,"stream":false}' >/dev/null 2>&1; then
			ready=1
			break
		fi
		sleep 1
	done
	[ "$ready" = 1 ] || restored=1
	[ "$(sha256sum "$target" /etc/config/rpcd /etc/config/system /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json)" = "$before" ] || restored=1
	[ "$(signatures)" = "$before_signatures" ] || restored=1
	ubus -t 2 call log read '{"lines":1,"stream":false}' >/dev/null || restored=1
	for path in "$adaptive_state" "$adaptive_state.lock" "$adaptive_off"; do absent "$path" || restored=1; done
	if [ "$restored" -eq 0 ]; then echo 'PASS restored rpcd and System Log config, services, adaptive fixture state and six signatures'; else result=1; fi
	if [ "$result" -eq 0 ]; then
		rm -f "$work/"*
		rmdir "$work"
	else
		# The request can contain a temporary RPC session. Retain measurements only.
		rm -f "$work/request" "$work/go" "$work/ready.1" "$work/ready.2"
		printf 'Measurement evidence retained at %s\n' "$work" >&2
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

password=$(cat /proc/sys/kernel/random/uuid)
username="fw1502-memory-${password%%-*}"
hash=$(uhttpd -m "$password")
case "$hash" in '$'*) ;; *) exit 1 ;; esac
rpcd_changed=1
section=$(uci add rpcd login)
case "$section" in cfg*) ;; *) exit 1 ;; esac
uci set "rpcd.$section.username=$username"
uci set "rpcd.$section.password=$hash"
uci add_list "rpcd.$section.read=luci-base"
uci add_list "rpcd.$section.read=luci-app-fwlive"
uci add_list "rpcd.$section.read=luci-mod-status-logs"
uci commit rpcd
/etc/init.d/rpcd restart

system_changed=1
uci set "system.@system[0].log_size=$ring"
uci commit system
/etc/init.d/log restart
sleep 1
rpcd_pid=$(pidof rpcd)
logd_pid=$(pidof logd)
case "$rpcd_pid" in ''|*[!0-9]*|0|1) exit 1 ;; esac
case "$logd_pid" in ''|*[!0-9]*|0|1) exit 1 ;; esac
rpcd_start=$(proc_start "$rpcd_pid")
logd_start=$(proc_start "$logd_pid")
[ -n "$rpcd_start" ]
[ -n "$logd_start" ]
tr '\000' '\n' <"/proc/$logd_pid/cmdline" | awk -v ring="$ring" '
	previous == "-S" && $0 == ring { expected=1 }
	{ previous=$0 }
	END { exit !expected }
'

fetch() {
	uclient-fetch -T 15 -q -O - --header='Content-Type: application/json' \
		--post-file="$work/request" http://127.0.0.1/ubus
}
printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["00000000000000000000000000000000","session","login",{"username":"%s","password":"%s"}]}\n' \
	"$username" "$password" >"$work/request"
login_reply=$(fetch)
sid=$(printf '%s' "$login_reply" | jsonfilter -e '@.result[1].ubus_rpc_session')
case "$sid" in *[!0-9a-f]*) exit 1 ;; esac
[ "${#sid}" -eq 32 ]
[ "$sid" != 00000000000000000000000000000000 ]
unset password hash login_reply

# A fixed printable ASCII row keeps the stock formatter and classifier inputs
# matched across guests. logd is local and its configured ring remains bounded.
fixture_rows=2300
awk -v count="$fixture_rows" -v pad="$pad" 'BEGIN {
	tail = pad ? " PAD=" : ""
	for (i = 0; i < pad; i++) tail = tail "0"
	for (n = 1; n <= count; n++)
		printf "FWLIVE_MEMORY_%04d: DROP IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.10 PROTO=TCP SPT=12345 DPT=443 LEN=52%s\n", n, tail
}' | logger -t fw4
sample_raw() {
	ubus -t 5 call log read "{\"lines\":$1,\"stream\":false}" >"$work/$2"
	if [ "$mode" = native ] && [ "$1" -le 2000 ]; then
		/tmp/fw1502/read-log "$1" >"$work/native-raw"
		cmp -s "$work/$2" "$work/native-raw" || { echo 'Native reply differs from stock ubus bytes' >&2; return 1; }
		rm "$work/native-raw"
	fi
}
verify_rows() {
	ucode -S -e '
		import { readfile } from "fs";
		const body = json(readfile(ARGV[0]));
		const n = int(ARGV[1]), total = int(ARGV[2]);
		const rpc = ARGV[3] == "rpc";
		let reply = body;
		if (rpc) {
			assert(body?.result?.[0] == 0);
			reply = body.result[1];
			assert(!reply.error && reply.adaptive == 1 && reply.effective_limit == n);
			assert(reply.messages_received == n && type(reply.summary) == "object");
		}
		assert(type(reply?.log) == "array" && length(reply.log) == n);
		for (let i = 0; i < n; i++) {
			const marker = sprintf("FWLIVE_MEMORY_%04d:", total - n + i + 1);
			assert(index(reply.log[i].msg, marker) >= 0);
		}
	' "$work/$1" "$2" "$fixture_rows" "$3"
}
ready_started=$(ticks)
# Preserve the original 2,300-row probe for existing callers. The installed
# package matrix only requires the largest RPC window to be present.
readiness_window=$fixture_rows
if [ -n "${FWLIVE_PERF_WORKLOAD:-}" ]; then readiness_window=2000; fi
until sample_raw "$readiness_window" staged && verify_rows staged "$readiness_window" raw 2>/dev/null; do
	[ "$(( $(ticks) - ready_started ))" -lt 300 ]
	ucode -e 'sleep(25)'
done
printf 'FIXTURE mode=%s emitted_rows=%s probe_rows=%s serialized_bytes=%s ring_kib=%s cpus=%s\n' \
	"$mode" "$fixture_rows" "$readiness_window" "$(wc -c <"$work/staged")" "$ring" "$(grep -c '^processor.*:' /proc/cpuinfo)"
owns_adaptive=1

run_lane() {
	: >"$work/ready.$1"
	gate_started=$(ticks)
	until [ -f "$work/go" ]; do
		[ "$(( $(ticks) - gate_started ))" -lt 300 ]
		ucode -e 'sleep(10)'
	done
	fetch >"$work/response.$1"
}
measure() {
	rows=$1
	lanes=$2
	attempt=$3
	reset_adaptive
	[ "$(proc_start "$rpcd_pid")" = "$rpcd_start" ]
	[ "$(proc_start "$logd_pid")" = "$logd_start" ]
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","poll",{"addresses":["%s"]}]}\n' "$sid" "$rows" >"$work/request"
	rm -f "$work/go" "$work/ready.1" "$work/ready.2" "$work/response.1" "$work/response.2"
	"$sampler" "$rpcd_pid" "$logd_pid" >"$work/sampler.out" 2>"$work/sampler.err" &
	sampler_pid=$!
	sampler_start=$(proc_start "$sampler_pid")
	[ -n "$sampler_start" ]
	readiness=$(ticks)
	until grep -qx READY "$work/sampler.out"; do
		sampler_live
		[ "$(( $(ticks) - readiness ))" -lt 200 ]
		ucode -e 'sleep(20)'
	done
	sampler_live
	[ "$(readlink "/proc/$sampler_pid/exe")" = "$sampler_exe" ]
	for lane in $(seq "$lanes"); do
		run_lane "$lane" &
		clients="$clients $!"
	done
	gate_ready=$(ticks)
	until [ -f "$work/ready.$lanes" ] && [ -f "$work/ready.1" ]; do
		[ "$(( $(ticks) - gate_ready ))" -lt 200 ]
		ucode -e 'sleep(10)'
	done
	if [ "$mode" = mixed ]; then
		mixed_start
		mixed_peers_active || { echo 'Both peer slots must be occupied at poll start' >&2; return 1; }
	fi
	started=$(ticks)
	: >"$work/go"
	drain_clients
	elapsed=$(( $(ticks) - started ))
	stop_sampler
	if [ "$mode" = mixed ]; then mixed_finish "$rpcd_pid" "$rpcd_start"; fi
	report=$(awk '
		/^RESULT / { result=$0; n++ }
		END {
			if (n != 1 || result !~ / initial_workers=0 / ||
			    result !~ / initial_partial=0 / || result !~ / sample_failed=0$/) exit 1
			print result
		}
	' "$work/sampler.out") || { echo 'Sampler did not report a valid idle baseline and peak' >&2; return 1; }
	peak=$(printf '%s\n' "$report" | awk '
		{ for (i=1; i<=NF; i++) if ($i ~ /^max_workers=[0-9]+$/) { split($i,a,"="); peak=a[2]; n++ } }
		END { if (n != 1) exit 1; print peak }
	')
	reply_bytes=''
	for lane in $(seq "$lanes"); do
		verify_rows "response.$lane" "$rows" rpc
		reply_bytes="${reply_bytes:+$reply_bytes,}$(wc -c <"$work/response.$lane")"
	done
	if [ "$mode" = mixed ]; then
		[ "$peak" -eq "$((lanes + 2))" ]
	else
		[ "$peak" -le "$lanes" ]
	fi
	printf 'BATCH mode=%s rows=%s lanes=%s attempt=%s logd_bytes=%s http_bytes=%s elapsed_cs=%s %s\n' \
		"$mode" "$rows" "$lanes" "$attempt" "$raw_bytes" "$reply_bytes" "$elapsed" "$report"
}

if [ "$mode" = mixed ]; then
	sample_raw 2000 window
	verify_rows window 2000 raw
	raw_bytes=$(wc -c <"$work/window")
	mixed_prepare "$work"
	measure 2000 2 1
	sample_raw 2000 window.after
	cmp -s "$work/window" "$work/window.after"
	echo 'PASS sampled four-worker overlap, two complete polls, matched rules and resolver recovery'
	exit 0
fi

for planned in 50 500 2000; do
	sample_raw "$planned" window
	verify_rows window "$planned" raw
	raw_bytes=$(wc -c <"$work/window")
	for width in 1 2; do
		observed=0
		for attempt in 1 2 3 4; do
			measure "$planned" "$width" "$attempt"
			if [ "$peak" -eq "$width" ]; then
				observed=1
				break
			fi
			printf 'RETRY mode=%s rows=%s lanes=%s max_workers=%s\n' "$mode" "$planned" "$width" "$peak"
		done
		[ "$observed" -eq 1 ] || { echo 'Expected concurrency was not observed' >&2; exit 1; }
	done
	sample_raw "$planned" window.after
	cmp -s "$work/window" "$work/window.after"
done
echo 'PASS matched fixed logd windows, authorized 1- and 2-worker polls, with adaptation and summaries enabled'
