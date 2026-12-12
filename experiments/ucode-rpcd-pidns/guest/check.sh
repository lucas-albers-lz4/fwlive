#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run on the provisioned disposable OpenWrt guest under BusyBox ash.
set -eu

if [ "$#" -ne 1 ]; then
	echo "Usage: $0 {pair-timeout|restart|rpcd-timeout|client-timeout|rules-timeout|rules-restart}" >&2
	exit 2
fi
mode=$1
case "$mode" in
	pair-timeout|restart|rpcd-timeout|client-timeout|rules-timeout|rules-restart) ;;
	*) echo "Unknown check mode: $mode" >&2; exit 2 ;;
esac

cd /tmp/fw1500
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
	echo "FAIL $mode: $*" >&2
	exit 1
}

uptime_cs() {
	awk '{ printf "%.0f\n", $1 * 100 }' /proc/uptime
}

elapsed() {
	echo "$(( $(uptime_cs) - start ))"
}

poll_for() {
	local until
	until=$(( $(uptime_cs) + $1 ))
	shift
	while :; do
		"$@" && return 0
		[ "$(uptime_cs)" -lt "$until" ] || return 1
		ucode -e 'sleep(20)'
	done
}

query_count() {
	if [ -f queries ]; then
		wc -l < queries
	else
		echo 0
	fi
}

tree_for() {
	local name="$1" method="$2" child init reader ns
	for child in $(pidof "$name" || :); do
		init=$(awk '/^PPid:/{print $2}' "/proc/$child/status" 2>/dev/null) || continue
		reader=$(awk '/^PPid:/{print $2}' "/proc/$init/status" 2>/dev/null) || continue
		[ "$(readlink "/proc/$reader/exe")" = "$PWD/reader-$method" ] || continue
		[ "$(readlink "/proc/$init/exe")" = /usr/bin/ucode ] || continue
		[ "$(awk '/^NSpid:/{print $NF}' "/proc/$init/status")" = 1 ] || continue
		[ "$(awk '/^NSpid:/{print $NF}' "/proc/$child/status")" = 2 ] || continue
		ns=$(readlink "/proc/$child/ns/pid") || continue
		[ "$(readlink "/proc/$init/ns/pid")" = "$ns" ] || continue
		[ "$(readlink "/proc/$reader/ns/pid")" != "$ns" ] || continue
		echo "$ns $child $init $reader"
		return 0
	done
	return 1
}

ready() {
	nft_tree=$(tree_for nft "$nft_method") || return 1
	if [ "$pair" = 1 ]; then
		dns_tree=$(tree_for nslookup dns) || return 1
		[ "$(query_count)" -gt "$queries_before" ] || return 1
		[ "${nft_tree%% *}" != "${dns_tree%% *}" ] || return 1
	fi
}

tree_gone() {
	local ns="$1" pid file
	shift
	for pid in "$@"; do
		[ ! -e "/proc/$pid" ] || return 1
	done
	for file in /proc/[0-9]*/ns/pid; do
		[ "$(readlink "$file" 2>/dev/null || :)" != "$ns" ] || return 1
	done
}

all_gone() {
	# Each tree record holds the namespace ID followed by three numeric PIDs.
	# shellcheck disable=SC2086
	tree_gone $nft_tree || return 1
	if [ "$pair" = 1 ]; then
		# shellcheck disable=SC2086
		tree_gone $dns_tree || return 1
	fi
}

# Stamp each result before the parent waits, so one slow call cannot mask
# the other returning early.
call_probe() {
	local rc=0
	ubus -t "$client_timeout" call fw1500 "$2" >"$work/$1.out" 2>"$work/$1.err" || rc=$?
	elapsed >"$work/$1.cs"
	return "$rc"
}

expect_error() {
	local client="$1" name="$2" error="$3"
	if wait "$client"; then
		fail "$name unexpectedly succeeded"
	fi
	[ ! -s "$work/$name.out" ] || fail "$name returned partial stdout"
	grep -Fq "$error" "$work/$name.err" || fail "$name expected '$error': $(cat "$work/$name.err")"
	finished=$(cat "$work/$name.cs")
	echo "$name: $error and empty stdout at $finished cs"
	if [ "$mode" = pair-timeout ]; then
		[ "$finished" -ge 340 ] && [ "$finished" -lt 550 ] || fail "$name missed reader deadline window"
	fi
}

healthy() {
	local stock reply bytes
	reply=$(ubus -t 1 call fw1500 ok) || return 1
	bytes=$(printf '%s\n' "$reply" | jsonfilter -e '@.bytes') || return 1
	[ "${bytes:-0}" -gt 0 ] || return 1
	nft list ruleset > "$work/recovery.nft" || return 1
	stock=$(wc -c < "$work/recovery.nft")
	[ "$bytes" -eq "$stock" ] || return 1
	echo "healthy: $bytes bytes at $(elapsed) cs"
}

# Hold a read-only descriptor on the disposable guest's real config.
# The worker is unchanged. Its first UCI read must wait until interrupted.
rules_wait() {
	local tree gone before
	[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ] || fail "wrong guest"
	before=$(sha256sum /etc/config/firewall)
	exec 8</etc/config/firewall
	flock -n -x 8 || fail "firewall lock unavailable"
	client_timeout=8
	start=$(uptime_cs)
	call_probe rules rules 8<&- &
	client=$!
	# shellcheck disable=SC2329 # Invoked through poll_for.
	rules_ready() {
		tree=$(tree_for uci rules)
	}
	poll_for 100 rules_ready || fail "rules worker did not reach UCI"
	sleep 1
	[ "$(tree_for uci rules)" = "$tree" ] || fail "UCI did not stay blocked"
	echo "blocked rules tree: $tree at $(elapsed) cs"
	if [ "$mode" = rules-restart ]; then
		/etc/init.d/rpcd restart 8<&- || fail "rpcd restart failed"
	else
		expect_error "$client" rules 'No response'
		[ "$finished" -ge 490 ] && [ "$finished" -lt 700 ] || fail "missed five-second deadline"
	fi
	# shellcheck disable=SC2086 # Namespace and three numeric PIDs.
	poll_for 200 tree_gone $tree || fail "rules tree survived"
	gone=$(elapsed)
	if [ "$mode" = rules-restart ]; then
		[ "$gone" -lt 490 ] || fail "restart did not beat deadline"
	fi
	# A separate open must still conflict before we release our lock.
	if (flock -n -x 7) 7</etc/config/firewall; then fail "lock released early"; fi
	# Release the lock explicitly even if ash has saved a duplicate fd.
	flock -u 8 || fail "could not release firewall lock"
	exec 8<&-
	[ "$(sha256sum /etc/config/firewall)" = "$before" ] || fail "firewall changed"
	poll_for 250 healthy || fail "healthy probe failed"
	ubus -t 7 call fw1500 rules >"$work/recovered.json" || fail "rules did not recover"
	ucode ./rules-check.uc direct.json "$work/recovered.json"
	if [ "$mode" = rules-restart ]; then
		expect_error "$client" rules 'Request timed out'
	fi
	echo "PASS $mode: tree gone at $gone cs with lock still held"
}
case "$mode" in
	rules-timeout|rules-restart) rules_wait; exit 0 ;;
esac

pair=0
nft_method=nft
client_timeout=6
case "$mode" in
	pair-timeout|restart) pair=1 ;;
	rpcd-timeout) nft_method=long; client_timeout=40 ;;
	client-timeout) client_timeout=1 ;;
esac

report_memory() {
	local pid
	# The record contains the namespace ID, command, interpreter and reader.
	for pid in "$2" "$3" "$4"; do
		awk -v pid="$pid" '/^VmRSS:/ {print "pid=" pid, $0}' "/proc/$pid/status"
	done
}

start=$(uptime_cs)
if [ "$pair" = 1 ]; then
	queries_before=$(query_count)
fi
call_probe nft "$nft_method" &
nft_client=$!
if [ "$pair" = 1 ]; then
	call_probe dns dns &
	dns_client=$!
fi
poll_for 90 ready || fail "worker tree or DNS query did not become ready"
echo "nft: $nft_tree at $(elapsed) cs"
# shellcheck disable=SC2086 # Split the four fields from tree_for.
report_memory $nft_tree
if [ "$pair" = 1 ]; then
	echo "dns: $dns_tree at $(elapsed) cs"
	reply=$(ubus -t 1 call fw1500 ok) || fail "admission probe failed"
	[ "$(printf '%s\n' "$reply" | jsonfilter -e '@.busy')" = true ] || fail "third call did not return busy"
	echo "third call busy at $(elapsed) cs"
fi

case "$mode" in
	pair-timeout)
		sleep 2
		[ "$(tree_for nft nft)" = "$nft_tree" ] || fail "nft tree exited early"
		[ "$(tree_for nslookup dns)" = "$dns_tree" ] || fail "DNS tree exited early"
		expect_error "$nft_client" nft 'No response'
		expect_error "$dns_client" dns 'No response'
		;;
	restart)
		echo "rpcd restart at $(elapsed) cs"
		/etc/init.d/rpcd restart || fail "rpcd restart failed"
		;;
	rpcd-timeout)
		expect_error "$nft_client" nft 'No response'
		[ "$finished" -ge 2900 ] && [ "$finished" -lt 3900 ] || fail "error outside stock rpcd timeout window"
		;;
	client-timeout)
		expect_error "$nft_client" nft 'Request timed out'
		[ "$(tree_for nft nft)" = "$nft_tree" ] || fail "original nft tree did not outlive the client"
		echo "nft tree still alive at $(elapsed) cs"
		;;
esac

poll_for 400 all_gone || fail "worker PIDs or namespace members survived"
gone=$(elapsed)
echo "worker PIDs and namespace members gone by $gone cs"
if [ "$mode" = restart ]; then
	[ "$gone" -lt 350 ] || fail "cleanup did not beat the reader deadline"
elif [ "$mode" = rpcd-timeout ]; then
	[ "$gone" -lt 4500 ] || fail "cleanup did not beat the long reader deadline"
fi
poll_for 200 healthy || fail "healthy call did not match a fresh stock byte count"

if [ "$mode" = restart ]; then
	expect_error "$nft_client" nft 'Request timed out'
	expect_error "$dns_client" dns 'Request timed out'
fi
echo "PASS $mode: $(elapsed) cs total"
