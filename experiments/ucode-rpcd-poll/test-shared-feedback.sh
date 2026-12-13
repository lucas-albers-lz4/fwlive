#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Invoked under timeout by test-contract.sh with its private fixture directory.
set -euo pipefail
umask 077
here=$(dirname "$(realpath "$0")")
work=$1
shift
worker=( "$@" -S -- "$here/poll-stdin.uc" "$work/spec.json" )
dir="$work/feedback"
mkdir "$dir"
printf null > "$dir/state"
: > "$dir/lock"
printf '{"log":[]}' > "$dir/empty"
printf '{"log":[{"msg":"ok"},null]}' > "$dir/bad"
printf '{"addresses":[500],"disabled":true,"duration_ms":0}' > "$dir/request"

poll() {
	"${worker[@]}" "$1" --shared "$dir" "$2" < "$dir/request" > "$dir/reply" 2> "$dir/status"
}
verify() {
	grep -Fxq "$1" "$dir/status"
	jq -e "$2" "$dir/reply" >/dev/null
}

# Opening the FIFO for writing returns only when worker A has planned and
# opened the read end. Leave A blocked in its log read until B completes.
mkfifo "$dir/held"
"${worker[@]}" "$dir/held" --shared "$dir" 100 < "$dir/request" > "$dir/late" 2> "$dir/late.status" &
late=$!
exec 7>"$dir/held"
# Capture a reader of the original inode before publishing the next state.
exec 8<"$dir/state"
poll "$dir/empty" 900
verify published '.adaptive == 1 and .effective_limit == 500 and .truncated == 0'
[[ $(cat <&8) == null ]]
exec 8<&-
jq -e '.bucket == "hot" and .limit == 250 and .recovery_limit == 277' "$dir/state" >/dev/null
cp "$dir/state" "$dir/hot"
cat "$dir/empty" >&7
exec 7>&-
wait "$late"
grep -Fxq unchanged "$dir/late.status"
jq -e '.effective_limit == 500 and .truncated == 0' "$dir/late" >/dev/null
cmp "$dir/hot" "$dir/state"

# Neither failed samples nor a missing clock should clear the hot decision.
for failure in missing bad; do
	poll "$dir/$failure" 100
	[[ ! -s "$dir/status" ]]
	jq -e '. == {error:"poll_read_failed",log:[]}' "$dir/reply" >/dev/null
	cmp "$dir/hot" "$dir/state"
done
# The parent leaves a payload one byte over its reply budget.
poll "$work/log.json" 100
[[ ! -s "$dir/status" ]]
jq -e '. == {error:"poll_reply_too_large",log:[]}' "$dir/reply" >/dev/null
cmp "$dir/hot" "$dir/state"
poll "$dir/empty" none
verify no-clock '.effective_limit == 250 and .shed.level == "hot"'
cmp "$dir/hot" "$dir/state"

# A publication failure must preserve both the reply and the old state.
mkdir "$dir/state.new"
poll "$dir/empty" 100
verify unavailable '.effective_limit == 250 and .shed.level == "hot"'
cmp "$dir/hot" "$dir/state"
rmdir "$dir/state.new"

# Model a writer exiting between its first write and the atomic rename.
printf '{"partial":' > "$dir/state.new"
# Skip feedback on lock contention. Still serve the snapshot and release
# the lock before the next invocation. Fail the suite if the worker hangs.
(
	flock -n 9
	poll "$dir/empty" 100 9>&-
	verify busy '.effective_limit == 250 and .shed.level == "hot"'
) 9<>"$dir/lock"
cmp "$dir/hot" "$dir/state"
[[ $(cat "$dir/state.new") == '{"partial":' ]]

# Compare the exact successful disabled fields with the shipped merge helper.
helper="$here/../../openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh"
FWLIVE_ADAPTIVE=0 FWLIVE_ADAPTIVE_STATE_FILE="$dir/state" busybox ash -e -s "$helper" <<'ASH' > "$dir/expected"
. "$1"
[ "$(fwlive_adaptive_plan 500 1)" = '500 0 off' ]
fwlive_adaptive_merge_reply '{"log":[],"messages_received":0}' 0 500 0 0 1
ASH
"${worker[@]}" "$dir/empty" --disabled < "$dir/request" > "$dir/reply"
jq -e --slurpfile expected "$dir/expected" '. == $expected[0] and .adaptive == 0' "$dir/reply" >/dev/null
jq -cn '{log:[range(500) | {msg:"other"}]}' > "$dir/full"
"${worker[@]}" "$dir/full" --disabled < "$dir/request" |
	jq -e '. == {adaptive:0,log:[],messages_received:500}' >/dev/null
cmp "$dir/hot" "$dir/state"

# The first successful update reclaims the orphan while holding the lock.
poll "$dir/empty" 100
verify published '.effective_limit == 250 and .shed.level == "hot"'
[[ ! -e "$dir/state.new" ]]
poll "$dir/empty" 100
verify published '.effective_limit == 277 and .truncated == 1 and (has("shed") | not)'
poll "$dir/empty" 100
verify published '.effective_limit == 500 and .truncated == 0 and (has("shed") | not)'
[[ ! -e "$dir/state.new" ]]
echo 'PASS independent poll workers, atomic feedback, overlap, contention, disabled mode and hot recovery'

printf null > "$dir/state"
# A byte cap alone cannot finish a read whose producer never sends EOF.
# The host supervisor owns the deadline. Keep the FIFO open even after
# sending valid JSON, so an early reply would publish a bogus fast sample.
timeout --foreground -k 1 3 "${worker[@]}" "$dir/held" --shared "$dir" 100 \
	< "$dir/request" > "$dir/stalled" 2> "$dir/stalled.status" &
supervisor=$!
exec 7>"$dir/held"
cat "$dir/empty" >&7
# Planning must not pin the feedback lock. A peer can still publish while
# this worker waits for EOF. Give the peer no copy of the FIFO writer.
poll "$dir/empty" 901 7>&-
verify published '.effective_limit == 500 and .truncated == 0'
jq -e '.duration_ms == 901 and .bucket == "hot" and .limit == 250' "$dir/state" >/dev/null
cp "$dir/state" "$dir/before-timeout"
jobs -pr > "$dir/active"
grep -Fxq "$supervisor" "$dir/active"
rc=0
wait "$supervisor" || rc=$?
exec 7>&-
[[ $rc == 124 && ! -s "$dir/stalled" && ! -s "$dir/stalled.status" ]]
cmp "$dir/before-timeout" "$dir/state"
[[ ! -e "$dir/state.new" ]]
poll "$dir/empty" 100
verify published '.effective_limit == 250 and .shed.level == "hot"'
jq -e '.duration_ms == 100' "$dir/state" >/dev/null
echo 'PASS stalled log deadline, concurrent publication and recovery'

# A real monotonic sample. Start the delay only after the worker opens the
# FIFO. Do not assume any upper bound on scheduler latency or the next poll.
printf null > "$dir/state"
"${worker[@]}" "$dir/held" --shared "$dir" measured < "$dir/request" > "$dir/reply" 2> "$dir/status" &
timed=$!
exec 7>"$dir/held"
sleep 1
cat "$dir/empty" >&7
exec 7>&-
wait "$timed"
verify published '.effective_limit == 500 and .truncated == 0'
jq -e '.duration_ms >= 990 and .duration_ms % 10 == 0 and .bucket == "hot" and .limit == 250' "$dir/state" >/dev/null
cp "$dir/state" "$dir/measured"
for failure in missing bad; do
	poll "$dir/$failure" measured
	[[ ! -s "$dir/status" ]]
	jq -e '. == {error:"poll_read_failed",log:[]}' "$dir/reply" >/dev/null
	cmp "$dir/measured" "$dir/state"
done
poll "$work/log.json" measured
[[ ! -s "$dir/status" ]]
jq -e '. == {error:"poll_reply_too_large",log:[]}' "$dir/reply" >/dev/null
cmp "$dir/measured" "$dir/state"
poll "$dir/empty" measured
verify published '.effective_limit == 250 and .truncated == 1 and .shed.level == "hot"'
echo 'PASS measured monotonic poll delay, failed reads and retained hot plan across workers'

# A bad initial snapshot must stop the worker before it emits a sample.
# Use valid JSON plus whitespace so the byte cap alone rejects the last case.
printf '%1024s' "$(cat "$dir/hot")" > "$dir/state"
poll "$dir/empty" none
verify no-clock '.effective_limit == 250 and .shed.level == "hot"'
for invalid in oversized malformed invalid-limit; do
	case "$invalid" in
		oversized) printf ' ' >> "$dir/state" ;;
		malformed) printf '{"limit":' > "$dir/state" ;;
		invalid-limit) jq '.limit = 0' "$dir/hot" > "$dir/state" ;;
	esac
	cp "$dir/state" "$dir/original"
	if poll "$dir/empty" 100; then
		echo "FAIL accepted $invalid initial state" >&2
		exit 1
	fi
	[[ ! -s "$dir/reply" && ! -e "$dir/state.new" ]]
	cmp "$dir/original" "$dir/state"
done
echo 'PASS initial state byte boundary and rejection without publication'
