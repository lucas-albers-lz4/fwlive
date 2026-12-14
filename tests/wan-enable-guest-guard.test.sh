#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Host-only rejection checks: no guest operations, helper sourcing or temp work.
set -eu
ROOT=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# BusyBox may dispatch applets ahead of PATH. Define the probes inside
# the child and set its $0 to the entry point so sibling sourcing still works.
run_entry() {
	sh -c '
		id() { : > "$GUARD_ID"; printf "1000\n"; }
		cat() { : > "$GUARD_UNEXPECTED"; exit 1; }
		mktemp() { : > "$GUARD_UNEXPECTED"; exit 1; }
		. "$0"
	' "$@"
}
printf ': > "%s"\n' "$work/sourced" > "$work/helper"
export GUARD_UNEXPECTED="$work/created"
for script in guest-run.sh guest-sample.sh guest-contention.sh; do
	entry="$ROOT/experiments/wan-enable-timing/$script"
	export GUARD_ID="$work/$script.id"
	status=0
	run_entry "$entry" "$work/helper" small >/dev/null 2>&1 || status=$?
	[ "$status" = 2 ] && [ ! -e "$GUARD_ID" ] || {
		echo "FAIL: $script must require opt-in before checking uid" >&2; exit 1;
	}
	status=0
	run_entry "$entry" --disposable-qemu "$work/helper" small >/dev/null 2>&1 || status=$?
	[ "$status" = 1 ] && [ -e "$GUARD_ID" ] || {
		echo "FAIL: $script must reject a non-root host" >&2; exit 1;
	}
	[ ! -e "$work/created" ] && [ ! -e "$work/sourced" ] || {
		echo "FAIL: $script acted before refusing" >&2; exit 1;
	}
done
echo 'PASS guest timing entry points refuse without opt-in or root before setup'
