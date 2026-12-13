# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=sh
# Sourced by test-lifecycle.sh. Ordinals are observations, never marker keys.
set -eu
: "${dir:?run test-lifecycle.sh}"
reset_anonymous() {
	reset_fixture "$1"
	sed 's/^config zone .*/config zone/' "$dir/original" >"$dir/config/firewall"
}
swap_zones() {
	native reorder 'firewall.@zone[0]=1'
	native commit firewall
}
check_anonymous() {
	wan="firewall.@zone[$1]"
	lan="firewall.@zone[$((1 - $1))]"
	[ "$(native get "$wan.name")" = wan ] || fail 'wrong WAN ordinal'
	[ "$(native get "$wan.log")" = "$2" ] || fail "expected WAN mask $2"
	[ "$(native get "$lan.name")" = lan ] || fail 'wrong LAN ordinal'
	[ "$(native get "$lan.log")" = 4 ] || fail 'LAN mask changed'
	[ ! -s "$dir/delta/firewall" ] || fail 'unexpected pending changes'
	[ "$(cat "$dir/generation")" = "$3" ] || fail "expected generation $3"
	awk -v count="$4" '$0 != "reload" {exit 1} END {if (NR != count) exit 1}' "$dir/reloads" ||
		fail "expected $4 reloads"
}
anonymous_marker() {
	printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\n-\n%s\n' "$1" |
		cmp - "$dir/baseline" || fail 'expected anonymous marker'
}

scenario=anonymous-direct-to-shell
reset_anonymous 002
run true enable
check_anonymous 0 3 1 1
anonymous_marker 002
swap_zones
shell_action restore
check_anonymous 1 002 2 2
marker absent
echo "PASS lifecycle $scenario"

scenario=anonymous-shell-to-direct
reset_anonymous 08
shell_action enable >"$dir/shell-response"
check_anonymous 0 9 1 1
anonymous_marker 08
swap_zones
run true restore
check_anonymous 1 08 2 2
marker absent
echo "PASS lifecycle $scenario"

scenario=anonymous-rollback
reset_anonymous 06
swap_zones
run firewall_reload_failed enable fail
check_anonymous 1 06 2 1
anonymous_marker 06
run true enable
run firewall_reload_failed disable fail
check_anonymous 1 7 5 3
anonymous_marker 06
echo "PASS lifecycle $scenario"

# Change only the section binding. No action may adopt the other marker.
for binding in wide -; do
	if [ "$binding" = wide ]; then
		scenario=anonymous-with-named-marker
		reset_anonymous 3
	else
		scenario=named-with-anonymous-marker
		reset_fixture 3
	fi
	printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\n%s\n2\n' "$binding" >"$dir/baseline"
	cp "$dir/baseline" "$dir/saved"
	cp "$dir/config/firewall" "$dir/before"
	for action in restore disable enable; do
		run state_failed "$action"
		cmp "$dir/saved" "$dir/baseline"
		cmp "$dir/before" "$dir/config/firewall"
		[ ! -e "$dir/generation" ] && [ ! -e "$dir/reloads" ] || fail 'unexpected side effects'
	done
	echo "PASS lifecycle $scenario"
done

scenario=anonymous-duplicate-wan
reset_anonymous 2
native set 'firewall.@zone[1].name=wan'
native commit firewall
cp "$dir/config/firewall" "$dir/before"
run unsupported_fixture enable
cmp "$dir/before" "$dir/config/firewall"
[ ! -e "$dir/generation" ] && [ ! -e "$dir/reloads" ] || fail 'unexpected side effects'
marker absent
echo "PASS lifecycle $scenario"

scenario=named-after-reorder
reset_fixture 2
run true enable
swap_zones
run true restore
check 2 2 2
marker absent
echo "PASS lifecycle $scenario"

scenario=mixed-binding
reset_fixture 2
sed "s/^config zone 'wide'/config zone/" "$dir/original" >"$dir/config/firewall"
cp "$dir/config/firewall" "$dir/before"
run unsupported_fixture enable
cmp "$dir/before" "$dir/config/firewall"
[ ! -e "$dir/generation" ] && [ ! -e "$dir/reloads" ] || fail 'unexpected side effects'
marker absent
echo "PASS lifecycle $scenario"
