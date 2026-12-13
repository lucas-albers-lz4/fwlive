#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# The extracted hook and adapter invoke the logging and reload callbacks.
# shellcheck disable=SC2329
# Sourced by native.sh after installing the private UCI and reload functions.
: "${WORK:?run native.sh --prerm}" "${ROOT:?}"
makefile="$ROOT/openwrt-feed/luci-app-fwlive/Makefile"
version=$(sed -n 's/^PKG_VERSION:=//p' "$makefile")
release=$(sed -n 's/^PKG_RELEASE:=//p' "$makefile")
scenario=extract
[ -n "$version" ] && [ -n "$release" ] || fail 'missing package version'
# Use the already sourced adapter. Sourcing the installed helper here would
# replace the reload stub. Require exactly one matching line before running.
awk '
	$0 == "define Package/luci-app-fwlive/prerm" { active=1; next }
	active && $0 == "endef" { done=1; exit }
	active && $0 == ". /usr/libexec/fwlive-logging.sh" { sources++; next }
	active { gsub(/\$\$/, "$"); print }
	END { if (!done || sources != 1) exit 1 }
' "$makefile" >"$WORK/prerm" || fail 'unexpected hook format'

run_hook() (
	# A package script exits its shell. Keep the caller alive for assertions.
	export IPKG_INSTROOT=/
	export PKG_UPGRADE="$1"
	shift
	logger() { printf '%s\n' "$*" >>"$WORK/messages"; }
	# shellcheck disable=SC1090,SC1091
	. "$WORK/prerm"
)
unchanged() {
	cmp -s "$WORK/committed" "$WORK/config/firewall" || fail 'committed config changed'
	cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'saved marker changed'
	cmp -s "$WORK/generation" "$FWLIVE_WAN_LOG_GENERATION_FILE" || fail 'generation changed'
	[ ! -e "$WORK/reloads" ] || fail 'unexpected reload'
}
check_staging() {
	actual=$(native changes firewall) || fail 'could not inspect staged changes'
	[ "$actual" = "$pending" ] || fail 'staged edits changed'
}
for scenario in opkg-remove apk-remove pending operator-edit locked reload-retry; do
	reset_fixture
	rm -f "$WORK/messages"
	before=$(native export firewall)
	setup_enabled
	[ "$(native get firewall.wide.log)" = 3 ] || fail 'expected enabled mask'
	case "$scenario" in
		pending) native set firewall.local.input=REJECT ;;
		operator-edit)
			native set firewall.wide.log=5
			native commit firewall ;;
	esac
	cp "$WORK/config/firewall" "$WORK/committed"
	cp "$FWLIVE_WAN_LOG_GENERATION_FILE" "$WORK/generation"
	pending=$(native changes firewall)
	# Upgrade paths must leave the saved state for the next package.
	run_hook 0 wrapper upgrade
	unchanged
	check_staging
	run_hook 1 "$version-r$release"
	unchanged
	[ ! -e "$WORK/messages" ] || fail 'upgrade attempted restore'
	check_staging
	case "$scenario" in
		opkg-remove) run_hook 0 wrapper remove ;;
		locked)
			(
				flock -n 8 || fail 'could not hold fixture lock'
				WAN_LOG_LOCK_WAIT_SEC=0 run_hook 0 "$version-r$release"
			) 8>>"$FWLIVE_WAN_LOG_LOCK_FILE"
			grep -q 'lock unavailable' "$WORK/messages" || fail 'hook missed lock contention' ;;
		reload-retry)
			( reload_firewall() { echo attempted >"$WORK/attempt"; return 1; }
			  run_hook 0 "$version-r$release" )
			[ -s "$WORK/attempt" ] || fail 'expected reload failure'
			grep -q 'restore failed during uninstall' "$WORK/messages" || fail 'missing failure log'
			cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'lost retry marker'
			[ "$(native export firewall)" = "$before" ] || fail 'restore not committed'
			assert_clean_delta 'failed reload left staged edits'
			rm "$WORK/messages"
			run_hook 0 "$version-r$release" ;;
		*) run_hook 0 "$version-r$release" ;;
	esac
	case "$scenario" in
		pending|operator-edit|locked)
			unchanged
			grep -q 'restore failed during uninstall' "$WORK/messages" || fail 'missing refusal log'
			if [ "$scenario" = pending ]; then
				[ -n "$pending" ] || fail 'foreign edit missing'
			fi
			check_staging ;;
		*)
			[ ! -e "$WORK/messages" ] || fail 'unexpected uninstall warning'
			[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker retained'
			[ "$(native export firewall)" = "$before" ] || fail 'firewall differs after restore'
			assert_clean_delta 'restore left staged changes'
			[ "$(wc -l <"$WORK/reloads")" -eq 1 ] || fail 'expected one successful reload' ;;
	esac
	echo "PASS prerm-$scenario"
done
