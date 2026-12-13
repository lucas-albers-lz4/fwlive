#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Explicitly authorized disposable 25.12.5 QEMU guest only. No fixture is installed.
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=experiments/wan-enable-timing/guest-guard.sh
. "$SCRIPT_DIR/guest-guard.sh"
guest_preflight "${1:-}"
guest_snapshot
verify() {
	result=$?
	trap - EXIT
	if ! guest_verify; then
		echo 'FAIL guest firewall or network state changed' >&2
		exit 1
	fi
	echo 'PASS guest firewall/network config hashes and default delta unchanged' >&2
	exit "$result"
}
trap verify EXIT
trap 'exit 1' HUP INT TERM
samples=${FW1507_SAMPLES:-10}
case "$samples" in ''|*[!0-9]*) exit 2 ;; esac
[ "$samples" -ge 2 ] && [ "$samples" -le 30 ] || exit 2
printf 'sample revision fixture lock_cs enable_cs reload_cs locked_uci\n'
i=1
while [ "$i" -le "$samples" ]; do
	for revision in before after current; do
		for fixture in small quoted; do
			printf '%s %s %s ' "$i" "$revision" "$fixture"
			./guest-sample.sh --disposable-qemu "/tmp/fw1507/$revision.sh" "$fixture"
		done
	done
	i=$((i + 1))
done
