#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Standalone measurements on the disposable guest. No rpcd restart.
set -eu
cd /tmp/fw1500
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Exact cap, then a one-byte overflow. Use files so a pipeline cannot mask
# the producer's exit status. The direct fixture is absent from the plugin.
FW1500_EXTRA=0 ./reader-limit >"$work/accepted"
[ "$(wc -c < "$work/accepted")" -eq 4194304 ]
rc=0
FW1500_EXTRA=1 ./reader-limit >"$work/rejected" || rc=$?
[ "$rc" -eq 126 ] && [ ! -s "$work/rejected" ] || exit 1
echo 'PASS 4 MiB accepted, one extra byte rejected with empty stdout'

# Same script and fixed arguments in both cases. No ubus or admission lock.
batch() {
	label=$1
	shift
	# shellcheck disable=SC2016 # The child shell expands its own argv.
	/usr/bin/time -f "$label wall_s=%e user_s=%U sys_s=%S maxrss_KiB=%M" \
		sh -ec 'i=0; while [ "$i" -lt 100 ]; do "$@" >/dev/null; i=$((i+1)); done' sh "$@"
}
for round in 1 2 3 4 5; do
	echo "Batch $round (100 calls per path)"
	batch direct ./ok.uc list ruleset
	batch supervised ./reader-ok
	batch rules-direct ./rules.uc
	batch rules-supervised ./reader-rules
done
