#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

here=$(dirname "$(realpath "$0")")
root=$(git -C "$here" rev-parse --show-toplevel)
bash "$here/test-policy.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
command -v jsonfilter >/dev/null || { echo 'OpenWrt jsonfilter is required' >&2; exit 1; }
command -v busybox >/dev/null || { echo 'BusyBox ash is required' >&2; exit 1; }

libexec="$work/libexec"
cp -R "$root/openwrt-feed/luci-app-fwlive/root/usr/libexec" "$libexec"
export FWLIVE_PROBE_DIR="$work" FWLIVE_PROBE_CODE="$here"
export FWLIVE_PROBE_FRAME="$root/tests/fixtures/logread-2000.json"
export FWLIVE_PROBE_AWK="$libexec/fwlive-is-firewall-event.awk"
# Invoke the shipped poll body with a fake source and monotonic clock. Keep
# its state policy, serialization and reply merge in both lanes.
rpc="$libexec/rpcd/fwlive-probe"
sed '/^case "${1:-}" in$/,$d' "$libexec/rpcd/fwlive" > "$rpc"
cat >> "$rpc" <<'ASH'
poll_lines_from_input() { echo 2000; }
fwlive_adaptive_clock_cs() { cat "$FWLIVE_PROBE_DIR/clock"; }
read_poll_source() {
	printf '%s\n' "$3" > "$FWLIVE_PROBE_DIR/limit"
	echo "$((probe_start + sample_cs))" > "$FWLIVE_PROBE_DIR/clock"
	[ "$sample" != read_error ] || return 1
	if [ "$sample" = rejected ]; then
		printf '%s\n' '{"log":[{"msg":"valid"},null]}'
		return
	fi
	jq -c --argjson limit "$3" '{log:.log[:$limit]}' "$FWLIVE_PROBE_FRAME"
}

lane=$1
shift
if [ "$lane" != shell ]; then
	FILTER_SH="$FWLIVE_PROBE_DIR/ucode-filter"
fi
probe_start=1000
for sample in "$@"; do
	case "$sample" in
		hot) sample_cs=90 ;;
		read_error|rejected) sample_cs=1 ;;
		healthy) sample_cs=10 ;;
	esac
	echo "$probe_start" > "$FWLIVE_PROBE_DIR/clock"
	fetch_firewall_logs '{}'
	printf '\n'
	probe_start=$((probe_start + 100))
done
ASH
cat > "$work/ucode-filter" <<'BASH'
#!/usr/bin/env bash
set -euo pipefail
ucode=( "${UCODE_BIN:-ucode}" )
if [[ -n "${UCODE_MODULE_DIR:-}" ]]; then
	ucode+=( -L "$UCODE_MODULE_DIR" )
fi
limit=$(cat "$FWLIVE_PROBE_DIR/limit")
rows="$FWLIVE_PROBE_DIR/rows"
"${ucode[@]}" -S "$FWLIVE_PROBE_CODE/test-input.uc" "$limit" > "$rows"
LC_ALL=C awk -v MODE=json_reply -v SUMMARY="$FWLIVE_SUMMARY" -f "$FWLIVE_PROBE_AWK" "$rows" |
	"${ucode[@]}" -S "$FWLIVE_PROBE_CODE/test-reply.uc" "$(wc -l < "$rows")"
BASH
chmod +x "$work/ucode-filter"

run_lane() {
	local lane=$1
	shift
	FWLIVE_ADAPTIVE=1 FWLIVE_ADAPTIVE_OFF_FILE="$work/off" FWLIVE_ADAPTIVE_STATE_FILE="$work/state-$lane" \
		busybox ash "$rpc" "$lane" "$@" > "$work/$lane.json" 2> "$work/$lane.err" || {
			cat "$work/$lane.err" >&2
			return 1
		}
	jq -sS . "$work/$lane.json" > "$work/$lane-array.json"
}

samples=(hot read_error)
for (( i=0; i<12; i++ )); do samples+=(healthy); done
run_lane shell "${samples[@]}"
run_lane ucode "${samples[@]}"
diff -u "$work/shell-array.json" "$work/ucode-array.json"
diff -u "$work/state-shell" "$work/state-ucode"
jq -e '
	.[0].effective_limit == 2000 and .[0].messages_received == 2000 and
	.[1].error == "log_read_failed" and .[1].shed.level == "hot" and
	.[2].shed.level == "hot" and .[2].effective_limit < 2000 and
	.[2].truncated == 1 and .[2].messages_received == .[2].effective_limit and
	.[-1].effective_limit == 2000 and .[-1].messages_received == 2000 and (.[-1] | has("shed") | not)
' "$work/ucode-array.json" >/dev/null

run_lane rejected hot rejected healthy
jq -e '
	.[1].error == "filter_failed" and .[1].shed.level == "hot" and
	.[1].messages_received == 0 and .[2].shed == .[1].shed and .[2].effective_limit == .[2].shed.limit
' "$work/rejected-array.json" >/dev/null
printf '%s\n' 'PASS adaptive poll parity, recovery, and malformed batch rejection while hot'
