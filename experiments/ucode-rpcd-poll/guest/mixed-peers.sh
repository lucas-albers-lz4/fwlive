#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Sourced by the disposable reply-memory fixture for the private peer object.

peer=/tmp/fw1504
peer_sink=''
peer_sink_start=''
peer_marker=0
peer_lock=0
rules_client=''
resolve_client=''
rules_release=''

mixed_release_lock() {
	if [ "$peer_lock" = 1 ]; then
		flock -u 8 || return 1
		exec 8<&-
		peer_lock=0
	fi
}

mixed_remove_marker() {
	if [ "$peer_marker" = 1 ]; then
		rm "$peer/silent" || return 1
		peer_marker=0
	fi
}

mixed_cleanup() {
	peer_status=0
	mixed_release_lock || peer_status=1
	if [ -n "$rules_release" ]; then wait "$rules_release" || peer_status=1; fi
	if [ -n "$rules_client" ]; then wait "$rules_client" || :; fi
	if [ -n "$resolve_client" ]; then wait "$resolve_client" || :; fi
	mixed_remove_marker || peer_status=1
	if [ -n "$peer_sink" ]; then
		if [ -z "$peer_sink_start" ]; then
			[ "$(readlink "/proc/$peer_sink/exe" 2>/dev/null)" = "$peer/fixture" ] || return 1
			peer_sink_start=$(proc_start "$peer_sink")
			[ -n "$peer_sink_start" ] || return 1
		fi
		if [ "$(proc_start "$peer_sink")" = "$peer_sink_start" ] && [ "$(proc_state "$peer_sink")" != Z ]; then
			[ "$(readlink "/proc/$peer_sink/exe" 2>/dev/null)" = "$peer/fixture" ] || return 1
			kill -TERM "$peer_sink" || return 1
			sink_stop=$(ticks)
			while [ "$(proc_start "$peer_sink")" = "$peer_sink_start" ] && [ "$(proc_state "$peer_sink")" != Z ]; do
				[ "$(( $(ticks) - sink_stop ))" -lt 100 ] || return 1
				ucode -e 'sleep(20)'
			done
		fi
		wait "$peer_sink" 2>/dev/null || :
	fi
	return "$peer_status"
}

mixed_rules_waiting() {
	for pid in $(pidof uci || :); do
		init=$(awk '/^PPid:/{print $2}' "/proc/$pid/status" 2>/dev/null) || continue
		reader=$(awk '/^PPid:/{print $2}' "/proc/$init/status" 2>/dev/null) || continue
		[ "$(readlink "/proc/$reader/exe" 2>/dev/null)" = "$peer/reader-rules" ] || continue
		[ "$(readlink "/proc/$init/exe" 2>/dev/null)" = /usr/bin/ucode ] || continue
		return 0
	done
	return 1
}

mixed_resolver_waiting() {
	[ -s "$mixed_work/queries" ] || return 1
	resolver_pid=$(pidof reader-resolve 2>/dev/null) || return 1
	case "$resolver_pid" in ''|*[!0-9]*) return 1 ;; esac
	[ "$(readlink "/proc/$resolver_pid/exe" 2>/dev/null)" = "$peer/reader-resolve" ] || return 1
	resolver_start=$(proc_start "$resolver_pid")
	[ -n "$resolver_start" ] || return 1
	for init in $(pidof ucode || :); do
		[ "$(awk '/^PPid:/{print $2}' "/proc/$init/status" 2>/dev/null)" = "$resolver_pid" ] || continue
		[ "$(awk '/^NSpid:/{print $NF}' "/proc/$init/status" 2>/dev/null)" = 1 ] || continue
		resolver_ns=$(readlink "/proc/$init/ns/pid") || continue
		return 0
	done
	return 1
}

mixed_slots_free() {
	(flock -n 9) 9<"$peer/slot-one" && (flock -n 9) 9<"$peer/slot-two"
}

mixed_peers_active() {
	mixed_rules_waiting && [ "$(proc_start "$resolver_pid")" = "$resolver_start" ] &&
		! (flock -n 9) 9<"$peer/slot-one" && ! (flock -n 9) 9<"$peer/slot-two"
}

mixed_resolve_known() {
	ubus -t 2 call fw1500shared resolve '{"addresses":["127.0.0.1","::1"]}'
}

mixed_prepare() {
	mixed_work=$1
	[ -f "$peer/fixture" ] && [ ! -L "$peer/fixture" ] && [ -x "$peer/fixture" ] || return 1
	absent "$peer/silent" || return 1
	ubus -t 2 call fw1500shared rules '{}' >"$mixed_work/rules.before"
	mixed_resolve_known >"$mixed_work/resolve.before"
	ucode -S -e '
		import { readfile } from "fs";
		const rules = json(readfile(ARGV[0]));
		const ptr = json(readfile(ARGV[1]));
		assert(!rules.error && type(rules.rules) == "object" && length(keys(rules.rules)) > 0);
		for (let addr in ["127.0.0.1", "::1"])
			assert(match(ptr?.names?.[addr] ?? "", /^localhost([.]lan)?$/));
	' "$mixed_work/rules.before" "$mixed_work/resolve.before"
	mixed_slots_free
	"$peer/fixture" sink >"$mixed_work/queries" &
	peer_sink=$!
	peer_sink_start=$(proc_start "$peer_sink")
	[ -n "$peer_sink_start" ]
	(set -C; : >"$peer/silent")
	peer_marker=1
}

mixed_start() {
	firewall_before=$(sha256sum /etc/config/firewall)
	exec 8</etc/config/firewall
	flock -n -x 8
	peer_lock=1
	ubus -t 7 call fw1500shared rules '{}' 8<&- >"$mixed_work/rules.concurrent" &
	rules_client=$!
	resolve_begin=$(ticks)
	(
		resolve_status=0
		ubus -t 7 call fw1500shared resolve \
			'{"addresses":["192.0.2.1","192.0.2.2","192.0.2.3","192.0.2.4","192.0.2.5","192.0.2.6"]}' \
			>"$mixed_work/resolve.concurrent" 2>"$mixed_work/resolve.error" || resolve_status=$?
		ticks >"$mixed_work/resolve.end"
		exit "$resolve_status"
	) 8<&- &
	resolve_client=$!
	until mixed_rules_waiting && mixed_resolver_waiting; do
		[ "$(( $(ticks) - resolve_begin ))" -lt 100 ]
		ucode -e 'sleep(20)'
	done
	# Release this open file description independently of poll completion.
	(
		gate_wait=$(ticks)
		until [ -f "$mixed_work/go" ]; do
			[ "$(( $(ticks) - gate_wait ))" -lt 100 ] || exit 1
			ucode -e 'sleep(20)'
		done
		sleep 1
		flock -u 8
	) &
	rules_release=$!
}

mixed_finish() {
	[ "$(proc_start "$1")" = "$2" ]
	wait "$rules_release"
	rules_release=''
	mixed_release_lock
	wait "$rules_client"
	rules_client=''
	if wait "$resolve_client"; then
		resolve_client=''
		echo 'Expected the silent resolver to reach its deadline' >&2
		return 1
	fi
	resolve_client=''
	[ ! -s "$mixed_work/resolve.concurrent" ]
	grep -q 'No response' "$mixed_work/resolve.error"
	resolve_elapsed=$(( $(cat "$mixed_work/resolve.end") - resolve_begin ))
	[ "$resolve_elapsed" -ge 285 ]
	[ "$resolve_elapsed" -lt 400 ]
	[ "$(proc_start "$resolver_pid")" != "$resolver_start" ]
	for namespace in /proc/[0-9]*/ns/pid; do
		[ "$(readlink "$namespace" 2>/dev/null || :)" != "$resolver_ns" ] || return 1
	done
	mixed_remove_marker
	mixed_resolve_known >"$mixed_work/resolve.after"
	cmp -s "$mixed_work/resolve.before" "$mixed_work/resolve.after"
	cmp -s "$mixed_work/rules.before" "$mixed_work/rules.concurrent"
	mixed_slots_free
	[ "$(proc_start "$1")" = "$2" ]
	[ "$firewall_before" = "$(sha256sum /etc/config/firewall)" ]
	printf 'PEER resolver_timeout_cs=%s resolver_queries=%s\n' "$resolve_elapsed" "$(wc -l <"$mixed_work/queries")"
}
