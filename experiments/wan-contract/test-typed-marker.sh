#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Private host-only transaction comparison. No installed paths or services.
set -eu
umask 077
: "${FWLIVE_TEST_UCI_NATIVE:?set an absolute native UCI path}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
here=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
pkg=$here/../../openwrt-feed/luci-app-fwlive
fixture=$(mktemp -d /tmp/fw1505.XXXXXXXX)
trap 'rm -rf "$fixture"' EXIT
readonly fixture
mkdir "$fixture/config" "$fixture/delta" "$fixture/overrides" "$fixture/writer"
cp -R "$pkg/root" "$fixture/root"
(cd "$pkg" && sh current/prepare.sh "$fixture/root")
lib=$fixture/root/usr/libexec
old=$lib/fwlive-wan-native
new=$fixture/typed
cp "$here/test-typed-marker.uc" "$old/"
cp -R "$old" "$new"
cp "$here/typed-prefix.uc" "$new/"
# Two fixture-only seams. Keep flat selector comparisons, state publication,
# locking, mask spelling and lifecycle code identical to the prepared control.
sed -i '/delete wan.log;/a\
	binding.rawNetwork = wan.network; binding.rawDevice = wan.device;
' "$new/direct.uc"
sed -i "/^import .* from '.\/lock.uc';/a\\
import { typedPrefix } from './typed-prefix.uc';
/return PREFIX + binding.name/,+1c\\
	return typedPrefix(binding);
" "$new/state.uc"
: >"$fixture/lock"
file=$fixture/config/firewall
fixture_marker=$fixture/baseline
native() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
	done
	"$FWLIVE_TEST_UCI_NATIVE" -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" "$@"
}
worker() {
	set -- -S -- "$1/test-typed-marker.uc" "$fixture" "$2"
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then set -- -L "$UCODE_MODULE_DIR" "$@"; fi
	"${UCODE_BIN:-ucode}" "$@"
}
# shellcheck disable=SC2034,SC2329
legacy_shell() (
	FWLIVE_WAN_LOG_BASELINE_FILE=$fixture_marker
	FWLIVE_WAN_LOG_LOCK_FILE=$fixture/lock
	FWLIVE_WAN_LOG_GENERATION_FILE=$fixture/generation
	# shellcheck source=/dev/null
	. "$lib/fwlive-logging.sh"
	uci() ( native "$@" )
	logger() { :; }
	reload_firewall() { echo reload >>"$fixture/reloads"; }
	case "$1" in
		restore) restore_wan_log_baseline ;;
		disable) disable_wan_logging ;;
	esac
)
success() {
	answer=$(worker "$1" "$2")
	printf '%s' "$answer" | jq -e '.reloads == 1 and .result.changed == true and (.result.error == null)' >/dev/null
	[ ! -e "$fixture/reload-intent" ]
}
preserved() {
	cmp "$file" "$fixture/config.saved"
	cmp "$fixture_marker" "$fixture/marker.saved"
	cmp "$fixture/generation" "$fixture/gen.saved"
	[ ! -s "$fixture/delta/firewall" ] && [ ! -s "$fixture/writer/firewall" ] || exit 1
	[ ! -e "$fixture/reload-intent" ]
	[ ! -e "$fixture/reloads" ]
}
snapshot() {
	cp "$file" "$fixture/config.saved"
	cp "$fixture_marker" "$fixture/marker.saved"
	cp "$fixture/generation" "$fixture/gen.saved"
}
refuse() {
	snapshot
	answer=$(worker "$1" restore)
	printf '%s' "$answer" | jq -e '.reloads == 0 and .result.error == "state_failed"' >/dev/null
	preserved
}
configure() {
	{
		printf "config zone 'wide'\n option name 'wan'\n option log '002'\n"
		case "$1" in
			quoted) printf " list %s 'wan lan'\n" "$field" ;;
			split) printf " list %s 'wan'\n list %s 'lan'\n" "$field" "$field" ;;
			empty) printf " list %s 'wan'\n list %s ''\n list %s 'lan'\n" "$field" "$field" "$field" ;;
			missing) : ;;
		esac
	} >"$file"
}
for field in network device; do
	for shape in quoted split empty missing; do
		configure "$shape"
		success "$new" enable
		[ "$(head -1 "$fixture_marker")" = FWLIVE_WAN_LOG_BASELINE_V3 ]
		case "$shape" in
			quoted) value='["wan lan"]' ;;
			split) value='["wan","lan"]' ;;
			empty) value='["wan","","lan"]' ;;
			missing) value=null ;;
		esac
		# Check the wire layout independently of the experimental reader.
		sed -n '2p' "$fixture_marker" | jq -es --arg field "$field" --argjson value "$value" '
			. == [["wan", "wide",
				(if $field == "network" then $value else null end),
				(if $field == "device" then $value else null end)]]' >/dev/null
		[ "$(sed -n '3p' "$fixture_marker")" = 002 ]
		[ "$(wc -l <"$fixture_marker")" -eq 3 ]
		[ "$(native get firewall.wide.log)" = 3 ]
		cp "$file" "$fixture/enabled"
		refuse "$old"
		if legacy_shell restore; then exit 1; fi
		preserved
		if [ "$shape" = missing ]; then
			printf " list %s ''\n" "$field" >>"$file"
		else
			text=$(native get "firewall.wide.$field")
			native set "firewall.wide.$field=$text"
			native commit firewall
			[ "$(native get "firewall.wide.$field")" = "$text" ]
		fi
		refuse "$new"
		cp "$fixture/enabled" "$file"
		success "$new" restore
		[ "$(native get firewall.wide.log)" = 002 ]
		[ ! -e "$fixture_marker" ]
		echo "PASS $field $shape fresh restore, changed type and downgrade refusal"
	done
done
configure split
success "$old" enable
refuse "$new"
success "$old" restore
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
success "$old" enable
legacy_shell restore
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
[ "$(cat "$fixture/reloads")" = reload ]
rm "$fixture/reloads"
echo 'PASS v2 preserved for original native and shell readers'

configure quoted
sed -i '/option log/d' "$file"
success "$new" enable
success "$new" restore
native export firewall >"$fixture/export"
if grep -q 'option log' "$fixture/export"; then exit 1; fi
[ ! -e "$fixture_marker" ]
echo 'PASS unset mask restored'

configure quoted
success "$new" enable
cp "$fixture_marker" "$fixture/valid"
printf 'extra\n' >>"$fixture_marker"
refuse "$new"
head -n 2 "$fixture/valid" >"$fixture_marker"
refuse "$new"
cp "$fixture/valid" "$fixture_marker"
printf '002\n' >"$fixture/baseline.legacy"
refuse "$new"
[ "$(cat "$fixture/baseline.legacy")" = 002 ]
rm "$fixture/baseline.legacy"
echo 'PASS extra, truncated and conflicting evidence retained'

# An operator-requested Disable is different from uninstall recovery.
answer=$(legacy_shell disable)
printf '%s' "$answer" | jq -e '.ok and .changed' >/dev/null
[ "$(native get firewall.wide.log)" = 2 ]
cmp "$fixture_marker" "$fixture/valid"
[ "$(cat "$fixture/reloads")" = reload ]
answer=$(worker "$new" restore)
printf '%s' "$answer" | jq -e '.reloads == 1 and .result.changed == false and (.result.error == null)' >/dev/null
[ "$(native get firewall.wide.log)" = 2 ]
[ ! -e "$fixture_marker" ]
[ ! -e "$fixture/reload-intent" ]
echo 'PASS old explicit Disable retains marker, typed cleanup preserves off value'

# 27 header bytes + 31 JSON framing bytes + 2719 six-byte escapes +
# newline + ten mask digits and newline fill the 16 KiB budget exactly.
boundary() {
	{
		printf "config zone 'wide'\n option name 'wan'\n option log '0000000002'\n list device '"
		printf '%02719d' 0 | tr '0' '\001'
		printf "%s'\n" "$1"
	} >"$file"
	[ "$(wc -c <"$file")" -lt 4096 ]
}
boundary ''
success "$new" enable
[ "$(wc -c <"$fixture_marker")" -eq 16384 ]
success "$new" restore
[ "$(native get firewall.wide.log)" = 0000000002 ]
[ ! -e "$fixture_marker" ]
boundary x
cp "$file" "$fixture/config.saved"
cp "$fixture/generation" "$fixture/gen.saved"
answer=$(worker "$new" enable)
printf '%s' "$answer" | jq -e '.reloads == 0 and .result.error == "state_failed"' >/dev/null
cmp "$file" "$fixture/config.saved"
cmp "$fixture/generation" "$fixture/gen.saved"
[ ! -e "$fixture_marker" ]
[ ! -e "$fixture_marker.new" ]
[ ! -e "$fixture/reload-intent" ]
[ ! -s "$fixture/delta/firewall" ]
[ ! -s "$fixture/writer/firewall" ]
echo 'PASS exact 16 KiB marker and one-byte overflow refusal'
