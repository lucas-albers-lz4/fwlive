#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Host-only fixture. Use the CLI as an observer independent of the adapter.
set -eu
for tool in jq flock; do
	command -v "$tool" >/dev/null 2>&1 || { echo "test-lifecycle.sh requires $tool" >&2; exit 2; }
done
: "${FWLIVE_TEST_UCI_NATIVE:?set to an absolute native UCI executable}"
case "$FWLIVE_TEST_UCI_NATIVE" in /*) ;; *) exit 2 ;; esac
[ -x "$FWLIVE_TEST_UCI_NATIVE" ] || exit 2
here=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
umask 077
dir=$(mktemp -d /tmp/fw1505.XXXXXXXX)
readonly fixture="$dir"
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/config" "$dir/overrides" "$dir/delta" "$dir/writer"
: >"$dir/lock"
fail() { echo "FAIL lifecycle $scenario: $*" >&2; exit 1; }
native() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall "$fixture/overrides/firewall"; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || fail 'ambient UCI state'
	done
	"$FWLIVE_TEST_UCI_NATIVE" -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" "$@"
}
reset_fixture() {
	rm -f "$dir/generation" "$dir/baseline" "$dir/baseline.legacy" "$dir/reloads"
	rm -f "$dir/reload-intent"
	rm -f "$dir/delta/firewall" "$dir/writer/firewall"
	cat >"$dir/config/firewall" <<CONFIG
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
CONFIG
	# Empty input omits the option. An explicit zero is a distinct value.
	if [ -n "$1" ]; then
		printf "\toption log '%s'\n" "$1" >>"$dir/config/firewall"
	fi
	cat >>"$dir/config/firewall" <<CONFIG
config zone 'local'
	option name 'lan'
	list network 'lan'
	option log '4'
CONFIG
	cp "$dir/config/firewall" "$dir/original"
}
uc() {
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then
		set -- -L "$UCODE_MODULE_DIR" "$@"
	fi
	"${UCODE_BIN:-ucode}" "$@"
}
invoke() {
	uc -S -- "$here/test-lifecycle.uc" "$dir" "$1" "${2:-ok}"
}
run() {
	want=$1
	shift
	reply=$(invoke "$@") || fail 'adapter failed'
	printf '%s\n' "$reply" | jq -es --arg want "$want" '
		length == 1 and (.[0] |
			if $want == "true" or $want == "false" then
				.changed == ($want | fromjson) and (has("error") | not)
			else .error == $want end)' >/dev/null || fail "expected $want, got $reply"
	[ ! -s "$dir/writer/firewall" ] || fail 'owned stage remains'
}
check() {
	if [ -z "$1" ]; then
		native show firewall.wide >"$dir/zone" || fail 'missing WAN zone'
		if grep -q '^firewall[.]wide[.]log=' "$dir/zone"; then fail 'expected absent log'; fi
	else
		[ "$(native get firewall.wide.log)" = "$1" ] || fail "expected WAN mask $1"
	fi
	[ "$(native get firewall.local.log)" = 4 ] || fail 'LAN mask changed'
	[ ! -s "$dir/delta/firewall" ] || fail 'unexpected pending changes'
	if [ "$2" = absent ]; then
		[ ! -e "$dir/generation" ] || fail 'unexpected generation'
	else
		[ "$(cat "$dir/generation")" = "$2" ] || fail "expected generation $2"
	fi
	if [ "$3" = 0 ]; then
		[ ! -e "$dir/reloads" ] || fail 'unexpected reload'
	else
		awk -v count="$3" '$0 != "reload" {exit 1} END {if (NR != count) exit 1}' "$dir/reloads" ||
			fail "expected $3 reloads"
	fi
}
marker() {
	if [ "$1" = absent ]; then
		[ ! -e "$dir/baseline" ] || fail 'marker retained'
	else
		printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\nwide\n%s\n' "$1" |
			cmp - "$dir/baseline" || fail 'unexpected marker'
	fi
}
# Scope the shipped helper's globals and replace every external mutation.
# shellcheck disable=SC2034,SC2329
shell_action() (
	FWLIVE_WAN_LOG_BASELINE_FILE="$dir/baseline"
	FWLIVE_WAN_LOG_LOCK_FILE="$dir/lock"
	FWLIVE_WAN_LOG_GENERATION_FILE="$dir/generation"
	# shellcheck disable=SC1091
	. "$here/../../openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh"
	WAN_LOG_LOCK_WAIT_SEC=0
	uci() ( native "$@" )
	logger() { :; }
	compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
	reload_firewall() { echo reload >>"$fixture/reloads"; }
	case "$1" in
		enable) enable_wan_logging ;;
		restore) restore_wan_log_baseline ;;
		hold)
			acquire_wan_log_lock || fail 'shell lock failed'
			run lock_failed restore
			release_wan_log_lock
			;;
	esac
)

# shellcheck source=experiments/wan-contract/test-lock-retry.sh
. "$here/test-lock-retry.sh"

scenario=direct-to-shell
reset_fixture 2
run false restore
check 2 absent 0
run true enable
run false enable
check 3 2 1
marker 2
shell_action hold
# The open description inherited by ucode stays locked until fd 7 closes.
(
	uc -S -e "import { fdopen } from 'fs'; const f = fdopen(7, 'a'); assert(f && f.lock('xn'), 'lock');"
	if shell_action restore; then fail 'shell ignored native lock'; fi
) 7>>"$dir/lock"
check 3 2 1
marker 2
shell_action restore
check 2 3 2
marker absent
echo "PASS lifecycle $scenario and lock interoperability"

scenario=shell-to-direct
reset_fixture 6
shell_action enable >"$dir/shell-response"
check 7 1 1
marker 6
run true restore
check 6 2 2
marker absent
run false disable
check 6 3 2
echo "PASS lifecycle $scenario"

scenario=operator-mask
reset_fixture 2
run true enable
native set firewall.wide.log=7
native commit firewall
run baseline_value_mismatch restore
check 7 1 1
marker 2
run true disable
check 6 2 2
marker absent
echo "PASS lifecycle $scenario"

scenario=post-commit-enable-race
reset_fixture 2
run firewall_commit_raced enable race-ok
check 7 1 1
marker 2
[ ! -e "$dir/reload-intent" ] || fail 'successful raced reload left an intent'
echo "PASS lifecycle $scenario"

scenario=post-commit-disable-reload-failure
reset_fixture 2
run true enable
result=$(invoke disable race-fail) || fail 'adapter failed'
printf '%s\n' "$result" | jq -e '. == {error: "firewall_reload_failed", rolledBack: false}' >/dev/null || fail 'unexpected raced reload failure'
check 7 2 2
marker 2
jq -e '.action == "disable" and .generation == 2 and .target == "2"' "$dir/reload-intent" >/dev/null || fail 'failed raced reload lost its intent'
echo "PASS lifecycle $scenario"

scenario=post-commit-restore-race
reset_fixture 2
run true enable
run firewall_commit_raced restore race-ok
check 7 2 2
marker 2
[ ! -e "$dir/reload-intent" ] || fail 'successful raced restore left an intent'
echo "PASS lifecycle $scenario"

scenario=restore-retry
reset_fixture 4
run true enable
run firewall_reload_failed restore fail
check 4 2 2
marker 4
run false restore
check 4 3 3
marker absent
run false restore
check 4 3 3
echo "PASS lifecycle $scenario"

scenario=lost-marker
reset_fixture 5
run false enable
check 5 1 0
marker 4
run true restore
check 4 2 1
marker absent
echo "PASS lifecycle $scenario"

scenario=reload-only-failure
reset_fixture 2
run firewall_reload_failed enable fail
printf '%s\n' "$reply" | jq -e '.rolledBack == true' >/dev/null || fail 'missing compensation'
check 2 2 1
marker 2
run firewall_reload_failed disable fail
printf '%s\n' "$reply" | jq -e '.changed == false and (has("rolledBack") | not)' >/dev/null || fail 'reload-only failure reported a rollback'
check 2 3 2
marker 2
run false disable
check 2 4 3
marker absent
echo "PASS lifecycle $scenario"

scenario=changed-after-failure
reset_fixture 2
run firewall_reload_failed enable fail
check 2 2 1
marker 2
native set firewall.wide.log=6
native commit firewall
run baseline_value_mismatch enable
check 6 2 1
marker 2
run false disable
check 6 3 2
marker absent
echo "PASS lifecycle $scenario"

scenario=stale-intent-after-shell
reset_fixture 2
run firewall_reload_failed enable fail
check 2 2 1
cp "$dir/reload-intent" "$dir/old-intent"
shell_action enable >"$dir/shell-response"
check 3 3 2
shell_action restore
check 2 4 3
marker absent
cmp "$dir/old-intent" "$dir/reload-intent"
printf "firewall.wide.log='3'\n" >"$dir/writer/firewall"
reply=$(invoke enable) || fail 'adapter failed'
printf '%s\n' "$reply" | jq -e '.error == "writer_not_empty"' >/dev/null
printf "firewall.wide.log='3'\n" | cmp - "$dir/writer/firewall"
cmp "$dir/old-intent" "$dir/reload-intent"
rm "$dir/writer/firewall"
check 2 4 3
run true enable
check 3 5 4
marker 2
[ ! -e "$dir/reload-intent" ]
echo "PASS lifecycle $scenario"

scenario=interrupted-no-write-retry
reset_fixture 2
rc=0
invoke enable interrupted || rc=$?
[ "$rc" = 44 ] || fail 'missed after-commit boundary'
check 3 1 0
marker 2
[ -s "$dir/reload-intent" ] || fail 'missing committed intent'
# Model an already-on retry terminating between generation and intent writes.
printf '2\n' >"$dir/generation"
run false enable
check 3 3 1
marker 2
[ ! -e "$dir/reload-intent" ] || fail 'reload intent retained'
echo "PASS lifecycle $scenario"

scenario=toggle-rollback
reset_fixture 6
run firewall_reload_failed enable fail
check 6 2 1
marker 6
run true enable
run firewall_reload_failed disable fail
check 7 5 3
marker 6
run true disable
check 6 6 4
marker absent
echo "PASS lifecycle $scenario"

scenario=pending
reset_fixture 2
native set firewall.local.log=6
cp "$dir/delta/firewall" "$dir/pending"
run firewall_changes_pending enable
cmp "$dir/pending" "$dir/delta/firewall"
cmp "$dir/original" "$dir/config/firewall"
native revert firewall
check 2 absent 0
marker absent
echo "PASS lifecycle $scenario"

# Each raw off value must survive both directions of marker exchange.
# Expected targets are literals to avoid shell octal and word-size effects.
for raw in '' 0 00 08 0000000010 9999999998; do
	case "$raw" in
		''|0|00) on=1 ;;
		08) on=9 ;;
		0000000010) on=11 ;;
		9999999998) on=9999999999 ;;
	esac
	scenario="direct-to-shell-${raw:-unset}"
	reset_fixture "$raw"
	run true enable
	check "$on" 1 1
	marker "$raw"
	shell_action restore
	check "$raw" 2 2
	marker absent
	echo "PASS lifecycle $scenario"

	scenario="shell-to-direct-${raw:-unset}"
	reset_fixture "$raw"
	shell_action enable >"$dir/shell-response"
	check "$on" 1 1
	marker "$raw"
	run true restore
	check "$raw" 2 2
	marker absent
	echo "PASS lifecycle $scenario"

	scenario="rollback-enable-${raw:-unset}"
	reset_fixture "$raw"
	run false disable
	check "$raw" 1 0
	cmp "$dir/original" "$dir/config/firewall"
	marker absent
	run firewall_reload_failed enable fail
	check "$raw" 3 1
	marker "$raw"
	echo "PASS lifecycle $scenario"
done

for raw in 1 0000000009; do
	scenario="rollback-disable-$raw"
	reset_fixture "$raw"
	run firewall_reload_failed disable fail
	check "$raw" 2 1
	marker absent
	run true disable
	if [ "$raw" = 1 ]; then check '' 3 2; else check 8 3 2; fi
	marker absent
	echo "PASS lifecycle $scenario"
done

# A retry compares the numeric value but preserves the operator's spelling.
scenario=restore-retry-decimal
reset_fixture 0008
run true enable
run firewall_reload_failed restore fail
check 0008 2 2
marker 0008
native set firewall.wide.log=8
native commit firewall
run false restore
check 8 3 3
marker absent
echo "PASS lifecycle $scenario"

for raw in 00000000008 -1 2x 1.0; do
	scenario="unsupported-$raw"
	reset_fixture "$raw"
	run unsupported_fixture enable
	run unsupported_fixture disable
	check "$raw" absent 0
	cmp "$dir/original" "$dir/config/firewall"
	marker absent
	echo "PASS lifecycle $scenario"
done

for state in baseline baseline.legacy; do
	scenario="invalid-$state"
	reset_fixture 3
	printf '2\n' >"$dir/$state"
	for action in restore disable enable; do
		run state_failed "$action"
		printf '2\n' | cmp - "$dir/$state"
		check 3 absent 0
	done
	echo "PASS lifecycle $scenario"
done

scenario=exhausted-generation
reset_fixture 2
printf '2147483646\n' >"$dir/generation"
run state_failed enable
check 2 2147483646 0
marker absent
echo "PASS lifecycle $scenario"

mkdir "$dir/state"
: >"$dir/state/lock"
uc -S -- "$here/test-state.uc" "$dir/state"
# shellcheck source=experiments/wan-contract/test-overlap.sh
. "$here/test-overlap.sh"
# shellcheck source=experiments/wan-contract/test-anonymous.sh
. "$here/test-anonymous.sh"
# shellcheck source=experiments/wan-contract/test-layout.sh
. "$here/test-layout.sh"
