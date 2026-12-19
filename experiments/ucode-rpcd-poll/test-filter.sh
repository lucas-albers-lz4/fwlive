#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
here=$(dirname "$(realpath "$0")")
root=$(git -C "$here" rev-parse --show-toplevel)
work=$1
shift
worker=( "$@" -S "$here/filter-stdin.uc" )
filter=( "${worker[@]}" "$work/spec.json" )
fixtures="$root/tests/fixtures"
libexec="$root/openwrt-feed/luci-app-fwlive/root/usr/libexec"
installed=( "$@" -S "$root/openwrt-feed/fwlive-poll-runtime/files/poll-filter-worker.uc" )
python3 "$here/test-filter-rows.py" "${installed[@]}"
classify=( env LC_ALL=C awk -v MODE=json_reply -f "$libexec/fwlive-is-firewall-event.awk" )
failure='{"log":[],"error":"filter_failed"}'
export FWLIVE_SUMMARY

expect_failure() {
	local status=0
	"$@" > "$work/filter-reply" 2> "$work/filter-stderr" || status=$?
	test "$status" -eq 1
	test ! -s "$work/filter-stderr"
	printf '%s' "$failure" | cmp - "$work/filter-reply"
}

for FWLIVE_SUMMARY in 0 1; do
	for fixture in logread-mixed.json logread-2000.json logread-iptables.json logread-parser-kv.json logread-tcp-flags.json; do
		"${filter[@]}" < "$fixtures/$fixture" > "$work/filter-reply"
		"${installed[@]}" 2000 "$FWLIVE_SUMMARY" < "$fixtures/$fixture" | cmp - "$work/filter-reply"
		case "$(< "$work/filter-reply")" in
			'{"log":['*'],"messages_received":'[0-9]*'}') ;;
			*) printf 'unexpected shell merge delimiters in %s\n' "$fixture" >&2; exit 1 ;;
		esac
		jq -cj . "$work/filter-reply" | cmp - "$work/filter-reply"
		jq -c '.log[]' "$fixtures/$fixture" | "${classify[@]}" -v SUMMARY="$FWLIVE_SUMMARY" | jq -S . > "$work/filter-baseline"
		jq -S . "$work/filter-reply" > "$work/filter-normalized"
		diff -u "$work/filter-baseline" "$work/filter-normalized"
	done
	printf '%s' '{"log":[],"messages_received":0}' > "$work/filter-empty"
	"${filter[@]}" <<< '{"log":[]}' | cmp - "$work/filter-empty"
	printf '%s' '{"log":[],"messages_received":1}' > "$work/filter-empty"
	"${filter[@]}" <<< '{"log":[{"msg":"dnsmasq: no match"}]}' | cmp - "$work/filter-empty"
done

# Use the shipped merger to append its fields without a duplicate count.
# shellcheck source=/dev/null
source "$libexec/fwlive-adaptive-cap.sh"
export FWLIVE_ADAPTIVE=1 FWLIVE_ADAPTIVE_OFF_FILE="$work/filter-adaptive-off"
body=$("${filter[@]}" < "$fixtures/logread-mixed.json")
fwlive_adaptive_merge_reply "$body" 0 50 0 0 1 | jq -e '
	.messages_received == 8 and .effective_limit == 50 and .adaptive == 1 and .truncated == 0 and has("summary")
' >/dev/null

# Preserve escaped message contents, typed metadata, and received order.
# Nested unknown fields cannot influence classification or reach the reply.
jq -cn '
	["fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP \"a  b\" \\c\né", "kernel: IN=wan SRC=198.51.100.2 DST=192.0.2.1"] as $messages |
	{log:[{msg:"dnsmasq: unrelated",nested:{msg:$messages[0]}}, {msg:$messages[0],id:2,priority:4,source:0,time:1717675750123,nested:"discard"}, {msg:$messages[1],id:1}]}
' > "$work/filter-stream"
"${filter[@]}" < "$work/filter-stream" > "$work/filter-reply"
jq -e --slurpfile input "$work/filter-stream" '
	.messages_received == 3 and .log == ($input[0].log[1:] | map(del(.nested)))
' "$work/filter-reply" >/dev/null

# The AWK encoder uses six bytes per DEL in its 1 KiB summary budget.
jq -cn '{log:[range(3) | {msg: ("fw4: DROP IN=wan SRC=" + ("\u007f" * 54) + tostring)}]}' > "$work/filter-stream"
jq -c '.log[]' "$work/filter-stream" | "${classify[@]}" -v SUMMARY=1 | jq -S . > "$work/filter-baseline"
"${installed[@]}" 3 1 < "$work/filter-stream" | jq -S . > "$work/filter-normalized"
jq -e '.summary.truncated == true' "$work/filter-baseline" >/dev/null
diff -u "$work/filter-baseline" "$work/filter-normalized"

FWLIVE_SUMMARY=0
for invalid in '' '{' '{}' '{"log":{}}' '{"log":[{"msg":"fw4: DROP"},null]}' \
	'{"log":[{"msg":"a\u0000b"}]}' '{"log":[{"msg":"x","id":"file:1"}]}' '{"log":[]} extra'; do
	expect_failure "${filter[@]}" <<< "$invalid"
done
printf '%s\0' '{"log":[]}' > "$work/filter-stream"
expect_failure "${filter[@]}" < "$work/filter-stream"
expect_failure "${worker[@]}" "$work/missing-spec.json" <<< '{"log":[]}'
expect_failure "${worker[@]}" spec.json <<< '{"log":[]}'
printf '%s' '{}' > "$work/filter-invalid-spec.json"
expect_failure "${worker[@]}" "$work/filter-invalid-spec.json" <<< '{"log":[]}'
FWLIVE_SUMMARY=invalid expect_failure "${filter[@]}" <<< '{"log":[]}'

jq -cn '{log:[range(2001) | {msg:""}]}' > "$work/filter-stream"
expect_failure "${filter[@]}" < "$work/filter-stream"
printf '{"log":[{"msg":"%1024s"}]}' '' | "${filter[@]}" | cmp - "$work/filter-empty"
printf '{"log":[{"msg":"%1025s"}]}' '' > "$work/filter-stream"
expect_failure "${filter[@]}" < "$work/filter-stream"
"${installed[@]}" 1 0 < "$work/filter-stream" | cmp - "$work/filter-empty"

# The guarded caller passes the admitted window to the installed worker.
printf '%s' '{"log":[{"msg":"one"},{"msg":"two"}]}' > "$work/filter-stream"
if "${installed[@]}" 1 0 < "$work/filter-stream" > "$work/filter-reply"; then
	printf '%s\n' 'installed filter accepted more rows than the admitted window' >&2
	exit 1
fi
test ! -s "$work/filter-reply"
if [[ -c /dev/full ]]; then
	if "${installed[@]}" 50 0 <<< '{"log":[]}' > /dev/full; then
		printf '%s\n' 'installed filter returned success after a failed stdout flush' >&2
		exit 1
	fi
fi

printf '%4194294s%s' '' '{"log":[]}' > "$work/filter-stream"
test "$(wc -c < "$work/filter-stream")" -eq 4194304
printf '%s' '{"log":[],"messages_received":0}' > "$work/filter-empty"
"${filter[@]}" < "$work/filter-stream" | cmp - "$work/filter-empty"
printf ' ' >> "$work/filter-stream"
expect_failure "${filter[@]}" < "$work/filter-stream"

# Compact JSON escapes these controls to six bytes while each log message
# still fits in the native byte limit. The input remains under 4 MiB.
padded_batch() {
	jq -cnj --argjson pad "$1" '
		"fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP " as $packet |
		($packet + ("\u0001" * 338)) as $message |
		{log: ([range(1999) | {msg:$message}] + [{msg: ($message + ("x" * $pad))}])}
	' > "$work/filter-stream"
}
padded_batch 0
room=$((4194304 - $("${filter[@]}" < "$work/filter-stream" | wc -c)))
(( room > 0 && room < 600 ))
padded_batch "$room"
"${filter[@]}" < "$work/filter-stream" > "$work/filter-reply"
test "$(wc -c < "$work/filter-reply")" -eq 4194304
jq -e '.messages_received == 2000 and (.log | length) == 2000' "$work/filter-reply" >/dev/null
padded_batch "$((room + 1))"
test "$(wc -c < "$work/filter-stream")" -lt 4194304
expect_failure "${filter[@]}" < "$work/filter-stream"
printf '%s\n' 'PASS executable shell filter parity, atomic rejection and byte boundaries'
