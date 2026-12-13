#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Sourced by the disposable installed-owner overlay after poll authorization.

poll_open_admission_slot() {
	[ -f "$1" ] && [ ! -L "$1" ] && command exec 6<"$1"
}

poll_admitted_fetch() {
	local admission_dir="$1" slot
	shift
	for slot in "$admission_dir/slot-one" "$admission_dir/slot-two"; do
		if ! poll_open_admission_slot "$slot"; then
			printf '%s\n' '{"log":[],"error":"poll_admission_unavailable"}'
			return 0
		fi
		if flock -n -x 6; then
			# The owner and its direct exec workers carry the descriptor until exit.
			# Do not unlock while a worker still owns a copy.
			fetch_firewall_logs "$@"
			return $?
		fi
	done
	printf '%s\n' '{"log":[],"error":"poll_busy"}'
}
