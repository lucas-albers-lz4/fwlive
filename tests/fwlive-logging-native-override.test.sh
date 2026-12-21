#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Exercise the real shell fallback and independent removal with a private libuci.
set -eu
: "${FWLIVE_TEST_UCI_NATIVE:?set an absolute native UCI path}"
umask 077
work=$(mktemp -d /tmp/fw1718.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
mkdir "$work/base" "$work/delta" "$work/overrides"
export FWLIVE_WAN_LOG_BASELINE_FILE="$work/marker"
export FWLIVE_WAN_LOG_GENERATION_FILE="$work/generation"
export FWLIVE_WAN_LOG_LOCK_FILE="$work/lock"
base=$work/base/firewall
overlay=$work/overrides/firewall
helper=openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh
# Relocate the literal path in this copy only. The installed check has no
# environment switch to suppress an override.
sed "s|/var/run/uci/firewall|$overlay|g" "$helper" >"$work/logging.sh"
# shellcheck source=openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh
. "$work/logging.sh"
native() {
	[ ! -e /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || return 125
	"$FWLIVE_TEST_UCI_NATIVE" -c "$work/base" -C "$work/overrides" -t "$work/delta" "$@"
}
uci() { native "$@"; }
compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
logger() { echo "$*" >>"$work/log"; }
reload_firewall() {
	echo reload >>"$work/reloads"
	if [ "${inject_override:-no}" = yes ]; then
		cp "$base" "$overlay"
	fi
}
refused() {
	result=$("$@")
	case "$result" in
		*'"changed":false'*'"error":"firewall_override_present"'*) ;;
		*) echo "Unexpected $1 reply: $result" >&2; exit 1 ;;
	esac
}
cat >"$base" <<'UCI'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option log '7'
UCI
cp "$base" "$work/original"
# The override appears after capture but before the toggle takes the lock.
wan_log_capture_toggle enable
sed "s/log '7'/log '6'/" "$base" >"$overlay"
cp "$overlay" "$work/temporary"
[ "$(uci get firewall.wide.log)" = 6 ]
refused enable_wan_logging captured
refused enable_wan_logging
refused disable_wan_logging
cmp "$overlay" "$work/temporary"
rm "$overlay"
restore_wan_log_baseline
cmp "$base" "$work/original"
[ ! -e "$work/marker" ] && [ ! -e "$work/generation" ] || exit 1
[ ! -s "$work/delta/firewall" ] && [ ! -e "$work/reloads" ] || exit 1

# Identical masks can still refer to different files. Protect the old
# marker and both files until the original configuration is active again.
enable_wan_logging >/dev/null
cp "$work/marker" "$work/saved"
cp "$base" "$overlay"
refused disable_wan_logging
if restore_wan_log_baseline; then exit 1; fi
cmp "$work/marker" "$work/saved"
cmp "$base" "$work/original"
cmp "$overlay" "$work/original"
rm "$overlay"
ln -s "$work/missing" "$overlay"
refused enable_wan_logging
if restore_wan_log_baseline; then exit 1; fi
cmp "$work/marker" "$work/saved"
rm "$overlay"
restore_wan_log_baseline
[ "$(uci get firewall.wide.log)" = 6 ]
[ ! -e "$work/marker" ]
[ "$(wc -l < "$work/reloads")" -eq 1 ]
# A replacement between staging and commit makes even a matching delta
# ambiguous. Preserve it for inspection without committing either file.
cp "$base" "$work/after"
uci() {
	native "$@" || return $?
	if [ "$1" = set ]; then
		cp "$base" "$overlay"
		if [ "$foreign" = yes ]; then
			# The same-looking option now belongs to the replacement writer.
			native -q revert firewall.wide.log
			native set firewall.wide.log=7
			native set firewall.foo=rule
		fi
		native changes firewall >"$work/staged"
	fi
}
for foreign in no yes; do
	if [ "$foreign" = no ]; then
		refused enable_wan_logging
	else
		case "$(enable_wan_logging)" in
			*'"changed":false'*'"error":"firewall_changes_pending"'*) ;;
			*) exit 1 ;;
		esac
		grep -q '^firewall.foo=' "$work/staged"
	fi
	grep -q '^firewall.wide.log=' "$work/staged"
	native changes firewall >"$work/check"
	cmp "$work/staged" "$work/check"
	cmp "$work/after" "$base"
	cmp "$work/after" "$overlay"
	[ -f "$work/marker" ]
	[ "$(wc -l < "$work/reloads")" -eq 1 ]
	rm "$overlay" "$work/delta/firewall" "$work/marker"
done
# A matching override appearing during unlocked reload must not authorize
# marker cleanup. Both actions have already committed the persistent mask.
uci() { native "$@"; }
for action in restore disable; do
	enable_wan_logging >/dev/null
	[ "$(native get firewall.wide.log)" = 7 ]
	cp "$work/marker" "$work/saved"
	inject_override=yes
	: >"$work/log"
	if [ "$action" = restore ]; then
		if restore_wan_log_baseline; then exit 1; fi
	else
		case "$(disable_wan_logging)" in
			*'"ok":true,"changed":true'*) ;;
			*) exit 1 ;;
		esac
	fi
	inject_override=no
	cmp "$work/marker" "$work/saved"
	cmp "$base" "$overlay"
	grep -Fq 'runtime firewall override present after reload' "$work/log"
	rm "$overlay"
	[ "$(native get firewall.wide.log)" = 6 ]
	cp "$base" "$work/committed"
	restore_wan_log_baseline
	cmp "$base" "$work/committed"
	[ ! -e "$work/marker" ]
done
echo 'PASS native UCI override refusal, marker retention and recovery'
