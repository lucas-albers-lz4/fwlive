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
	if [ ! -f "$admission_dir/admission-gate" ] || [ -L "$admission_dir/admission-gate" ]; then
		printf '%s\n' '{"log":[],"error":"poll_admission_unavailable"}'
		return 0
	fi
	command exec 7<"$admission_dir/admission-gate"
	if ! flock -n -s 7 || [ -e /var/run/fwlive-poll-runtime.retiring ]; then
		exec 7<&-
		printf '%s\n' '{"log":[],"error":"poll_busy"}'
		return 0
	fi
	for slot in "$admission_dir/slot-one" "$admission_dir/slot-two"; do
		if ! poll_open_admission_slot "$slot"; then
			exec 7<&-
			printf '%s\n' '{"log":[],"error":"poll_admission_unavailable"}'
			return 0
		fi
		if flock -n -x 6; then
			# The owner and its direct exec workers carry the descriptor until exit.
			# Do not unlock while a worker still owns a copy.
			exec 7<&-
			fetch_firewall_logs "$@"
			return $?
		fi
	done
	exec 7<&-
	printf '%s\n' '{"log":[],"error":"poll_busy"}'
}
