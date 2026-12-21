#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
: "${FWLIVE_TEST_UCI_NATIVE:?set to an absolute native UCI executable}"
here=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
pkg=$here/../../openwrt-feed/luci-app-fwlive
umask 077
fixture=$(mktemp -d /tmp/fw1505.XXXXXXXX)
readonly fixture
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/config" "$fixture/overrides" "$fixture/delta" "$fixture/writer"
for path in /tmp/.uci/firewall /var/run/uci/firewall; do
	[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
cp -R "$pkg/root" "$fixture/root"
(cd "$pkg" && sh current/prepare.sh "$fixture/root")
lib=$fixture/root/usr/libexec
wan=$lib/fwlive-wan-native
cp "$here/test-preflight.uc" "$wan/"
uc() {
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then
		set -- -L "$UCODE_MODULE_DIR" "$@"
	fi
	"${UCODE_BIN:-ucode}" "$@"
}
uc -S -c -o "$fixture/compiled" "$wan/preflight-entry.uc"
uci() {
	"$FWLIVE_TEST_UCI_NATIVE" -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" "$@"
}
export FWLIVE_NF_LOG_IPV4_PATH="$fixture/ipv4" FWLIVE_NF_LOG_IPV6_PATH="$fixture/ipv6"
export FWLIVE_IPV6_AVAILABLE_PATH="$fixture/addresses"
export FWLIVE_WAN_LOG_LOCK_FILE="$fixture/lock" FWLIVE_WAN_LOG_BASELINE_FILE="$fixture/baseline"
export FWLIVE_WAN_LOG_GENERATION_FILE="$fixture/generation"
# shellcheck source=/dev/null
. "$lib/fwlive-logging.sh"
# shellcheck source=/dev/null
. "$wan/toggle.sh"
capture() {
	uc -S -- "$wan/test-preflight.uc" "$fixture" "$@"
}
compare() {
	expected=$(if wan_log_capture_toggle "$1"; then
		[ -z "$_toggle_capture_error" ] || exit 1
		jq -n --arg zone "${zone:?missing captured selector}" --arg id "$WAN_LOG_OPERATION_WRITE_ID" \
			--arg name "$WAN_LOG_OPERATION_NAME" --arg network "$WAN_LOG_OPERATION_NETWORK" \
			--arg device "$WAN_LOG_OPERATION_DEVICE" --arg section "${WAN_LOG_OPERATION_SECTION:--}" \
			'{zone:$zone,expected:{id:$id,name:$name,network:$network,device:$device,section:$section}}'
	fi)
	reply=$(capture "$@")
	printf '%s' "$reply" | jq -e --argjson expected "$expected" '. == $expected' >/dev/null ||
		{ echo "mismatch: $reply vs $expected" >&2; exit 1; }
}
file=$fixture/config/firewall
cat >"$file" <<'CONFIG'
config zone 'home'
	option name 'lan'
config rule
	option name 'wan'
config zone
	option name 'internet'
	list network 'wan6'
	list network 'uplink'
	option device 'eth9'
	option log '002'
config zone 'later'
	option name 'wan'
CONFIG
printf 'nf_log_ipv4\n' >"$fixture/ipv4"
printf 'nf_log_ipv6\n' >"$fixture/ipv6"
printf 'lo\n' >"$fixture/addresses"
compare enable
compare disable
printf ' nOnE \n' >"$fixture/ipv6"
compare enable early
: >"$fixture/addresses"
compare enable
# The bounded ucode reader cannot replace the last shell caller outright.
# Pin both sides of the delegation boundary on the same real UCI fixture.
compare_readiness_fallback() {
	[ "$(capture enable early)" = null ]
	# Run the shell check separately, without a lock or a writer.
	shell_result=$(if wan_log_capture_toggle enable; then
		[ -z "$_toggle_capture_error" ] || exit 1
		printf '%s' "$zone"
	fi)
	if [ "$1" = ready ]; then
		[ "$shell_result" = '@zone[1]' ]
	else
		printf '%s' "$shell_result" | jq -e '.error == "nf_log_missing" and .changed == false' >/dev/null
	fi
	compare disable
	[ ! -e "$fixture/lock" ] && [ ! -e "$fixture/baseline" ]
}
awk 'BEGIN { printf "%0256d", 0 }' >"$fixture/ipv4"
compare enable
printf x >>"$fixture/ipv4"
compare_readiness_fallback ready
printf 'nf_log_ipv4\n' >"$fixture/ipv4"
printf 'lo\n' >"$fixture/addresses"
awk 'BEGIN { printf "%0257d", 0 }' >"$fixture/ipv6"
compare_readiness_fallback ready
printf ' NONE \n' >"$fixture/ipv6"
awk 'BEGIN { printf "%65536s", "" }' >"$fixture/addresses"
compare enable
printf ' ' >>"$fixture/addresses"
compare_readiness_fallback ready
printf 'lo\n' >>"$fixture/addresses"
compare_readiness_fallback missing
rm "$fixture/addresses"
compare enable
: >"$fixture/addresses"
rm "$fixture/ipv4"
compare enable early
compare disable
[ "$(capture disable unsupported)" = null ]
capture disable race | jq -e '.error == "wan_zone_identity_changed"' >/dev/null
printf "config zone 'home'\n" >"$file"
compare enable early
printf "config zone 'wan'\n" >"$file"
compare disable
: >"$fixture/delta/firewall"
compare disable
printf " option log 'malformed'\n" >>"$file"
[ "$(capture disable)" = null ]
printf "config zone 'wan'\nconfig zone 'duplicate'\n option name 'wan'\n" >"$file"
[ "$(capture disable)" = null ]
printf "config zone 'wan'\n" >"$file"
printf " list device 'eth0 eth1'\n" >>"$file"
[ "$(capture disable early)" = null ]
printf "config zone 'wan'\n option name 'a|b'\n" >"$file"
[ "$(capture disable early)" = null ]
# Compare each read-only refusal before the lock, identity check or writer.
printf 'nf_log_ipv4\n' >"$fixture/ipv4"
awk 'BEGIN { for (i = 0; i < 8; i++) print "config zone lan_" i }' >"$file"
printf "config zone 'wan'\n" >>"$file"
compare enable
compare disable
printf "config rule\n option name 'one\ntwo'\n" >>"$file"
check_scan_limit() {
	cp "$file" "$fixture/original"
	for action in enable disable; do
		compare "$action" early
		printf '%s' "$reply" | jq -e '.ok == false and .changed == false and
			.error == "wan_zone_limit_exceeded" and .wan_zone == null and
			.wan_zone_candidates == []' >/dev/null
	done
	cmp "$file" "$fixture/original"
	[ ! -e "$fixture/lock" ] && [ ! -e "$fixture/baseline" ] || exit 1
}
check_scan_limit
# At exactly eight zones native capture delegates and the shell can find WAN.
sed '1d' "$fixture/original" >"$file"
for action in enable disable; do
	[ "$(capture "$action" early)" = null ]
	wan_log_capture_toggle "$action"
	[ "$zone" = wan ]
done
# A quoted list binding differs between show and get, requiring a fresh scan.
printf "config zone edge\n list network 'a b'\n list network 'wan'\n" >"$file"
awk 'BEGIN { for (i = 0; i < 8; i++) print "config zone lan_" i }' >>"$file"
check_scan_limit
echo 'PASS native capture matches shell selection, readiness and diagnostics, refuses races and delegates unsupported inputs'

# Refusals must succeed without a writer directory, even when reading
# reload intent would fail. Compare shell error ordering on the same delta.
rmdir "$fixture/writer"
: >"$fixture/lock"
printf 'unreadable intent format\n' >"$fixture/reload-intent"
printf '42' >"$fixture/generation"
printf 'nf_log_ipv4\n' >"$fixture/ipv4"
export WAN_LOG_LOCK_WAIT_SEC=0
cat >"$file" <<'CONFIG'
config zone 'home'
	option name 'lan'
config zone
	option name 'wan'
	option log '002'
CONFIG
cp "$file" "$fixture/base"
delta=$fixture/delta/firewall
pending() {
	cp "$delta" "$fixture/pending"
	expected=$(if wan_log_toggle_preamble "$1"; then exit 1; fi)
	reply=$(capture "$1" pending)
	printf '%s' "$reply" | jq -e --argjson expected "$expected" --arg error "$2" \
		'. == $expected and .error == $error' >/dev/null || { echo "$reply vs $expected" >&2; exit 1; }
	cmp "$file" "$fixture/base"
	cmp "$delta" "$fixture/pending"
	[ ! -e "$fixture/writer" ] && [ ! -e "$fixture/baseline" ] || exit 1
	[ "$(cat "$fixture/generation")" = 42 ]
	[ "$(cat "$fixture/reload-intent")" = 'unreadable intent format' ]
}
uci set firewall.home.input=DROP
printf '002\n' >"$fixture/baseline.legacy"
[ "$(capture enable legacy)" = null ]
printf '002\n' | cmp - "$fixture/baseline.legacy"
rm "$fixture/baseline.legacy"
pending enable firewall_changes_pending
pending disable firewall_changes_pending
(
	flock -n 8
	pending enable lock_failed
	pending disable lock_failed
) 8>>"$fixture/lock"
printf 'NONE\n' >"$fixture/ipv4"
pending enable nf_log_missing
pending disable firewall_changes_pending
uci set 'firewall.@zone[1].name=uplink'
pending enable no_wan_zone
pending disable no_wan_zone
uci revert firewall
printf 'nf_log_ipv4\n' >"$fixture/ipv4"
uci reorder 'firewall.@zone[1]=0'
pending enable firewall_changes_pending
capture enable rebind | jq -e '.error == "wan_zone_identity_changed" and .wan_zone == "@zone[0]"' >/dev/null
cmp "$file" "$fixture/base"
uci set firewall.home.network=wan6
pending enable firewall_changes_pending
pending disable firewall_changes_pending
capture disable rebind | jq -e '.error == "wan_zone_identity_changed" and .wan_zone == "home"' >/dev/null
cmp "$file" "$fixture/base"
[ ! -e "$fixture/writer" ]
uci set firewall.home.input=DROP
capture enable delta-race | jq -e '.error == "wan_zone_identity_changed"' >/dev/null
printf '\n' >"$delta"
capture disable pending | jq -e '.error == "firewall_changes_pending"' >/dev/null
printf '\n' | cmp - "$delta"
# One byte beyond the combined cap delegates before probing identity.
n=$((256 * 1024 - $(wc -c <"$file") + 1))
head -c "$n" /dev/zero | tr '\000' ' ' >"$delta"
[ "$(wc -c <"$delta")" -eq "$n" ]
[ "$(capture disable early)" = null ]
: >"$delta"
uci set 'firewall.@zone[1].log=3'
pending enable firewall_changes_pending
pending disable firewall_changes_pending
rm "$fixture/generation" "$fixture/reload-intent"
mkdir "$fixture/writer"
capture enable clear | jq -e '.ok and .changed and .wan_zone == "@zone[1]"' >/dev/null
[ "$(uci get 'firewall.@zone[1].log')" = 3 ]
[ "$(tail -n 1 "$fixture/baseline")" = 002 ]
uci set 'firewall.@zone[1].log=2'
cp "$fixture/baseline" "$fixture/owned"
capture disable pending | jq -e '.error == "firewall_changes_pending"' >/dev/null
cmp "$fixture/baseline" "$fixture/owned"
[ "$(cat "$fixture/generation")" = 1 ]
capture disable clear | jq -e '.ok and .changed and .wan_zone == "@zone[1]"' >/dev/null
[ "$(uci get 'firewall.@zone[1].log')" = 2 ]
[ ! -e "$fixture/baseline" ]
[ ! -e "$fixture/reload-intent" ]
[ ! -s "$delta" ]
echo 'PASS pending UCI refusal, lock precedence and pinned handoff after operator edits clear'

# shellcheck source=experiments/wan-contract/test-legacy-markers.sh
( . "$here/test-legacy-markers.sh" )

# Simulate the fixed worker boundary without running any installed transaction.
wan_log_capture_toggle() { echo captured; return 1; }
logger() { :; }
ucode() {
	[ "$#" = 3 ] && [ "$1" = -S ] && [ "$2" = /usr/libexec/fwlive-wan-native/preflight-entry.uc ] &&
		[ "$3" = "$action" ] || exit 1
	case "$mode" in
		success) printf '{"ok":true}\t' ;;
		fallback) printf fallback ;;
		failed) printf fallback; return 1 ;;
		empty) : ;;
	esac
}
for action in enable disable; do
	mode=success
	[ "$(native_wan_toggle "$action")" = '{"ok":true}' ]
	mode=fallback
	[ "$(native_wan_toggle "$action")" = captured ]
	for mode in failed empty; do
		native_wan_toggle "$action" | jq -e '.error == "wan_logging_outcome_unknown" and has("changed") and .changed == null' >/dev/null
	done
done
echo 'PASS only a successful explicit fallback runs shell capture'

# Stop shadowing PATH lookup when UCODE_BIN is unset or a bare name.
unset -f ucode

# Run both actual emitters with deterministic capture and transaction doubles.
# Neither module below opens UCI or invokes the supplied reload callback.
mkdir "$fixture/emit"
cp "$wan"/preflight-entry.uc "$wan"/installed-entry.uc "$wan"/installed-map.uc "$fixture/emit/"
cat >"$fixture/emit/preflight.uc" <<'UC'
export function captureToggle(action) {
	return { zone: 'wide', expected: {} };
};
UC
cat >"$fixture/emit/lifecycle.uc" <<'UC'
export function installedIdentity() { return 'verified'; };
export function transactInstalled(action) {
	return action === 'enable' ? { changed: true } : { error: 'unsupported' };
};
UC
for entry in preflight-entry installed-entry; do
	set -- enable
	if [ "$entry" = installed-entry ]; then set -- enable wide wide wan wan eth0 wide; fi
	raw=$(uc -S -- "$fixture/emit/$entry.uc" "$@")
	frame=$(native_wan_reply "$raw" null)
	printf '%s' "$frame" | jq -e '.ok and .changed and .wan_zone == "wide"' >/dev/null
	[ "$raw" = "$frame$(printf '\t')" ]
	# Even the loss of only the terminator must be treated as uncertain.
	native_wan_reply "$frame" null | jq -e '.error == "wan_logging_outcome_unknown" and has("changed") and .changed == null' >/dev/null
done
raw=$(uc -S -- "$fixture/emit/preflight-entry.uc" disable)
native_wan_reply "$raw" null | jq -e '.error == "wan_logging_outcome_unknown" and .wan_zone == "wide" and has("changed") and .changed == null' >/dev/null
echo 'PASS native reply completion, truncated output and unmapped transaction'
