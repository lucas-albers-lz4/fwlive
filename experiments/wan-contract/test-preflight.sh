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
awk 'BEGIN { printf "%0257d", 0 }' >"$fixture/ipv4"
[ "$(capture enable early)" = null ]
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
printf "config zone 'wan'\n" >"$file"
uci set firewall.wan.log=3
cp "$fixture/delta/firewall" "$fixture/pending"
[ "$(capture disable early)" = null ]
cmp "$fixture/delta/firewall" "$fixture/pending"
echo 'PASS native capture matches shell selection, readiness and diagnostics, refuses races and delegates unsupported inputs'

# Simulate the fixed worker boundary without running any installed transaction.
wan_log_capture_toggle() { echo captured; return 1; }
logger() { :; }
ucode() {
	[ "$#" = 3 ] && [ "$1" = -S ] && [ "$2" = /usr/libexec/fwlive-wan-native/preflight-entry.uc ] &&
		[ "$3" = "$action" ] || exit 1
	case "$mode" in
		success) printf '{"ok":true}' ;;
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
		native_wan_toggle "$action" | jq -e '.error == "rollback_tracking_failed"' >/dev/null
	done
done
echo 'PASS only a successful explicit fallback runs shell capture'
