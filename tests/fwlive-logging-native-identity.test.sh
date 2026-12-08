#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Opt-in native libuci checks for committed WAN section replacement/reorder.
set -eu
[ -n "${FWLIVE_TEST_UCI_NATIVE:-}" ] || { echo 'SKIP: FWLIVE_TEST_UCI_NATIVE is not set'; exit 0; }
mode=${1:?forward-reorder, forward-wan-reorder, already-on-reorder, forward-named-after-marker, already-on-named-after-marker, already-on-device-after-marker, forward-anon-after-marker, rollback-replacement, rollback-same-id, or rollback-multiline}
case "$mode" in forward-reorder|forward-wan-reorder|already-on-reorder|forward-named-after-marker|already-on-named-after-marker|already-on-device-after-marker|forward-anon-after-marker|rollback-replacement|rollback-same-id|rollback-multiline) ;; *) exit 2 ;; esac
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
umask 077
mkdir -p "$WORK/config" "$WORK/overrides" "$WORK/delta" "$WORK/state"
export FWLIVE_WAN_LOG_BASELINE_FILE="$WORK/state/baseline"
export FWLIVE_WAN_LOG_LOCK_FILE="$WORK/state/lock"
export FWLIVE_WAN_LOG_GENERATION_FILE="$WORK/state/generation"

native() {
	[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || return 125
	"$FWLIVE_TEST_UCI_NATIVE" -c "$WORK/config" -C "$WORK/overrides" -t "$WORK/delta" "$@"
}
uci() { native "$@"; }
. "$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh"
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
logger() { :; }
fail() { echo "FAIL: native identity $mode: $*" >&2; exit 1; }

if [ "$mode" = forward-reorder ] || [ "$mode" = forward-wan-reorder ] || [ "$mode" = already-on-reorder ]; then
	cat >"$WORK/config/firewall" <<'UCI_CONFIG'
config zone
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '2'

config zone
	option name 'lan'
	list network 'lan'
	option device 'br-lan'
	option log '2'
UCI_CONFIG
	if [ "$mode" = already-on-reorder ] || [ "$mode" = forward-wan-reorder ]; then
		if [ "$mode" = already-on-reorder ]; then
			native set 'firewall.@zone[0].log=3' || fail 'WAN setup failed'
			native set 'firewall.@zone[1].log=3' || fail 'LAN setup failed'
		else
			native set 'firewall.@zone[1].name=internet' || fail 'other WAN name setup failed'
			native set 'firewall.@zone[1].network=wan' || fail 'other WAN network setup failed'
		fi
		native commit firewall || fail 'setup commit failed'
		uci() {
			case "$*" in
				'-q get firewall.'*.log)
					if [ ! -e "$WORK/reordered" ]; then
						_value=$(native "$@") || return 1
						native reorder 'firewall.@zone[1]=0' || fail 'reorder failed'
						native commit firewall || fail 'reorder commit failed'
						: >"$WORK/reordered"
						printf '%s\n' "$_value"
						return 0
					fi
					;;
			esac
			native "$@"
		}
	else
		mv() {
			command mv "$@"
			if [ "${3:-}" = "$FWLIVE_WAN_LOG_BASELINE_FILE" ]; then
				native reorder 'firewall.@zone[1]=0' || fail 'reorder failed'
				native commit firewall || fail 'reorder commit failed'
			fi
		}
	fi
	reload_firewall() { : >"$WORK/reloaded"; }
	result=$(enable_wan_logging)
	case "$mode:$result" in
		forward-wan-reorder:*'"error":"baseline_snapshot_failed"'*) ;;
		*'"error":"wan_zone_identity_changed"'*) ;;
		*) fail "unexpected reply $result" ;;
	esac
	_reordered_name=lan
	[ "$mode" != forward-wan-reorder ] || _reordered_name=internet
	[ "$(native get 'firewall.@zone[0].name')" = "$_reordered_name" ] || fail 'reorder did not land'
	_expected=2
	[ "$mode" != already-on-reorder ] || _expected=3
	[ "$(native get 'firewall.@zone[0].log')" = "$_expected" ] || fail 'LAN mask changed'
	[ "$(native get 'firewall.@zone[1].log')" = "$_expected" ] || fail 'WAN mask changed'
	[ ! -e "$WORK/reloaded" ] || fail 'reload ran after aborted write'
	[ -z "$(native -q changes firewall)" ] || fail 'staged changes remained'
	[ "$mode" = forward-reorder ] || [ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'wrong marker published'
elif [ "$mode" = forward-named-after-marker ] || [ "$mode" = already-on-named-after-marker ]; then
	cat >"$WORK/config/firewall" <<'UCI_CONFIG'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '2'

config zone 'other'
	option name 'internet'
	list network 'wan'
	option device 'eth8'
	option log '2'
UCI_CONFIG
	_expected=2
	if [ "$mode" = already-on-named-after-marker ]; then
		native set firewall.wide.log=3 || fail 'already-on setup failed'
		native commit firewall || fail 'already-on setup commit failed'
		_expected=3
	fi
	mv() {
		command mv "$@"
		if [ "${3:-}" = "$FWLIVE_WAN_LOG_BASELINE_FILE" ]; then
			native reorder 'firewall.other=0' || fail 'named WAN reorder failed'
			native commit firewall || fail 'named WAN reorder commit failed'
		fi
	}
	reload_firewall() { : >"$WORK/reloaded"; }
	result=$(enable_wan_logging)
	case "$result" in *'"error":"wan_zone_identity_changed"'*) ;; *) fail "reordered selected WAN accepted: $result" ;; esac
	[ "$(native get 'firewall.@zone[0].name')" = internet ] || fail 'other WAN was not selected'
	[ "$(native get firewall.wide.log)" = "$_expected" ] || fail 'former WAN mask changed'
	[ "$(native get firewall.other.log)" = 2 ] || fail 'new WAN mask changed'
	[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'published marker was lost'
	[ ! -e "$WORK/reloaded" ] || fail 'reload ran after aborted write'
	[ -z "$(native -q changes firewall)" ] || fail 'staged changes remained'
elif [ "$mode" = already-on-device-after-marker ]; then
	cat >"$WORK/config/firewall" <<'UCI_CONFIG'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '3'
UCI_CONFIG
	mv() {
		command mv "$@"
		if [ "${3:-}" = "$FWLIVE_WAN_LOG_BASELINE_FILE" ]; then
			native set firewall.wide.device=eth8 || fail 'device change failed'
			native commit firewall || fail 'device change commit failed'
		fi
	}
	reload_firewall() { : >"$WORK/reloaded"; }
	result=$(enable_wan_logging)
	case "$result" in *'"error":"wan_zone_identity_changed"'*) ;; *) fail "changed device accepted: $result" ;; esac
	[ "$(native get firewall.wide.device)" = eth8 ] || fail 'operator device change was lost'
	[ "$(native get firewall.wide.log)" = 3 ] || fail 'already-on mask changed'
	[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'published marker was lost'
	[ ! -e "$WORK/reloaded" ] || fail 'reload ran after aborted no-op'
	[ -z "$(native -q changes firewall)" ] || fail 'staged changes remained'
elif [ "$mode" = forward-anon-after-marker ]; then
	cat >"$WORK/config/firewall" <<'UCI_CONFIG'
config zone
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '2'

config zone
	option name 'internet'
	list network 'wan'
	option device 'eth8'
	option log '2'
UCI_CONFIG
	mv() {
		command mv "$@"
		if [ "${3:-}" = "$FWLIVE_WAN_LOG_BASELINE_FILE" ]; then
			native reorder 'firewall.@zone[1]=0' || fail 'anonymous WAN reorder failed'
			native commit firewall || fail 'anonymous WAN reorder commit failed'
		fi
	}
	reload_firewall() { : >"$WORK/reloaded"; }
	result=$(enable_wan_logging)
	case "$result" in *'"error":"wan_zone_identity_changed"'*) ;; *) fail "reordered selected WAN accepted: $result" ;; esac
	[ "$(native get 'firewall.@zone[0].name')" = internet ] || fail 'other WAN was not selected'
	[ "$(native get 'firewall.@zone[0].log')" = 2 ] || fail 'new WAN mask changed'
	[ "$(native get 'firewall.@zone[1].log')" = 2 ] || fail 'former WAN mask changed'
	[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'published marker was lost'
	[ ! -e "$WORK/reloaded" ] || fail 'reload ran after aborted write'
	[ -z "$(native -q changes firewall)" ] || fail 'staged changes remained'
elif [ "$mode" = rollback-multiline ]; then
	cat >"$WORK/config/firewall" <<'UCI_CONFIG'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option description 'same
firewall.wide.log=OLD'
	option log '2'
UCI_CONFIG
	reload_firewall() { return 1; }
	result=$(enable_wan_logging)
	case "$result" in *'"error":"firewall_reload_failed"'*) ;; *) fail "unexpected reply $result" ;; esac
	[ "$(native get firewall.wide.log)" = 3 ] || fail 'ambiguous section authorized rollback'
	[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker lost'
else
	if [ "$mode" = rollback-same-id ]; then
		cat >"$WORK/config/firewall" <<'UCI_CONFIG'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '2'
UCI_CONFIG
		_replaced=wide
	else
		cat >"$WORK/config/firewall" <<'UCI_CONFIG'
config zone
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '2'
UCI_CONFIG
		_replaced='@zone[0]'
	fi
	reload_firewall() {
		printf '.\n' >>"$WORK/reloads"
		native delete "firewall.${_replaced}" || fail 'delete failed'
		native set firewall.wide=zone || fail 'replacement section failed'
		native set firewall.wide.name=wan || fail 'replacement name failed'
		native add_list firewall.wide.network=wan || fail 'replacement network failed'
		native set firewall.wide.device=eth9 || fail 'replacement device failed'
		native set firewall.wide.input=REJECT || fail 'replacement policy failed'
		native set firewall.wide.log=3 || fail 'replacement mask failed'
		native commit firewall || fail 'replacement commit failed'
		return 1
	}
	result=$(enable_wan_logging)
	case "$result" in *'"error":"firewall_reload_failed"'*) ;; *) fail "unexpected reply $result" ;; esac
	[ "$(native get firewall.wide.log)" = 3 ] || fail 'replacement mask overwritten'
	[ "$(native get firewall.wide.input)" = REJECT ] || fail 'replacement policy overwritten'
	[ "$(wc -l <"$WORK/reloads")" -eq 1 ] || fail 'unexpected reload count'
	[ -f "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker lost after failed reload'
	[ -z "$(native -q changes firewall)" ] || fail 'staged changes remained'
fi
[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || fail 'ambient UCI delta appeared'
echo "native identity $mode: passed"
