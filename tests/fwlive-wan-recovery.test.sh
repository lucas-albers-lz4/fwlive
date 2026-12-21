#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run the installed shell routes, substituting the worker and UCI boundaries.
set -eu
umask 077
pkg=$(CDPATH='' cd -- "$(dirname "$0")/../openwrt-feed/luci-app-fwlive" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R "$pkg/root" "$work/root"
(cd "$pkg" && sh current/prepare.sh "$work/root")
lib=$work/root/usr/libexec
wan=/usr/libexec/fwlive-wan-native
toggle=$work/root$wan/toggle.sh
trace=$work/trace
export FWLIVE_WAN_LOG_BASELINE_FILE="$work/baseline"
export FWLIVE_WAN_LOG_LOCK_FILE="$work/lock"
export FWLIVE_WAN_LOG_GENERATION_FILE="$work/generation"

# Only redirect filesystem lookups. Keep the fixed ucode argv paths for checks.
# shellcheck disable=SC2016 # Expand the variable when sourcing the staged helper.
sed -i 's|/etc/fwlive/wan-log-baseline-v2|"$FWLIVE_WAN_LOG_BASELINE_FILE"|g' "$toggle"
awk '
	$0 == "define Package/luci-app-fwlive/prerm" { active=1; next }
	active && $0 == "endef" { done=1; exit }
	active {
		gsub(/\$\$/, "$")
		gsub(/\/usr\/libexec\//, "\"$lib\"/")
		print
	}
	END { if (!done) exit 1 }
' "$pkg/Makefile" >"$work/prerm"

# Shell functions reached through sourced code or command substitutions.
# shellcheck disable=SC2329
logger() { printf '%s\n' "$*" >>"$work/messages"; }
# shellcheck disable=SC2329
ucode() {
	[ "$1" = -S ] && [ -f "$work/root$2" ] || exit 1
	case "$2" in
		"$wan/preflight-entry.uc")
			echo "preflight $3" >>"$trace"
			printf fallback
			[ "$scenario" != preflight-failed ] ;;
		"$wan/installed-entry.uc")
			if [ "$3" = --check ]; then
				echo "check $4" >>"$trace"
				[ "$scenario" != refused ] || return 1
				printf identity
			else
				echo "transaction $3" >>"$trace"
				case "$3" in
					restore) [ "$4" = identity ] || exit 1 ;;
					enable|disable) [ "${10}" = identity ] || exit 1 ;;
				esac
				[ "$scenario" != failed ] || return 1
				[ "$3" = restore ] || printf '{"ok":true}\t'
			fi ;;
		*) exit 1 ;;
	esac
}
# shellcheck disable=SC2329
uci() {
	echo "uci $*" >>"$trace"
	[ "$*" = '-q show firewall' ] || return 1
	printf snapshot
}

assert_trace() {
	if [ "$(cat "$trace")" != "$1" ]; then
		echo "$scenario: expected [$1], saw [$(cat "$trace")]" >&2
		exit 1
	fi
}

test_toggles() (
	# shellcheck source=/dev/null
	. "$lib/fwlive-logging.sh"
	# shellcheck source=/dev/null
	. "$toggle"
	# shellcheck disable=SC2329,SC2034
	wan_log_capture_toggle() {
		echo "capture $1" >>"$trace"
		_toggle_capture_error=''
		zone=wide
		zone_json='"wide"'
		_firewall_show=snapshot
		WAN_LOG_OPERATION_WRITE_ID=wide
		WAN_LOG_OPERATION_NAME=wan
		WAN_LOG_OPERATION_NETWORK=wan
		WAN_LOG_OPERATION_DEVICE=eth0
		WAN_LOG_OPERATION_SECTION=wide
	}
	# shellcheck disable=SC2329
	enable_wan_logging() { echo "enable $1" >>"$trace"; }
	# shellcheck disable=SC2329
	disable_wan_logging() { echo "disable $1" >>"$trace"; }
	for action in enable disable; do
		for scenario in preflight-failed refused failed success; do
			: >"$trace"
			reply=$(native_wan_toggle "$action")
			expected="preflight $action"
			if [ "$scenario" != preflight-failed ]; then
				expected="$expected
capture $action
check $action"
			fi
			case "$scenario" in
				refused) expected="$expected
$action captured" ;;
				failed|success) expected="$expected
uci -q show firewall
transaction $action" ;;
			esac
			assert_trace "$expected"
			case "$scenario" in
				success) [ "$reply" = '{"ok":true}' ] ;;
				refused) [ -z "$reply" ] ;;
				*) case "$reply" in *'"error":"wan_logging_outcome_unknown"'*) ;; *) exit 1 ;; esac ;;
			esac
		done
	done
)
test_toggles
echo 'PASS explicit pre-transaction fallback and no replay on worker failure'

run_prerm() (
	: >"$trace"
	: >"$work/messages"
	export IPKG_INSTROOT=/ PKG_UPGRADE=0
	set -- remove
	# shellcheck source=/dev/null
	. "$work/prerm"
)

# A legacy marker has no identity. The real helper must retain it on removal.
scenario=legacy
printf '002\n' >"$work/baseline.legacy"
run_prerm
assert_trace ''
grep -q 'legacy marker has no zone identity' "$work/messages"
grep -q 'restore failed during uninstall' "$work/messages"
printf '002\n' | cmp - "$work/baseline.legacy"
rm "$work/baseline.legacy"

printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth0\nwide\n002\n' >"$work/saved"
cp "$work/saved" "$work/baseline"
scenario=success
run_prerm
assert_trace 'check restore
transaction restore'
[ ! -s "$work/messages" ]

scenario=failed
run_prerm
assert_trace 'check restore
transaction restore'
grep -q 'restore failed during uninstall' "$work/messages"
cmp "$work/saved" "$work/baseline"

# A refused identity check and an absent adapter both use the shell helper.
# Force the real helper to refuse before UCI by supplying a malformed record.
printf 'invalid\n' >"$work/baseline"
for scenario in refused absent; do
	if [ "$scenario" = absent ]; then rm "$toggle"; fi
	run_prerm
	if [ "$scenario" = refused ]; then assert_trace 'check restore'; else assert_trace ''; fi
	grep -q 'baseline read or format failed' "$work/messages"
	grep -q 'restore failed during uninstall' "$work/messages"
	printf 'invalid\n' | cmp - "$work/baseline"
done
echo 'PASS package removal preserves recovery information and never retries a failed transaction'
