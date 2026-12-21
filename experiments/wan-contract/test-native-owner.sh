#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Private real UCI on both sides. No service, installed worker or real reload.
set -eu
umask 077
: "${FWLIVE_TEST_UCI_NATIVE:?set an absolute native UCI path}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
[ -x "$FWLIVE_TEST_UCI_NATIVE" ] || exit 2
here=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
pkg=$here/../../openwrt-feed/luci-app-fwlive
control=$(mktemp -d /tmp/fw1505.XXXXXXXX)
trap 'rm -rf "$control"' EXIT
owner=$(mktemp -d /tmp/fw1505.XXXXXXXX)
trap 'rm -rf "$control" "$owner"' EXIT
readonly owner control
cp -R "$pkg/root" "$owner/root"
(cd "$pkg" && sh current/prepare.sh "$owner/root")
lib=$owner/root/usr/libexec
wan=$lib/fwlive-wan-native
cp "$here/direct-preflight.uc" "$here/owner-binding.uc" "$here/native-owner.uc" "$here/test-native-owner.uc" "$wan/"
for dir in "$control" "$owner"; do
	mkdir "$dir/config" "$dir/overrides" "$dir/delta" "$dir/writer"
	: >"$dir/lock"
	printf 'nf_log_ipv6\n' >"$dir/ipv6"
	printf 'lo\n' >"$dir/addresses"
done

fail() { echo "FAIL $action $event: $*" >&2; exit 1; }
clean_host() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || fail 'ambient UCI state'
	done
}
cli() {
	clean_host
	"$FWLIVE_TEST_UCI_NATIVE" -c "$dir/config" -C "$dir/overrides" -t "$dir/delta" "$@"
}
worker() {
	clean_host
	set -- -S -- "$wan/test-native-owner.uc" "$dir" "$1" "$action" "$event"
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then set -- -L "$UCODE_MODULE_DIR" "$@"; fi
	command "${UCODE_BIN:-ucode}" "$@"
}
# Stop at the first delegation. A test must never enter the shell writer.
# shellcheck disable=SC2329
adapter() (
	# shellcheck source=/dev/null
	. "$lib/fwlive-logging.sh"
	# shellcheck source=/dev/null
	. "$wan/toggle.sh"
	logger() { :; }
	uci() { exit 99; }
	enable_wan_logging() { exit 99; }
	disable_wan_logging() { exit 99; }
	reload_firewall() { exit 99; }
	wan_log_capture_toggle() { printf 'delegate'; return 1; }
	ucode() {
		[ "$#" = 3 ] || exit 1
		[ "$1" = -S ] || exit 1
		[ "$2" = /usr/libexec/fwlive-wan-native/preflight-entry.uc ] || exit 1
		[ "$3" = "$action" ] || exit 1
		worker control
	}
	native_wan_toggle "$action"
)
setup() {
	rm -f "$dir"/baseline "$dir"/baseline.legacy "$dir"/generation "$dir"/reload-intent \
		"$dir"/delta/firewall "$dir"/writer/firewall "$dir"/trace "$dir"/after
	printf 'nf_log_ipv4\n' >"$dir/ipv4"
	start=2
	if [ "$action" = disable ]; then start=3; fi
	if [ "$event" = noop ]; then start=$((start ^ 1)); fi
	file=$dir/config/firewall
	cat >"$file" <<CONFIG
config zone 'wide'
 option name 'wan'
 list network 'wan'
 list network 'lan'
 option input 'DROP'
 option log '$start'
config zone 'local'
 option name 'lan'
 option log '4'
CONFIG
	case "$event" in
		anonymous) sed -i "s/zone 'wide'/zone/" "$file" ;;
		policy) sed 's/DROP/KEEP/' "$file" >"$dir/after" ;;
		mask) sed "s/log '$start'/log '$((start + 4))'/" "$file" >"$dir/after" ;;
		reshape) sed -e "s/list network 'wan'/option network 'wan lan'/" -e "/list network 'lan'/d" "$file" >"$dir/after" ;;
		pending|busy|clear) cli set firewall.local.log=6 ;;
		legacy|replace)
			printf '2\n' >"$dir/baseline.legacy"
			cp "$dir/baseline.legacy" "$dir/after" ;;
		quoted) sed -i "s/list network 'wan'/list network 'wan lan'/" "$file" ;;
		empty) sed -i "s/list network 'lan'/list network ''/" "$file" ;;
		missing) printf 'NONE\n' >"$dir/ipv4" ;;
	esac
}
check_state() {
	[ "$(paste -sd ' ' "$dir/trace")" = "$trace" ] || fail "expected trace [$trace]"
	[ "$(cli get "firewall.$selector.log")" = "$mask" ] || fail 'WAN mask'
	[ ! -s "$dir/writer/firewall" ] || fail 'writer delta'
	case "$event" in
		pending|busy)
			[ "$(cli get firewall.local.log)" = 6 ] && [ -s "$dir/delta/firewall" ] || fail 'pending edit lost' ;;
		*)
			[ "$(cli get firewall.local.log)" = 4 ] && [ ! -s "$dir/delta/firewall" ] || fail 'local mask' ;;
	esac
	if [ "$generation" = 0 ]; then
		[ ! -e "$dir/generation" ] || fail generation
		cmp "$dir/reference" "$file" || fail 'unexpected write'
	else
		[ "$(cat "$dir/generation")" = "$generation" ] || fail 'generation'
	fi
	if [ "$action" = enable ] && [ "$generation" != 0 ]; then
		network='wan lan'
		if [ "$event" = empty ]; then network='wan '; fi
		printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\n%s\n\n%s\n%s\n' "$network" "$section" "$base" |
			cmp - "$dir/baseline" || fail 'baseline'
	else
		[ ! -e "$dir/baseline" ] || fail 'unexpected baseline'
	fi
	case "$event" in
		legacy|replace) printf '2\n' | cmp - "$dir/baseline.legacy" || fail 'legacy marker' ;;
		*) [ ! -e "$dir/baseline.legacy" ] || fail 'unexpected legacy marker' ;;
	esac
	if [ "$event" = rollback ]; then
		jq -e --arg action "$action" --arg target "$start" \
			'.generation == 2 and .action == $action and .target == $target' \
			"$dir/reload-intent" >/dev/null || fail 'compensation intent'
	else
		[ ! -e "$dir/reload-intent" ] || fail 'unexpected intent'
	fi
}
run_case() {
	setup
	case "$event" in
		policy|reshape) cp "$dir/after" "$dir/reference" ;;
		*) cp "$file" "$dir/reference" ;;
	esac
	selector=wide
	section=wide
	changed=true
	trace='handoff reload'
	generation=1
	mask=$((start ^ 1))
	base=$start
	error=
	zone='"wide"'
	failure=
	delegate=
	case "$event" in
		anonymous) selector='@zone[0]'; section=-; zone='"@zone[0]"' ;;
		noop) trace=handoff; mask=$start; base=2; changed=false ;;
		policy|reshape) trace='handoff retry'; error=wan_zone_identity_changed ;;
		mask) trace='handoff retry reload'; mask=$((mask + 4)); base=$((start + 4)) ;;
		pending) trace=handoff; error=firewall_changes_pending ;;
		busy) trace=handoff; error=lock_failed ;;
		clear) trace='handoff retry reload' ;;
		legacy) if [ "$action" = enable ]; then trace=handoff; error=legacy_baseline_present; fi ;;
		replace) trace='handoff retry'; error=rollback_tracking_failed ;;
		missing) if [ "$action" = enable ]; then trace=; error=nf_log_missing; fi ;;
		quoted) trace=; delegate=preflight ;;
		empty) if [ "$dir" = "$owner" ]; then trace=; delegate=binding; fi ;;
		rollback) generation=2; mask=$start; error=firewall_reload_failed ;;
		lost) failure=transaction; zone=null; error=rollback_tracking_failed ;;
		unmapped) failure=transaction; error=rollback_tracking_failed ;;
		capture-throw) failure=capture; zone=null; trace=; error=rollback_tracking_failed ;;
	esac
	case "$event:$trace" in
		noop:*|*reload) ;;
		*) generation=0; mask=$start ;;
	esac
	if [ "$dir" = "$control" ]; then
		result=$(adapter 2>"$dir/stderr")
		case "$event" in
			lost) grep -q 'lost reply after' "$dir/stderr" || fail 'lost reply injection' ;;
			capture-throw) grep -q 'capture interrupted' "$dir/stderr" || fail 'capture injection' ;;
			*) [ ! -s "$dir/stderr" ] || fail 'unexpected worker error' ;;
		esac
		if [ -n "$delegate" ]; then
			[ "$result" = delegate ] || fail "$result"
		else
			jq -e --arg error "$error" --argjson zone "$zone" --argjson changed "$changed" '
				. == (if $error == "" then {ok:true, changed:$changed, wan_zone:$zone}
					else {ok:false, changed:false, wan_zone:$zone, error:$error} end)
			' <<EOF_JSON >/dev/null || fail "$result"
$result
EOF_JSON
		fi
		before=$result
	else
		result=$(worker owner)
		if [ -n "$delegate" ]; then
			expected=$(jq -cn --arg reason "$delegate" '{kind:"delegate",reason:$reason}')
		elif [ "$event" = unmapped ]; then
			expected='{"kind":"failure","phase":"transaction","zone":"wide"}'
		elif [ -n "$failure" ]; then
			expected=$(jq -cn --arg phase "$failure" '{kind:"failure",phase:$phase}')
		else
			expected=$(jq -cn --argjson body "$before" '{kind:"reply",body:$body}')
		fi
		printf '%s\n' "$result" | jq -e --argjson expected "$expected" '. == $expected' >/dev/null || fail "$result"
	fi
	check_state
}
interrupt_case() {
	marker_mode=$1
	setup
	if [ "$marker_mode" = v2 ]; then
		printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan lan\n\nwide\n2\n' >"$dir/baseline"
	fi
	target=$((start ^ 1))
	clean_host
	set -- -S -- "$wan/test-native-owner.uc" "$dir" owner "$action" "$event"
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then set -- -L "$UCODE_MODULE_DIR" "$@"; fi
	python3 "$here/interrupt-owner.py" "${UCODE_BIN:-ucode}" "$@"
	mask=$target
	changed=false
	trace=handoff
	case "$event" in
		after-stage)
			mask=$start
			changed=true
			[ -s "$dir/writer/firewall" ] || fail 'lost private staging' ;;
		during-reload|before-reply) trace='handoff reload' ;;
	esac
	[ "$(paste -sd ' ' "$dir/trace")" = "$trace $event" ] || fail 'unexpected pre-kill trace'
	[ "$(cli get firewall.wide.log)" = "$mask" ] || fail 'wrong committed mask at death'
	[ "$(cat "$dir/generation")" = 1 ] || fail 'generation at death'
	[ ! -s "$dir/delta/firewall" ] || fail 'leaked observer delta'
	if [ "$event" != after-stage ]; then
		[ ! -s "$dir/writer/firewall" ] || fail 'leftover private staging'
	fi
	if [ "$action" = enable ] || { [ "$marker_mode" = v2 ] && [ "$event" != before-reply ]; }; then
		printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan lan\n\nwide\n2\n' | cmp - "$dir/baseline" || fail 'lost baseline'
	else
		[ ! -e "$dir/baseline" ] || fail 'unexpected baseline'
	fi
	trace='handoff reload'
	if [ "$event" = before-reply ]; then
		[ ! -e "$dir/reload-intent" ] || fail 'intent survived finalization'
		trace=handoff
	else
		jq -e --arg action "$action" --arg start "$start" --arg target "$target" '
			.generation == 1 and .action == $action and .previous == $start and .target == $target
		' "$dir/reload-intent" >/dev/null || fail 'missing recovery evidence'
	fi

	# An operator edit after a crash must survive an explicit retry.
	if [ "$event" = after-commit ]; then
		if [ -e "$dir/baseline" ]; then cp "$dir/baseline" "$dir/marker.saved"; fi
		cp "$dir/reload-intent" "$dir/intent.saved"
		cp "$file" "$dir/reference"
		cli set firewall.local.log=6
		cp "$dir/delta/firewall" "$dir/operator.saved"
		mv "$dir/trace" "$dir/committed"
		blocked=$(event=normal worker owner)
		printf '%s\n' "$blocked" | jq -e '
			. == {kind:"reply",body:{ok:false,changed:false,wan_zone:"wide",error:"firewall_changes_pending"}}
		' >/dev/null || fail "pending retry: $blocked"
		[ "$(cat "$dir/trace")" = handoff ] || fail 'unexpected reload'
		cmp "$dir/operator.saved" "$dir/delta/firewall" || fail 'operator edits changed'
		cmp "$dir/reference" "$file" || fail 'committed config changed'
		cmp "$dir/intent.saved" "$dir/reload-intent" || fail 'intent changed'
		[ "$(cat "$dir/generation")" = 1 ] || fail 'advanced generation'
		if [ "$action" = enable ] || [ "$marker_mode" = v2 ]; then
			cmp "$dir/marker.saved" "$dir/baseline" || fail 'marker changed'
		else
			[ ! -e "$dir/baseline" ] || fail 'marker created'
		fi
		cli revert firewall.local.log
	fi

	# A separate, explicit request after inspecting the interrupted state.
	mv "$dir/trace" "$dir/interrupted"
	result=$(event=normal worker owner)
	printf '%s\n' "$result" | jq -e --argjson changed "$changed" '
		. == {kind:"reply",body:{ok:true,changed:$changed,wan_zone:"wide"}}
	' >/dev/null || fail "retry: $result"
	selector=wide
	section=wide
	base=2
	generation=2
	mask=$target
	check_state
	echo "PASS $action $event ($marker_mode) and explicit retry"
}

if [ "${1:-}" = --interruptions ]; then
	dir=$owner
	for action in enable disable; do
		for event in after-stage after-commit during-reload before-reply; do
			interrupt_case unmarked
			if [ "$action" = disable ]; then interrupt_case v2; fi
		done
	done
	exit 0
fi

for action in enable disable; do
	for event in normal anonymous noop policy mask reshape pending busy clear legacy replace missing quoted empty rollback lost unmapped capture-throw; do
		dir=$control
		run_case
		dir=$owner
		run_case
		if [ "$event" != empty ]; then
			for path in config/firewall generation baseline baseline.legacy reload-intent delta/firewall trace; do
				if [ -e "$control/$path" ] || [ -e "$owner/$path" ]; then
					cmp "$control/$path" "$owner/$path" || fail "$path differs"
				fi
			done
		fi
		echo "PASS $action $event"
	done
done
