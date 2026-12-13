# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=sh
# Sourced by test-lifecycle.sh. Compare the entire effective configuration
# through the native CLI so every unselected section must survive both commits.
set -eu
: "${dir:?run test-lifecycle.sh}"

reset_layout() {
	reset_fixture 002
	cat >"$dir/config/firewall" <<'CONFIG'
config defaults
	option input 'REJECT'
config zone 'inside'
	option name 'lan'
	list network 'wan60'
	list network 'lan'
	option log '4'
config rule 'example'
	option name 'wan'
	option src 'lan'
	option log '6'
CONFIG
	case "$1" in
		implicit)
			selected=wan
			cat >>"$dir/config/firewall" <<'CONFIG'
config zone 'wan'
	option log '002'
CONFIG
			printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\n\n\nwan\n002\n' >"$dir/expected-marker"
			;;
		scalar)
			selected=external
			cat >>"$dir/config/firewall" <<'CONFIG'
config zone 'external'
	option name 'uplink'
	option network 'isp wan'
	list device 'eth9'
	list device 'eth10'
	option log '002'
CONFIG
			printf 'FWLIVE_WAN_LOG_BASELINE_V2\nuplink\nisp wan\neth9 eth10\nexternal\n002\n' >"$dir/expected-marker"
			;;
		renamed|multiple)
			selected='@zone[1]'
			cat >>"$dir/config/firewall" <<'CONFIG'
config zone
	option name 'internet'
	list network 'uplink'
	list network 'wan6'
	option device 'eth9'
	option log '002'
CONFIG
			printf 'FWLIVE_WAN_LOG_BASELINE_V2\ninternet\nuplink wan6\neth9\n-\n002\n' >"$dir/expected-marker"
			;;
		none) ;;
		*) fail 'unknown layout' ;;
	esac
	if [ "$1" = multiple ]; then
		# A later exact name match must not displace the first network match.
		cat >>"$dir/config/firewall" <<'CONFIG'
config zone 'backup'
	option name 'wan'
	list network 'wan'
	option log '8'
CONFIG
	fi
	cat >>"$dir/config/firewall" <<'CONFIG'
config zone
	option name 'guest'
	list network 'guest'
	option log '0'
config forwarding
	option src 'guest'
	option dest 'lan'
CONFIG
	native show firewall >"$dir/layout-before"
}
check_layout() {
	native show firewall >"$dir/layout-after"
	cmp "$dir/$1" "$dir/layout-after" || fail 'unexpected configuration change'
	[ ! -s "$dir/delta/firewall" ] || fail 'left pending changes'
	[ "$(cat "$dir/generation")" = "$2" ] || fail "expected generation $2"
	[ "$(wc -l <"$dir/reloads")" -eq "$2" ] || fail "expected $2 reloads"
}

for layout in implicit renamed multiple scalar; do
	for writer in direct shell; do
		scenario="layout-$layout-$writer"
		reset_layout "$layout"
		awk -v key="firewall.$selected.log=" '
			index($0, key) == 1 { sub(/002/, "3"); count++ }
			{ print }
			END { if (count != 1) exit 1 }
		' "$dir/layout-before" >"$dir/layout-enabled"
		if [ "$writer" = direct ]; then
			run true enable
		else
			shell_action enable >"$dir/shell-response"
			jq -e '.ok == true and .changed == true' "$dir/shell-response" >/dev/null
		fi
		[ "$(native get "firewall.$selected.log")" = 3 ] || fail 'wrong selected mask'
		check_layout layout-enabled 1
		cmp "$dir/expected-marker" "$dir/baseline"
		if [ "$writer" = direct ]; then shell_action restore; else run true restore; fi
		check_layout layout-before 2
		marker absent
		echo "PASS lifecycle $scenario"
	done
done

scenario="layout-no-candidate"
reset_layout none
shell_action enable >"$dir/shell-response"
jq -e '.ok == false and .error == "no_wan_zone"' "$dir/shell-response" >/dev/null
run unsupported_fixture enable
run unsupported_fixture disable
native show firewall >"$dir/layout-after"
cmp "$dir/layout-before" "$dir/layout-after"
[ ! -s "$dir/delta/firewall" ] || fail 'left pending changes'
[ ! -e "$dir/generation" ] && [ ! -e "$dir/reloads" ] || fail 'unexpected side effects'
marker absent
echo "PASS lifecycle $scenario"

# Refuse an ambiguous first candidate even with a valid later match.
for layout in unnamed duplicate; do
	scenario="layout-$layout"
	reset_layout multiple
	case "$layout" in
		unnamed) native delete 'firewall.@zone[1].name' ;;
		duplicate) native set 'firewall.@zone[2].name=internet' ;;
	esac
	native commit firewall
	cp "$dir/config/firewall" "$dir/before"
	shell_action enable >"$dir/shell-response"
	jq -es 'length == 1 and (.[0] | .ok == false and .error == "baseline_snapshot_failed")' \
		"$dir/shell-response" >/dev/null || fail "unexpected shell reply $(cat "$dir/shell-response")"
	cmp "$dir/before" "$dir/config/firewall"
	[ ! -s "$dir/delta/firewall" ] || fail 'shell left pending changes'
	[ ! -e "$dir/generation" ] && [ ! -e "$dir/reloads" ] || fail 'shell side effects'
	marker absent
	run unsupported_fixture enable
	run unsupported_fixture disable
	cmp "$dir/before" "$dir/config/firewall"
	[ ! -s "$dir/delta/firewall" ] || fail 'left pending changes'
	[ ! -e "$dir/generation" ] && [ ! -e "$dir/reloads" ] || fail 'unexpected side effects'
	marker absent
	echo "PASS lifecycle $scenario"
done

scenario="layout-marker-rebind"
reset_layout renamed
run true enable
cp "$dir/baseline" "$dir/saved"
native set 'firewall.@zone[1].device=eth8'
native commit firewall
cp "$dir/config/firewall" "$dir/before"
run state_failed restore
cmp "$dir/before" "$dir/config/firewall"
cmp "$dir/saved" "$dir/baseline"
[ "$(cat "$dir/generation")" = 1 ] && [ "$(wc -l <"$dir/reloads")" -eq 1 ] || fail 'unexpected side effects'
echo "PASS lifecycle $scenario"
