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
dual=$fixture/dual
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
# Compare a reader-first upgrade in another disposable copy. Prefix
# selection changes only after reading the actual marker under the lock.
cp -R "$old" "$dual"
cp "$new/direct.uc" "$here/typed-prefix.uc" "$here/dual-reader.uc" "$dual/"
sed -i "/^import .* from '.\/lock.uc';/a\\
import { typedPrefix } from './typed-prefix.uc';\\
import { pinFormat, intentRecord } from './dual-reader.uc';
/const data = sprintf.*{ generation, action, identity, previous, target, baseline }/s/{ generation, action, identity, previous, target, baseline }/intentRecord(plan, &)/
/return intent;/i\\
	if (intent.baseline !== null)\\
		pinFormat({ typedMarker: intent.markerVersion === 3 }, readState(state, state.baseline, 16384));
/return PREFIX + binding.name/i\\
	if (binding.typedMarker) return typedPrefix(binding);
/const prefix = markerPrefix(binding);/,/if (data === null)/c\\
	const limit = max(16384, length(markerPrefix(binding)) + 11);\\
	const data = hasBaseline(state) ? readState(state, state.baseline, limit) : null;\\
	pinFormat(binding, data);\\
	const prefix = markerPrefix(binding);\\
	if (data === null)
" "$dual/state.uc"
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
	set -- -S -- "$1/test-typed-marker.uc" "$fixture" "$2" "${3:-}"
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
		refuse "$dual"
		cp "$fixture/enabled" "$file"
		success "$new" restore
		[ "$(native get firewall.wide.log)" = 002 ]
		[ ! -e "$fixture_marker" ]
		success "$new" enable
		success "$dual" restore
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
refuse "$dual"
head -n 2 "$fixture/valid" >"$fixture_marker"
refuse "$new"
refuse "$dual"
cp "$fixture/valid" "$fixture_marker"
printf '002\n' >"$fixture/baseline.legacy"
refuse "$new"
refuse "$dual"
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
rm "$fixture/reloads"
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
success "$new" enable
success "$dual" restore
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

# Generate two independently valid records for the same binding and mask.
configure split
success "$old" enable
cp "$fixture_marker" "$fixture/v2"
success "$dual" restore
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
success "$dual" enable
cmp "$fixture/v2" "$fixture_marker"
success "$old" restore
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
success "$new" enable
cp "$fixture_marker" "$fixture/v3"
success "$dual" restore
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
echo 'PASS dual reader restores both versions and writes byte-identical v2'

# Remove the prepared native worker directory before sourcing the shell.
success "$dual" enable
mv "$old" "$fixture/absent"
legacy_shell restore
[ "$(cat "$fixture/reloads")" = reload ]
rm "$fixture/reloads"
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
success "$new" enable
snapshot
if legacy_shell restore; then exit 1; fi
preserved
mv "$fixture/absent" "$old"
success "$dual" restore
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
echo 'PASS standalone shell restores v2 and preserves v3 for a capable reader'

for version in v2 v3; do
	case "$version" in
		v2) writer=$dual; other=v3 ;;
		v3) writer=$new; other=v2 ;;
	esac
	success "$writer" enable
	cmp "$fixture/$version" "$fixture_marker"
	sed '1s/V[23]/V9/' "$fixture/$version" >"$fixture_marker"
	refuse "$dual"
	# Relabel valid bytes with the other supported header. No parse retry.
	{ head -1 "$fixture/$other"; tail -n +2 "$fixture/$version"; } >"$fixture_marker"
	refuse "$dual"
	cp "$fixture/$version" "$fixture_marker"
	answer=$(worker "$dual" restore fail)
	printf '%s' "$answer" | jq -e '.reloads == 1 and .result.error == "firewall_reload_failed"' >/dev/null
	[ "$(native get firewall.wide.log)" = 002 ]
	cmp "$fixture/$version" "$fixture_marker"
	case "$version" in
		v2) jq -e 'has("markerVersion") | not' "$fixture/reload-intent" >/dev/null ;;
		v3) jq -e '.markerVersion == 3' "$fixture/reload-intent" >/dev/null ;;
	esac
	answer=$(worker "$dual" restore)
	printf '%s' "$answer" | jq -e '.reloads == 1 and .result.changed == false and .result.error == null' >/dev/null
	[ "$(native get firewall.wide.log)" = 002 ]
	[ ! -e "$fixture_marker" ]
	[ ! -e "$fixture/reload-intent" ]
	echo "PASS $version invalid headers, failed reload and explicit retry"

	success "$writer" enable
	cp "$fixture/$other" "$fixture/replacement"
	answer=$(worker "$dual" restore swap)
	printf '%s' "$answer" | jq -e '.reloads == 1 and .result.error == "state_failed"' >/dev/null
	cmp "$fixture/$other" "$fixture_marker"
	[ "$(native get firewall.wide.log)" = 002 ]
	[ -s "$fixture/reload-intent" ]
	# A fresh process must also refuse to retire the replacement.
	snapshot
	cp "$fixture/reload-intent" "$fixture/intent.saved"
	answer=$(worker "$dual" restore)
	printf '%s' "$answer" | jq -e '.reloads == 0 and .result.error == "state_failed"' >/dev/null
	cmp "$fixture/config.saved" "$file"
	cmp "$fixture/gen.saved" "$fixture/generation"
	cmp "$fixture/intent.saved" "$fixture/reload-intent"
	cmp "$fixture/$other" "$fixture_marker"
	[ ! -s "$fixture/delta/firewall" ]
	[ ! -s "$fixture/writer/firewall" ]
	# Re-establish the original evidence before an explicit retry.
	cp "$fixture/$version" "$fixture_marker"
	answer=$(worker "$dual" restore)
	printf '%s' "$answer" | jq -e '.reloads == 1 and .result.changed == false and .result.error == null' >/dev/null
	[ ! -e "$fixture_marker" ]
	[ ! -e "$fixture/reload-intent" ]
	echo "PASS $version to $other swap during reload retained replacement"
done

# A v2 recovery interrupted on either version must remain readable by
# the other. Check real decoders, not just the absence of a version key.
for first in "$dual" "$old"; do
	if [ "$first" = "$dual" ]; then second=$old; else second=$dual; fi
	success "$first" enable
	answer=$(worker "$first" restore fail)
	printf '%s' "$answer" | jq -e '.reloads == 1 and .result.error == "firewall_reload_failed"' >/dev/null
	cmp "$fixture/v2" "$fixture_marker"
	[ -s "$fixture/reload-intent" ]
	answer=$(worker "$second" restore)
	printf '%s' "$answer" | jq -e '.reloads == 1 and .result.changed == false and .result.error == null' >/dev/null
	[ "$(native get firewall.wide.log)" = 002 ]
	[ ! -e "$fixture_marker" ]
	[ ! -e "$fixture/reload-intent" ]
done
echo 'PASS v2 retry across reader upgrade and downgrade'

# The earlier typed-only experiment predates the intent tag. Its worker
# must finish its own interrupted restore while the v3 marker is present.
success "$new" enable
answer=$(worker "$new" restore fail)
printf '%s' "$answer" | jq -e '.reloads == 1 and .result.error == "firewall_reload_failed"' >/dev/null
jq -e 'has("markerVersion") | not' "$fixture/reload-intent" >/dev/null
snapshot
cp "$fixture/reload-intent" "$fixture/intent.saved"
answer=$(worker "$dual" restore)
printf '%s' "$answer" | jq -e '.reloads == 0 and .result.error == "state_failed"' >/dev/null
cmp "$fixture/config.saved" "$file"
cmp "$fixture/gen.saved" "$fixture/generation"
cmp "$fixture/intent.saved" "$fixture/reload-intent"
cmp "$fixture/v3" "$fixture_marker"
answer=$(worker "$new" restore)
printf '%s' "$answer" | jq -e '.reloads == 1 and .result.changed == false and .result.error == null' >/dev/null
[ "$(native get firewall.wide.log)" = 002 ]
[ ! -e "$fixture_marker" ]
[ ! -e "$fixture/reload-intent" ]
echo 'PASS untagged intent with v3 marker left for typed-only worker'
