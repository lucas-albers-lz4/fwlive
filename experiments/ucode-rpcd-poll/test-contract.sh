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
classify=( env LC_ALL=C awk -v MODE=json_reply -v SUMMARY=1 -f "$classifier" )
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

for fixture in logread-mixed.json logread-2000.json; do
	"${runner[@]}" < "$fixtures/$fixture" | "${classify[@]}" | jq -S . > "$work/prototype"
	jq -c '.log[]' "$fixtures/$fixture" | "${classify[@]}" | jq -S . > "$work/baseline"
	diff -u "$work/baseline" "$work/prototype"
done
jq -e '.messages_received == 2000 and (.log | length) > 0 and (.log | length) < 2000' "$work/prototype" >/dev/null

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
printf '%s\n' 'PASS direct logd contract and generated classifier parity'
