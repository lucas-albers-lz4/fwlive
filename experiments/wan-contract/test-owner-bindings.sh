#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Host-only. Cross-check the actual v2 marker across native and shell owners.
set -eu
umask 077
: "${FWLIVE_TEST_UCI_NATIVE:?set to an absolute native UCI executable}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
[ -x "$FWLIVE_TEST_UCI_NATIVE" ] || exit 2
here=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
pkg=$here/../../openwrt-feed/luci-app-fwlive
fixture=$(mktemp -d /tmp/fw1505.XXXXXXXX)
readonly fixture
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/config" "$fixture/overrides" "$fixture/delta" "$fixture/writer"
cp -R "$pkg/root" "$fixture/root"
(cd "$pkg" && sh current/prepare.sh "$fixture/root")
lib=$fixture/root/usr/libexec
wan=$lib/fwlive-wan-native
cp "$here/owner-binding.uc" "$here/test-owner-bindings.uc" "$wan/"
printf 'nf_log_ipv4\n' >"$fixture/ipv4"
printf 'nf_log_ipv6\n' >"$fixture/ipv6"
printf 'lo\n' >"$fixture/addresses"
: >"$fixture/lock"
fail() { echo "FAIL $field $shape: $*" >&2; exit 1; }
clean_host() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall "$fixture/overrides/firewall"; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
	done
}
native() {
	clean_host
	"$FWLIVE_TEST_UCI_NATIVE" -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" "$@"
}
worker() {
	clean_host
	set -- -S -- "$wan/test-owner-bindings.uc" "$fixture" "$@"
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then set -- -L "$UCODE_MODULE_DIR" "$@"; fi
	"${UCODE_BIN:-ucode}" "$@"
}
# shellcheck disable=SC2034,SC2329
shell_action() (
	FWLIVE_WAN_LOG_BASELINE_FILE="$fixture/baseline"
	FWLIVE_WAN_LOG_LOCK_FILE="$fixture/lock"
	FWLIVE_WAN_LOG_GENERATION_FILE="$fixture/generation"
	FWLIVE_NF_LOG_IPV4_PATH="$fixture/ipv4"
	FWLIVE_NF_LOG_IPV6_PATH="$fixture/ipv6"
	FWLIVE_IPV6_AVAILABLE_PATH="$fixture/addresses"
	# shellcheck source=/dev/null
	. "$lib/fwlive-logging.sh"
	uci() ( native "$@" )
	logger() { :; }
	reload_firewall() { echo reload >>"$fixture/reloads"; }
	case "$1" in
		enable) enable_wan_logging ;;
		restore) restore_wan_log_baseline ;;
		probe)
			wan_log_baseline_read "$fixture/baseline" || exit 1
			wan_log_zone_identity_capture wide || exit 1
			if wan_log_baseline_identity_matches_capture; then echo accepted; else echo refused; fi ;;
		*) exit 2 ;;
	esac
)
file=$fixture/config/firewall
configure() {
	{
		printf "config zone 'wide'\n option name 'wan'\n"
		case "$1" in
			scalar) printf " option %s 'wan lan'\n" "$field" ;;
			split) printf " list %s 'wan'\n list %s 'lan'\n" "$field" "$field" ;;
			padded) printf " option %s 'wan  lan'\n" "$field" ;;
			empty) printf " list %s 'wan'\n list %s ''\n list %s 'lan'\n" "$field" "$field" "$field" ;;
			quoted) printf " list %s 'wan lan'\n" "$field" ;;
		esac
		printf " option log '%s'\nconfig zone 'local'\n option name 'lan'\n option log '4'\n" "$2"
	} >"$file"
}
check_state() {
	[ "$(native get firewall.wide.log)" = "$1" ] || fail 'WAN mask'
	[ "$(native get firewall.local.log)" = 4 ] || fail 'LAN mask'
	[ "$(cat "$fixture/generation")" = "$2" ] || fail 'generation'
	[ ! -s "$fixture/delta/firewall" ] || fail 'observer staging'
	[ ! -s "$fixture/writer/firewall" ] || fail 'writer staging'
	[ ! -e "$fixture/reload-intent" ] || fail 'reload intent'
}
handoff() {
	clean_host
	capture=$(sh "$here/layout-capture.sh" "$fixture" "$lib/fwlive-logging.sh" enable)
	expected=$(printf '%s' "$capture" | jq -ce '.expected')
	worker handoff "$expected" "$1"
}
for field in network device; do
	for shape in scalar split quoted; do
		configure "$shape" 002
		rm -f "$fixture/generation" "$fixture/reloads"
		[ ! -e "$fixture/baseline" ] || fail 'previous marker'
		clean_host
		if [ "$shape" = quoted ]; then worker delegate; fi
		native export firewall >"$fixture/original"
		handoff "$shape"
		answer=$(shell_action enable)
		printf '%s' "$answer" | jq -e '.ok and .changed' >/dev/null || fail "$answer"
		check_state 3 1
		[ "$(cat "$fixture/reloads")" = reload ] || fail 'shell enable reload'
		binding='wan lan'
		if [ "$shape" = quoted ]; then binding="'wan lan'"; fi
		network=''
		device=''
		case "$field" in
			network) network=$binding ;;
			device) device=$binding ;;
		esac
		printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\n%s\n%s\nwide\n002\n' "$network" "$device" >"$fixture/saved"
		cmp "$fixture/saved" "$fixture/baseline"
		[ "$(shell_action probe)" = accepted ] || fail 'shell marker refused'
		if [ "$shape" = quoted ]; then
			[ "$(worker probe)" = refused ] || fail 'quoted marker accepted'
			shell_action restore
		else
			worker restore
		fi
		check_state 002 2
		native export firewall >"$fixture/restored"
		cmp "$fixture/original" "$fixture/restored"
		[ ! -e "$fixture/baseline" ] || fail 'marker retained'
		if [ "$shape" != quoted ]; then
			configure "$shape" 002
			pinned=$(worker enable)
			[ -n "$pinned" ] || fail 'missing pinned identity'
			check_state 3 3
			cmp "$fixture/saved" "$fixture/baseline"
			if [ "$shape" = split ]; then
				cp "$file" "$fixture/before"
				configure quoted 3
				cp "$file" "$fixture/changed"
				worker delegate
				[ "$(shell_action probe)" = refused ] || fail 'shell accepted changed binding'
				verdict=$(worker probe "$pinned")
				case "$verdict" in
					ambiguous) echo "PASS $field change rejected by experimental guard" ;;
					refused) echo "PASS $field change refused by native check" ;;
					*) fail "changed binding passed restore validation: $verdict" ;;
				esac
				cmp "$fixture/changed" "$file"
				cmp "$fixture/saved" "$fixture/baseline"
				check_state 3 3
				cp "$fixture/before" "$file"
			fi
			shell_action restore
			check_state 002 4
			native export firewall >"$fixture/restored"
			cmp "$fixture/original" "$fixture/restored"
			[ ! -e "$fixture/baseline" ] || fail 'native marker retained'
		fi
		[ "$(wc -l <"$fixture/reloads")" -eq 2 ] || fail 'shell reload count'
		echo "PASS $field $shape"
	done

	# An empty middle element and a scalar containing two spaces produce
	# identical CLI text. Only the original typed identity distinguishes them.
	shape=empty
	configure padded 002
	rm -f "$fixture/generation" "$fixture/reloads"
	native export firewall >"$fixture/original"
	pinned=$(worker enable)
	check_state 3 1
	cp "$file" "$fixture/before"
	cp "$fixture/baseline" "$fixture/saved"
	configure empty 3
	cp "$file" "$fixture/changed"
	[ "$(native get "firewall.wide.$field")" = 'wan  lan' ] || fail 'CLI spacing'
	[ "$(shell_action probe)" = accepted ] || fail 'expected equal shell marker fields'
	handoff empty
	worker empty
	[ "$(worker probe "$pinned")" = ambiguous ] || fail 'empty element passed restore guard'
	cmp "$fixture/changed" "$file"
	cmp "$fixture/saved" "$fixture/baseline"
	check_state 3 1
	cp "$fixture/before" "$file"
	shell_action restore
	check_state 002 2
	native export firewall >"$fixture/restored"
	cmp "$fixture/original" "$fixture/restored"
	[ ! -e "$fixture/baseline" ] || fail 'padded marker retained'
	[ "$(cat "$fixture/reloads")" = reload ] || fail 'shell restore reload'
	echo "PASS $field empty element rejected by experimental guard"
done
