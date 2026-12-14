#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Exercise recovery in the private native fixture with a stub reload.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
sha256sum -c SHA256SUMS
for interface in /sys/class/net/*; do
	[ ! -e "$interface/device" ]
done
umask 077
work=$(mktemp -d /tmp/fw1505.XXXXXXXX)
worker=
cleanup() {
	if [ -n "$worker" ]; then
		kill "$worker" 2>/dev/null || :
		wait "$worker" 2>/dev/null || :
	fi
	rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
original=$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd)
reset_fixture() {
	rm -f "$work/generation" "$work/baseline" "$work/reload-intent" "$work/reloads" "$work/interrupted"
	rm -f "$work/stage-ready"
	rm -rf "$work/config" "$work/delta" "$work/overrides" "$work/writer"
	mkdir "$work/config" "$work/delta" "$work/overrides" "$work/writer"
	: > "$work/lock"
	cat > "$work/config/firewall" <<'CONFIG'
config zone
	option name 'lan'
	list network 'lan'

config zone
	option name 'wan'
	list network 'wan'
	list network 'wan6'
	option log '002'
CONFIG
}
native() {
	/sbin/uci -c "$work/config" -C "$work/overrides" -t "$work/delta" "$@"
}
mask() { native -q get 'firewall.@zone[1].log'; }
reload_count() {
	if [ -f "$work/reloads" ]; then wc -l < "$work/reloads"; else echo 0; fi
}
invoke() {
	ucode -S -- ./test-lifecycle.uc "$work" "$1" "$2"
}
assert_changed() {
	ucode -S -e '
		const reply = json(ARGV[0]);
		assert(reply.changed === (ARGV[1] == "true") && !exists(reply, "error"));
	' "$1" "$2"
}
assert_error() {
	ucode -S -e 'assert(json(ARGV[0])?.error === ARGV[1]);' "$1" "$2"
}
assert_clean() {
	changes=$(native changes firewall)
	[ -z "$changes" ]
	[ ! -s "$work/writer/firewall" ]
	[ ! -s "$work/delta/firewall" ]
}
stop_worker() {
	kill "$worker"
	status=0
	wait "$worker" || status=$?
	worker=
	[ "$status" = 143 ]
	[ ! -s "$work/interrupted" ]
}
interrupt() {
	action=$1
	expected_mask=$2
	next_count=$(( $(reload_count) + 1 ))
	ucode -S -- ./test-lifecycle.uc "$work" "$action" hold-ok > "$work/interrupted" &
	worker=$!
	attempt=0
	while [ "$(reload_count)" -lt "$next_count" ]; do
		[ "$attempt" -lt 50 ] || return 1
		kill -0 "$worker"
		ucode -e 'sleep(100)'
		attempt=$((attempt + 1))
	done
	[ "$(mask)" = "$expected_mask" ]
	[ -s "$work/baseline" ]
	[ -s "$work/reload-intent" ]
	stop_worker
	assert_clean
}

reset_fixture
interrupt enable 3
before=$(sha256sum "$work/config/firewall" "$work/baseline")
reply=$(invoke enable fail)
assert_error "$reply" firewall_reload_failed
ucode -S -e 'assert(json(ARGV[0])?.rolledBack === false);' "$reply"
[ "$before" = "$(sha256sum "$work/config/firewall" "$work/baseline")" ]
[ -s "$work/reload-intent" ]
[ "$(reload_count)" -eq 2 ]

reply=$(invoke enable ok)
assert_changed "$reply" false
[ "$before" = "$(sha256sum "$work/config/firewall" "$work/baseline")" ]
[ ! -e "$work/reload-intent" ]
[ "$(reload_count)" -eq 3 ]
reply=$(invoke enable ok)
assert_changed "$reply" false
[ "$(reload_count)" -eq 3 ]
assert_clean
echo 'PASS interrupted Enable retries reload without rewriting UCI, and retains intent on another reload failure'

for action in disable restore; do
	reset_fixture
	reply=$(invoke enable ok)
	assert_changed "$reply" true
	case "$action" in disable) off=2 ;; restore) off=002 ;; esac
	interrupt "$action" "$off"
	committed=$(sha256sum "$work/config/firewall")
	reply=$(invoke "$action" ok)
	assert_changed "$reply" false
	[ "$committed" = "$(sha256sum "$work/config/firewall")" ]
	[ "$(mask)" = "$off" ]
	[ "$(reload_count)" -eq 3 ]
	[ ! -e "$work/baseline" ]
	[ ! -e "$work/reload-intent" ]
	assert_clean
	printf 'PASS interrupted %s verifies reload before retiring the baseline and intent\n' "$action"
done

for action in enable disable; do
	reset_fixture
	case "$action" in
		enable) interrupt enable 3 ;;
		disable)
			reply=$(invoke enable ok)
			assert_changed "$reply" true
			interrupt disable 2 ;;
	esac
	before=$(sha256sum "$work/baseline" "$work/reload-intent")
	reloads=$(reload_count)
	native set 'firewall.@zone[0].input=DROP'
	staged=$(native changes firewall)
	reply=$(invoke "$action" ok)
	assert_error "$reply" firewall_changes_pending
	[ "$staged" = "$(native changes firewall)" ]
	native revert firewall
	native set 'firewall.@zone[1].log=7'
	native commit firewall
	committed=$(sha256sum "$work/config/firewall")
	reply=$(invoke "$action" ok)
	assert_error "$reply" wan_zone_identity_changed
	[ "$committed" = "$(sha256sum "$work/config/firewall")" ]
	[ "$(mask)" = 7 ]
	[ "$before" = "$(sha256sum "$work/baseline" "$work/reload-intent")" ]
	[ "$(reload_count)" -eq "$reloads" ]
	assert_clean
	printf 'PASS interrupted %s preserves a pending CLI edit and a later operator mask\n' "$action"
done

for stage in owned owned-long ambiguous ambiguous-bytes; do
	reset_fixture
	if [ "$stage" = owned-long ] || [ "$stage" = ambiguous-bytes ]; then
		width=144
		if [ "$stage" = ambiguous-bytes ]; then width=110; fi
		section=$(printf '%0*d' "$width" 0 | tr '0' 'w')
		awk -v name="$section" '
			$0 == "config zone" && ++zones == 2 { printf "config zone \047%s\047\n", name; next }
			{ print }
		' "$work/config/firewall" >"$work/config/named"
		mv "$work/config/named" "$work/config/firewall"
	fi
	ucode -S -- ./test-lifecycle.uc "$work" enable hold-stage >"$work/interrupted" &
	worker=$!
	attempt=0
	until [ -f "$work/stage-ready" ]; do
		[ "$attempt" -lt 50 ] || exit 1
		kill -0 "$worker"
		ucode -e 'sleep(100)'
		attempt=$((attempt + 1))
	done
	[ -s "$work/writer/firewall" ]
	[ -s "$work/reload-intent" ]
	[ "$(mask)" = 002 ]
	[ "$(reload_count)" -eq 0 ]
	stop_worker

	if [ "$stage" = owned ] || [ "$stage" = owned-long ]; then
		if [ "$stage" = owned-long ]; then
			[ "$(wc -c <"$work/writer/firewall")" -gt 128 ]
		fi
		reply=$(invoke enable ok)
		assert_changed "$reply" true
		[ "$(mask)" = 3 ]
		[ "$(reload_count)" -eq 1 ]
		[ ! -e "$work/reload-intent" ]
		assert_clean
		printf 'PASS %s retry discarded only its interrupted stage and then committed once\n' "$stage"
	else
		if [ "$stage" = ambiguous-bytes ]; then
			[ "$(wc -c <"$work/writer/firewall")" -eq 128 ]
			printf '\n' >>"$work/writer/firewall"
		else
			/sbin/uci -c "$work/config" -C "$work/overrides" -t "$work/writer" set 'firewall.@zone[0].input=DROP'
		fi
		staged=$(sha256sum "$work/writer/firewall" "$work/config/firewall")
		reply=$(invoke enable ok)
		assert_error "$reply" writer_not_empty
		[ "$staged" = "$(sha256sum "$work/writer/firewall" "$work/config/firewall")" ]
		[ "$(mask)" = 002 ]
		[ "$(reload_count)" -eq 0 ]
		printf 'PASS %s retry preserved the private stage and left UCI unchanged\n' "$stage"
	fi
done
[ "$original" = "$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd)" ]
echo 'PASS stock guest configuration hashes unchanged'
