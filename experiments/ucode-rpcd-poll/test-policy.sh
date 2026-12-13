#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
here=$(dirname "$(realpath "$0")")
root=$(git -C "$here" rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ucode=( "${UCODE_BIN:-ucode}" )
if [[ -n "${UCODE_MODULE_DIR:-}" ]]; then
	ucode+=( -L "$UCODE_MODULE_DIR" )
fi

# Each line starts a request with its requested size and elapsed ms, or
# completes the previously deferred request. Include odd sizes for rounding.
{
	for ms in 0 99 100 199 200 500 501 800 801 20000; do
		for size in 1 99 501 2000; do
			printf 'reset\n%s %s\n2000 %s\n2000 100\n' "$size" "$ms" "$ms"
		done
	done
	# Hot recovery, failed samples, short reads and a slow second probe.
	printf '%s\n' reset '2000 900' '2000 fail' '10 1' '2000 499' '2000 1' '2000 0' '2000 0' '2000 0'
	# Stale healthy and warm completions, then late hot feedback.
	for ms in 100 600 801 10000; do
		printf '%s\n' reset '2000 defer' '2000 900' "finish $ms" '2000 100' '2000 100'
	done
	printf '%s\n' reset '2000 900' '250 defer' '2000 100' 'finish 100' '2000 100'
	# Mirror tests/fixtures/adaptive-overlap.sh. A late warm result after
	# growth and a late cool result after halving must preserve the phase.
	printf '%s\n' reset '2000 900' '2000 defer' '2000 150' 'finish 600'
	printf '%s\n' reset '2000 900' '2000 150' '2000 defer' '2000 600' 'finish 150' '2000 600'
	# A late hot result cannot relax the newer 250-row recovery estimate.
	printf '%s\n' reset '2000 defer' '2000 900' '2000 500' 'finish 900' '2000 150' '2000 150'
	printf '%s\n' reset '2000 40' '400 800'
	printf '%s\n' reset '2000 40' '100 900' '100 100' '100 100'
	# At a retained cool cap, 500 ms holds 250 rows and 501 halves to 125.
	for ms in 500 501; do
		printf '%s\n' reset '2000 100' "2000 $ms"
	done
} > "$work/trace"

# Keep the actual shell planner and record logic. Isolate its state from
# the host and compare the serialized decisions after each event.
FWLIVE_ADAPTIVE=1 FWLIVE_ADAPTIVE_OFF_FILE="$work/off" FWLIVE_ADAPTIVE_STATE_FILE="$work/state" \
	POLL_LINES_MAX=2000 busybox ash -e -s "$root/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh" "$work/trace" <<'ASH' > "$work/shell"
. "$1"
trace=$2
while read -r size duration; do
	case "$size" in
		reset) rm -f "$FWLIVE_ADAPTIVE_STATE_FILE" ;;
		finish) fwlive_adaptive_record "$duration" "$held_lines" "$held_cap" ;;
		*)
			set -- $(fwlive_adaptive_plan "$size" 1)
			printf '%s %s %s\n' "$1" "$2" "$4"
			case "$duration" in
				defer) held_lines=$1; held_cap=$4 ;;
				fail) ;;
				*) fwlive_adaptive_record "$duration" "$1" "$4" ;;
			esac ;;
	esac
	if [ -f "$FWLIVE_ADAPTIVE_STATE_FILE" ]; then
		cat "$FWLIVE_ADAPTIVE_STATE_FILE"
	else
		echo null
	fi
done < "$trace"
ASH
"${ucode[@]}" -S "$here/test-policy.uc" "$work/trace" > "$work/native"
normalize() {
	jq -RcS 'if startswith("{") then fromjson else . end' "$1"
}
normalize "$work/shell" > "$work/expected"
normalize "$work/native" > "$work/actual"
diff -u "$work/expected" "$work/actual"
printf 'PASS native adaptive policy and shell parity across %d events\n' "$(wc -l < "$work/trace")"
