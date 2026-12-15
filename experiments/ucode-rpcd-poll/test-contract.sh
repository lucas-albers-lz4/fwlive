#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
here=$(dirname "$(realpath "$0")")
root=$(git -C "$here" rev-parse --show-toplevel)
fixtures="$root/tests/fixtures"
classifier="$root/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-is-firewall-event.awk"
ucode=( "${UCODE_BIN:-ucode}" )
if [[ -n "${UCODE_MODULE_DIR:-}" ]]; then
	ucode+=( -L "$UCODE_MODULE_DIR" )
fi
runner=( "${ucode[@]}" -S "$here/test-contract.uc" )
"${ucode[@]}" -S "$here/test-role-contract.uc" "$root/openwrt-feed/luci-app-fwlive/root/usr/share/rpcd/acl.d/luci-app-fwlive.json"
"${ucode[@]}" -S -e '
	const window = loadfile(ARGV[0], { raw_mode: true })();
	for (let pair in [
		[null, 50], [[""], 50], [[0], 50], [[true], 1], [[false], 50], [[5.0], 50],
		[["0200"], 200], [[-300], 50], [[2001], 2000], [{"1": "40"}, 40], ["90", 50],
		[["100\n"], 100], [["501" + chr(0) + "tail"], 501], [["99999999999999999999"], 2000],
		[json("[1000000000000000000000000000]"), 2000]
	])
		assert(window(pair[0]) === pair[1], sprintf("%J", [pair[0], window(pair[0]), pair[1]]));
' "$root/openwrt-feed/luci-app-fwlive/current/poll-window.uc"
classify=( env LC_ALL=C awk -v MODE=json_reply -v SUMMARY=1 -f "$classifier" )
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sh "$here/guest/bundle.sh" | tar -xOf - spec.json > "$work/spec.json"
bash "$here/test-filter.sh" "$work" "${ucode[@]}"
if [[ "$(uname -s)" == Linux && -x /bin/busybox ]]; then
	python3 "$here/test-reply-budget.py" "${ucode[@]}"
	if command -v cc >/dev/null 2>&1; then
		python3 "$here/owner/test-guard.py"
	else
		printf '%s\n' 'SKIP: owner guard test requires a C compiler' >&2
	fi
else
	printf '%s\n' 'SKIP: reply budget test requires Linux and /bin/busybox' >&2
fi

"${ucode[@]}" -S "$here/test-dispatch.uc"
"${ucode[@]}" -S "$here/test-feedback.uc"
"${ucode[@]}" -S "$here/test-render.uc" "$work/spec.json"
"${ucode[@]}" -S "$here/test-adapter.uc" "$work/spec.json"
adapter=( "${ucode[@]}" -S "$here/poll-stdin.uc" "$work/spec.json" "$work/log.json" )
request='{"addresses":["1"]}'
# Both streams carry valid JSON at the limit and valid JSON plus one space.
printf '%4194294s%s' '' '{"log":[]}' > "$work/log.json"
printf '%16384s' "$request" | "${adapter[@]}" | jq -e '.messages_received == 0 and .effective_limit == 1' >/dev/null
printf '%16384s ' "$request" | "${adapter[@]}" | jq -e '. == {error:"poll_invalid_request",log:[]}' >/dev/null
printf ' ' >> "$work/log.json"
printf '%s' "$request" | "${adapter[@]}" | jq -e '. == {error:"poll_read_failed",log:[]}' >/dev/null
printf '%s' '{"log":[{"msg":"a"},{"msg":"b"}]}' > "$work/log.json"
printf '%s' "$request" | "${adapter[@]}" | jq -e '. == {error:"poll_read_failed",log:[]}' >/dev/null

# Fill the serialized payload to its exact cap, including the adaptive fields.
printf '%s' '{}' > "$work/request.json"
padded_batch() {
	jq -cn --argjson pad "$1" '
		"fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP " as $packet |
		{log: ([range(34) | {msg: ($packet + ("\"" * 915))}] + [{msg: ($packet + ("x" * $pad))}])}
	' > "$work/log.json"
}
padded_batch 0
room=$((65536 - $("${adapter[@]}" < "$work/request.json" | wc -c)))
(( room > 0 && room < 960 ))
padded_batch "$room"
"${adapter[@]}" < "$work/request.json" > "$work/payload"
test "$(wc -c < "$work/payload")" -eq 65536
jq -e '.messages_received == 35 and (.log | length) == 35' "$work/payload" >/dev/null
padded_batch "$((room + 1))"
"${adapter[@]}" < "$work/request.json" | jq -e '. == {error:"poll_reply_too_large",log:[]}' >/dev/null
printf '%s\n' 'PASS executable poll request, log stream and serialized reply boundaries'
timeout 15 bash "$here/test-shared-feedback.sh" "$work" "${ucode[@]}"

# Guest fetch durations use centiseconds. Exercise a second boundary
# and ensure an invalid timestamp cannot appear as a fast sample.
verify=( "${ucode[@]}" -S "$here/guest/verify.uc" both forwarding )
sample='{"result":[0,{"log":[],"messages_received":0,"adaptive":1,"effective_limit":50,"truncated":0}]}'
"${verify[@]}" 99.99 100.01 <<< "$sample" | grep -qx 'sample received=0 selected=0 forwarding=0 hot=0 fetch_ms=20'
for end in 99.98 100.1; do
	if "${verify[@]}" 99.99 "$end" <<< "$sample" > /dev/null 2>&1; then
		echo "FAIL accepted invalid guest end time $end" >&2
		exit 1
	fi
done

# The delayed logd check requires an explicit read error in its timing
# window. An immediate rejection, late response or partial data must fail.
deadline=( "${ucode[@]}" -S "$here/guest/verify.uc" both deadline 99.90 )
read_error='{"result":[0,{"error":"poll_read_failed"}]}'
for end in 100.80 102.90; do
	"${deadline[@]}" "$end" <<< "$read_error" >/dev/null
done
for end in 100.79 102.91; do
	if "${deadline[@]}" "$end" <<< "$read_error" >/dev/null 2>&1; then
		echo "FAIL accepted out-of-window logd response $end" >&2
		exit 1
	fi
done
for wrong in '{"error":"poll_busy"}' '{"error":"poll_unavailable"}' '{"error":"poll_read_failed","log":[]}'; do
	if "${deadline[@]}" 100.90 <<< "{\"result\":[0,$wrong]}" >/dev/null 2>&1; then
		echo "FAIL accepted wrong logd deadline reply $wrong" >&2
		exit 1
	fi
done
echo 'PASS delayed logd error shape and timing window'

# The installed test uses stock grants and does not register the probe ACL.
verify_installed=( "${ucode[@]}" -S "$here/guest/verify.uc" )
"${verify_installed[@]}" neither installed-login <<< '{"result":[0,{"acls":{}}]}'
for role in logs neither; do
	"${verify_installed[@]}" "$role" installed-poll <<< '{"error":{"code":-32002}}'
done
for role in app writer; do
	"${verify_installed[@]}" "$role" installed-poll <<< '{"result":[0,{"log":[],"error":"poll_access_denied"}]}'
done
selected='{"log":[{"msg":"first"},{"msg":"second"}],"messages_received":250,"summary":{}}'
printf '[%s,%s]' "$selected" "$selected" | "${verify_installed[@]}" both installed-filter
if printf '[%s,%s]' "$selected" '{"log":[],"messages_received":250,"summary":{}}' |
	"${verify_installed[@]}" both installed-filter >/dev/null 2>&1; then
	echo 'FAIL installed filter verifier accepted a changed compact reply' >&2
	exit 1
fi
installed_sample='{"result":[0,{"log":[{"msg":"first"},{"msg":"second"}],"messages_received":250,"summary":{},"adaptive":1,"effective_limit":250,"truncated":1,"shed":{"level":"hot","limit":250}}]}'
printf '[%s,%s]' "$installed_sample" "$installed_sample" | "${verify_installed[@]}" both installed-poll
if printf '[%s,%s]' "$installed_sample" '{"result":[0,{"log":[{"msg":"first"},{"msg":"second"}],"messages_received":250,"summary":{},"adaptive":1,"effective_limit":250,"truncated":0}]}' |
	"${verify_installed[@]}" both installed-poll >/dev/null 2>&1; then
	echo 'FAIL installed poll verifier accepted a changed reply' >&2
	exit 1
fi
feedback='{"duration_ms":15,"limit":277,"bucket":"cold","warm_halved":0,"shed":0,"completed_cs":1,"recovery_limit":2000}'
"${verify_installed[@]}" both installed-feedback <<< "$feedback"
if "${verify_installed[@]}" both installed-feedback <<< '{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1,"recovery_limit":0}' >/dev/null 2>&1; then
	echo 'FAIL installed feedback verifier accepted the initial seed' >&2
	exit 1
fi
echo 'PASS installed poll reply and role assertions'

for fixture in logread-mixed.json logread-2000.json logread-iptables.json logread-parser-kv.json logread-tcp-flags.json; do
	"${runner[@]}" < "$fixtures/$fixture" | "${classify[@]}" > "$work/reply"
	"${ucode[@]}" -S "$here/test-reply.uc" "$(jq '.log | length' "$fixtures/$fixture")" < "$work/reply" | jq -S . > "$work/prototype"
	jq -c '.log[]' "$fixtures/$fixture" | "${classify[@]}" | jq -S . > "$work/baseline"
	diff -u "$work/baseline" "$work/prototype"
	"${ucode[@]}" -S "$here/test-native.uc" "$work/spec.json" < "$fixtures/$fixture" | jq -S . > "$work/native"
	jq -S 'del(.summary)' "$work/baseline" > "$work/selected"
	diff -u "$work/selected" "$work/native"
	"${ucode[@]}" -S -- "$here/test-native.uc" "$work/spec.json" --summary < "$fixtures/$fixture" | jq -S . > "$work/summary"
	diff -u "$work/baseline" "$work/summary"
	if [[ "$fixture" == logread-2000.json ]]; then
		jq -e '.messages_received == 2000 and (.log | length) > 0 and (.log | length) < 2000' "$work/prototype" >/dev/null
	fi
done

"${NODE:-node}" "$here/test-summaries.js" "${ucode[@]}"

# The nested fields are deliberately shaped like real firewall messages. Only
# each row's typed top-level msg may influence the generated classifier.
jq -n '{
	log: [
		{detail:{msg:"fw4: DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP"}, msg:"dnsmasq: unrelated secret"},
		{msg:"fw4: DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP", time:1717675750123, priority:4, source:0, id:0, detail:"other secret"}
	]
}' | "${runner[@]}" | "${classify[@]}" | jq -e '
	.messages_received == 2 and (.log | length) == 1 and
	(.log[0] | (keys | sort) == ["id","msg","priority","source","time"] and .id == 0 and .time == 1717675750123)
' >/dev/null
# Exercise the real stdin driver at 4 MiB and one byte past it.
printf '%4194294s%s' '' '{"log":[]}' |
	"${ucode[@]}" -S "$here/test-input.uc" 1 > "$work/input-boundary"
test ! -s "$work/input-boundary"
if printf '%4194295s%s' '' '{"log":[]}' |
	"${ucode[@]}" -S "$here/test-input.uc" 1 > "$work/input-boundary" 2> "$work/input-error"; then
	printf '%s\n' 'FAIL accepted oversized logd stdin' >&2
	exit 1
fi
test ! -s "$work/input-boundary"
grep -Fq 'invalid logd batch' "$work/input-error"
printf '%s\n' 'PASS direct logd contract and generated classifier parity'
