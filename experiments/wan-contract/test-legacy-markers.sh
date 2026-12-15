# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=sh
# Sourced in a subshell by test-preflight.sh with its private UCI and state paths.
set -eu
: "${here:?}" "${fixture:?}" "${wan:?}" "${file:?}" "${delta:?}"
cp "$here/test-legacy-markers.uc" "$wan/"
legacy=$fixture/baseline.legacy
v2=$fixture/baseline
intent=$fixture/reload-intent
logger() { :; }
reload_firewall() {
	printf 'reload\n' >"$fixture/reloads"
	case "$event" in
		operator-ordinal)
			uci set 'firewall.@zone[0].log=3'
			uci reorder firewall.local=0
			uci commit firewall ;;
		operator-*)
			if [ "$event" = operator-rebind ]; then uci set firewall.wide.device=eth8; fi
			if [ "$event" = operator-input ]; then uci set firewall.wide.input=DROP; fi
			uci set firewall.wide.log=3
			uci commit firewall
			[ "$event" != operator-fail ] ;;
		*) [ "$event" = ok ] ;;
	esac
}
reset_legacy() {
	rm -f "$v2" "$intent" "$fixture/generation" "$fixture/reloads" "$delta" "$fixture/writer/firewall"
	printf '002\n' >"$legacy"
	if [ "$layout" = both ]; then
		printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\nwide\n004\n' >"$v2"
		cp "$v2" "$fixture/v2.saved"
	fi
	cat >"$file" <<CONFIG
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '$1'
CONFIG
	if [ "${event:-}" = operator-ordinal ]; then
		sed -i "s/^config zone 'wide'$/config zone/" "$file"
		printf "config zone 'local'\n\toption name 'lan'\n" >>"$file"
	fi
}
assert_markers() {
	printf '002\n' | cmp - "$legacy"
	if [ "$layout" = both ]; then
		cmp "$v2" "$fixture/v2.saved"
	else
		[ ! -e "$v2" ]
	fi
}
native_legacy() {
	uc -S -- "$wan/test-legacy-markers.uc" "$fixture" "$@"
}
compare_legacy() {
	action=$1
	event=$3
	mask_key=firewall.wide.log
	if [ "$event" = operator-ordinal ]; then mask_key='firewall.@zone[1].log'; fi
	reset_legacy "$2"
	expected=$("${action}_wan_logging")
	assert_markers
	value=$(uci -q get "$mask_key" || :)
	generation=$(cat "$fixture/generation" 2>/dev/null || :)
	reloads=$(cat "$fixture/reloads" 2>/dev/null || :)
	reset_legacy "$2"
	actual=$(native_legacy "$action" "$event")
	printf '%s' "$actual" | jq -e --argjson expected "$expected" '. == $expected' >/dev/null ||
		{ echo "legacy $action $2 $event: $actual vs $expected" >&2; exit 1; }
	[ "$(uci -q get "$mask_key" || :)" = "$value" ]
	[ "$(cat "$fixture/generation" 2>/dev/null || :)" = "$generation" ]
	[ "$(cat "$fixture/reloads" 2>/dev/null || :)" = "$reloads" ]
	[ ! -s "$delta" ]
	[ ! -s "$fixture/writer/firewall" ]
	assert_markers
	if [ "${event#operator-}" != "$event" ]; then
		[ "$value" = 3 ]
		if [ "$event" = operator-input ]; then [ "$(uci get firewall.wide.input)" = DROP ]; fi
		case "$event" in
			operator-rebind|operator-ordinal) printf '%s' "$actual" | jq -e '.ok and .changed == false' >/dev/null ;;
			operator-fail) printf '%s' "$actual" | jq -e '.error == "firewall_reload_failed"' >/dev/null ;;
			*) printf '%s' "$actual" | jq -e '.error == "firewall_commit_raced" and .changed == false' >/dev/null ;;
		esac
		if [ "$event" = operator-compete ]; then jq -e '.action == "enable"' "$intent" >/dev/null; fi
	elif [ "$event" = ok ]; then
		[ ! -e "$intent" ]
	else
		jq -e '.baseline == null and .action == "disable" and (keys | length) == 6' "$intent" >/dev/null
		native_legacy disable fallback
	fi
}
for layout in old both; do
	compare_legacy enable 002 ok
	compare_legacy enable 003 ok
	compare_legacy disable 002 ok
	compare_legacy disable 003 ok
	compare_legacy disable 1 ok
	compare_legacy disable 003 fail
	reset_legacy 3
	if restore_wan_log_baseline; then exit 1; fi
	assert_markers
	[ "$(uci get firewall.wide.log)" = 3 ]
	[ ! -e "$fixture/reloads" ]
done
echo 'PASS legacy and conflicting V2 markers match stock toggles, rollback and uninstall refusal'
layout=both
for edit in operator-on operator-input operator-compete operator-ordinal operator-rebind operator-fail; do
	compare_legacy disable 2 "$edit"
done
echo 'PASS already-off Disable reports an operator on-mask only for the same WAN after successful reload'
layout=old
reset_legacy 3
: >"$legacy"
chmod 0644 "$legacy"
native_legacy enable ok | jq -e '.ok and (.changed == false)' >/dev/null
native_legacy disable ok | jq -e '.ok and .changed' >/dev/null
native_legacy enable ok | jq -e '.error == "legacy_baseline_present"' >/dev/null
[ -f "$legacy" ] && [ ! -s "$legacy" ] && [ ! -e "$v2" ] || exit 1
[ "$(stat -c %a "$legacy")" = 644 ]
chmod 0600 "$legacy"
layout=both
reset_legacy 3
uci set firewall.wide.log=2
cp "$delta" "$fixture/pending"
for action in enable disable; do
	native_legacy "$action" ok | jq -e '.error == "firewall_changes_pending"' >/dev/null
	(
		flock -n 8
		native_legacy "$action" ok | jq -e '.error == "lock_failed"' >/dev/null
	) 8>>"$fixture/lock"
done
cmp "$delta" "$fixture/pending"
[ ! -e "$fixture/generation" ]
assert_markers
for event in before-lock stage marker v2 generation intent; do
	reset_legacy 3
	reply=$(native_legacy disable "$event")
	case "$event" in
		before-lock) error=rollback_tracking_failed; mask=3 ;;
		stage) error=wan_zone_identity_changed; mask=3 ;;
		*) error=firewall_reload_failed; mask=2 ;;
	esac
	printf '%s' "$reply" | jq -e --arg error "$error" '.error == $error' >/dev/null
	[ "$(uci get firewall.wide.log)" = "$mask" ]
	[ ! -s "$fixture/writer/firewall" ]
	if [ "$event" = intent ]; then jq -e '.action == "enable"' "$intent" >/dev/null; fi
	if [ "$event" = v2 ]; then printf 'operator\n' | cmp - "$v2"; else assert_markers; fi
done
reset_legacy 3
native_legacy disable intent-success | jq -e '.ok and .changed' >/dev/null
jq -e '.action == "enable"' "$intent" >/dev/null
assert_markers
echo 'PASS pending edits and contention precede legacy decisions and competing state blocks compensation'
