#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Sourced by the private installed companion after stock rpcd authorization.

lab_method_failure() {
	case "$1" in
		rules) printf '{"backend":"unknown","rules":{},"targets":{},"target_folds":{},"truncated":false,"error":"rules_unavailable"}\n' ;;
		resolve) printf '{"names":{},"error":"resolve_unavailable"}\n' ;;
	esac
}

lab_admit_peer() {
	local slot
	for slot in /usr/libexec/fwlive-poll-lab/peers/slot-one /usr/libexec/fwlive-poll-lab/peers/slot-two; do
		[ -f "$slot" ] && [ ! -L "$slot" ] && command exec 6<"$slot" || return 1
		if flock -n -x 6; then return 0; fi
	done
	return 1
}

lab_run_peer() {
	local method="$1" reply status=0
	if [ "$method" = resolve ] && fwlive_adaptive_is_hot; then
		printf '{"names":{},"disabled":"load"}\n'
		return 0
	fi
	if ! lab_admit_peer; then
		lab_method_failure "$method"
		return 0
	fi
	case "$method" in
		rules)
			if [ -f /usr/libexec/fwlive-poll-lab/peers/omit-nft ]; then
				reply=$(PATH="/usr/libexec/fwlive-poll-lab/peers/failure-bin:$PATH" exec /usr/libexec/fwlive-poll-lab/peers/reader-rules) || status=$?
			else
				reply=$(exec /usr/libexec/fwlive-poll-lab/peers/reader-rules) || status=$?
			fi
			;;
		resolve) reply=$(exec /usr/libexec/fwlive-poll-lab/peers/reader-resolve) || status=$? ;;
		*) return 1 ;;
	esac
	if [ "$method" = rules ] && [ "$status" = 124 ]; then
		return "$status"
	fi
	if [ "$status" = 0 ] && [ -n "$reply" ]; then
		printf '%s\n' "$reply"
	else
		lab_method_failure "$method"
	fi
}
