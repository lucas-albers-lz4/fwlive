#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Host-only fixture. Use the CLI as an observer independent of the adapter.
set -eu
command -v jq >/dev/null 2>&1 || { echo 'test-direct.sh requires jq' >&2; exit 2; }
: "${FWLIVE_TEST_UCI_NATIVE:?set to an absolute native UCI executable}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
[ -x "$FWLIVE_TEST_UCI_NATIVE" ] || exit 2
here=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
umask 077
dir=$(mktemp -d /tmp/fw1505.XXXXXXXX)
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/config" "$dir/overrides" "$dir/delta" "$dir/writer"
fail() { echo "FAIL direct $scenario: $*" >&2; exit 1; }
native() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall "$dir/overrides/firewall"; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || fail 'ambient UCI state'
	done
	"$FWLIVE_TEST_UCI_NATIVE" -c "$dir/config" -C "$dir/overrides" -t "$dir/delta" "$@"
}
reset_fixture() {
	rm -f "$dir/delta/firewall" "$dir/writer/firewall"
	cat >"$dir/config/firewall" <<CONFIG
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '$1'
config zone 'local'
	option name 'lan'
	list network 'lan'
	option log '4'
CONFIG
	cp "$dir/config/firewall" "$dir/original"
}
run() {
	want=$1
	shift
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then
		set -- -L "$UCODE_MODULE_DIR" -S -- "$here/test-direct.uc" "$dir" "$@"
	else
		set -- -S -- "$here/test-direct.uc" "$dir" "$@"
	fi
	reply=$("${UCODE_BIN:-ucode}" "$@") || fail 'adapter failed'
	printf '%s\n' "$reply" | jq -e --argjson want "$want" '. == $want' >/dev/null || fail "$reply"
	if [ "$scenario" != stale-writer ]; then
		[ ! -s "$dir/writer/firewall" ] || fail 'owned stage remains'
	fi
}
clean() {
	changes=$(native changes firewall) || fail 'cannot inspect pending changes'
	[ -z "$changes" ] && [ ! -s "$dir/delta/firewall" ] || fail 'unexpected pending state'
	[ "$(native get firewall.local.log)" = 4 ] || fail 'LAN mask changed'
}

for action in enable disable; do
	case "$action" in
		enable) before=2; after=3 ;;
		disable) before=3; after=2 ;;
	esac
	scenario="$action-commit"
	reset_fixture "$before"
	run '{"changed":true}' "$action"
	[ "$(native get firewall.wide.log)" = "$after" ] || fail 'wrong committed WAN mask'
	clean
	cp "$dir/config/firewall" "$dir/committed"
	run '{"changed":false}' "$action"
	cmp "$dir/committed" "$dir/config/firewall"
	clean
	echo "PASS direct $scenario and repeat"

	scenario="$action-pending"
	reset_fixture "$before"
	native set firewall.local.input=REJECT
	cp "$dir/delta/firewall" "$dir/foreign"
	run '{"error":"firewall_changes_pending"}' "$action"
	cmp "$dir/original" "$dir/config/firewall"
	cmp "$dir/foreign" "$dir/delta/firewall"
	echo "PASS direct $scenario"

	for event in interleave same-option rebind mask; do
		scenario="$action-$event"
		reset_fixture "$before"
		case "$event" in
			interleave|same-option)
				run '{"error":"firewall_changes_pending"}' "$action" "$event"
				cmp "$dir/original" "$dir/config/firewall"
				if [ "$event" = interleave ]; then
					expected="firewall.local.input='REJECT'"
				else
					expected="firewall.wide.log='6'"
				fi
				[ "$(native changes firewall)" = "$expected" ] || fail 'foreign staging changed'
				printf '%s\n' "$expected" | cmp - "$dir/delta/firewall"
				;;
			rebind|mask)
				run '{"error":"wan_zone_identity_changed"}' "$action" "$event"
				if [ "$event" = rebind ]; then
					[ "$(native get firewall.wide.device)" = eth8 ] || fail 'replacement lost'
					[ "$(native get firewall.wide.log)" = "$before" ] || fail 'replacement modified'
				else
					[ "$(native get firewall.wide.log)" = 6 ] || fail 'newer mask lost'
				fi
				clean
				;;
		esac
		echo "PASS direct $scenario"
	done
done

# Replay a committed reorder after the saved private delta. Both zones
# start with the same mask so a mask-only comparison cannot detect it.
for action in enable disable; do
	scenario="anonymous-$action-reorder"
	if [ "$action" = enable ]; then before=2; else before=1; fi
	reset_fixture "$before"
	sed -e 's/^config zone .*/config zone/' -e "s/option log '4'/option log '$before'/" \
		"$dir/original" >"$dir/config/firewall"
	cp "$dir/config/firewall" "$dir/initial"
	native reorder 'firewall.@zone[1]=0'
	native commit firewall
	[ "$(native get 'firewall.@zone[0].name')" = lan ] || fail 'expected reordered zones'
	cp "$dir/config/firewall" "$dir/reordered"
	mv "$dir/config/firewall" "$dir/replacement"
	mv "$dir/initial" "$dir/config/firewall"
	run '{"error":"wan_zone_identity_changed"}' "$action" anon-reorder
	cmp "$dir/reordered" "$dir/config/firewall"
	[ ! -s "$dir/delta/firewall" ] || fail 'unexpected public delta'
	echo "PASS direct $scenario"
done

scenario=delete-pending
reset_fixture 1
run '{"error":"firewall_changes_pending"}' disable delete-pending
cmp "$dir/original" "$dir/config/firewall"
printf "%s\n" "firewall.wide.log='6'" | cmp - "$dir/delta/firewall"
echo "PASS direct $scenario"

scenario=maximum-mask
reset_fixture 9999999998
run '{"changed":true}' enable
[ "$(native get firewall.wide.log)" = 9999999999 ] || fail 'truncated enabled mask'
run '{"changed":true}' disable
[ "$(native get firewall.wide.log)" = 9999999998 ] || fail 'truncated disabled mask'
clean
echo "PASS direct $scenario"

scenario=empty-mask
reset_fixture ""
# Follow the effective CLI view. Some libuci builds drop an empty option.
native show firewall.wide >"$dir/zone"
if grep -q '^firewall[.]wide[.]log=' "$dir/zone"; then
	run '{"error":"unsupported_fixture"}' enable
	cmp "$dir/original" "$dir/config/firewall"
else
	run '{"changed":true}' enable
	[ "$(native get firewall.wide.log)" = 1 ] || fail 'expected enabled mask'
fi
clean
echo "PASS direct $scenario"

scenario=list-mask
reset_fixture 2
sed "s/option log '2'/list log '2'/" "$dir/original" >"$dir/config/firewall"
cp "$dir/config/firewall" "$dir/original"
run '{"error":"unsupported_fixture"}' enable
cmp "$dir/original" "$dir/config/firewall"
clean
echo "PASS direct $scenario"

scenario=unsupported-mask
reset_fixture 10000000000
run '{"error":"unsupported_fixture"}' disable
cmp "$dir/original" "$dir/config/firewall"
clean
echo "PASS direct $scenario"

scenario=stale-writer
reset_fixture 2
printf "%s\n" "firewall.local.input='REJECT'" >"$dir/writer/firewall"
cp "$dir/writer/firewall" "$dir/foreign"
run '{"error":"writer_not_empty"}' enable
cmp "$dir/original" "$dir/config/firewall"
cmp "$dir/foreign" "$dir/writer/firewall"
clean
echo "PASS direct $scenario"

scenario=unparsed-pending
reset_fixture 2
printf '\n' >"$dir/delta/firewall"
cp "$dir/delta/firewall" "$dir/foreign"
run '{"error":"firewall_changes_pending"}' enable
cmp "$dir/original" "$dir/config/firewall"
cmp "$dir/foreign" "$dir/delta/firewall"
echo "PASS direct $scenario"
