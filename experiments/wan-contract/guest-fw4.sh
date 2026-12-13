#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Changes the running guest firewall. Disposable, isolated Q35 overlay only.
set -eu
[ "${1:-}" = --disposable-qemu ] || exit 2
recovery=0
if [ "$#" -ne 1 ]; then
	[ "$#" = 2 ] && [ "$2" = --recovery ] || exit 2
	recovery=1
fi
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw-reload ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
live=/etc/config/firewall
[ -f "$live" ] && [ ! -L "$live" ] || exit 2
unmounted() {
	awk '$2 == "/etc/config/firewall" {exit 1}' /proc/mounts
}
unmounted
clean() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
	done
}
clean
state=/var/run/fw4.state
[ -s "$state" ] && [ -f "$state" ] && [ ! -L "$state" ] || exit 2
umask 077
dir=$(mktemp -d /tmp/fw1505.XXXXXXXX)
readonly dir
restore_state() {
	if [ -f "$dir/fw4.state" ]; then
		[ ! -e "$state" ] && [ ! -L "$state" ] || return 1
		mv "$dir/fw4.state" "$state" || return 1
	fi
}
dirty=0
mounting=0
worker=
cleanup() {
	trap '' HUP INT TERM
	if [ -n "$worker" ]; then
		kill "$worker" 2>/dev/null || :
		wait "$worker" || :
	fi
	# Attempt both repairs even if one fails. Never reload a still-mounted
	# fixture or discard a state file that could not be put back.
	failed=0
	if [ "$mounting" = 1 ] && ! unmounted; then umount "$live" || failed=1; fi
	restore_state || failed=1
	[ "$failed" = 0 ] || exit 1
	if [ "$dirty" = 1 ]; then
		fw4 reload || exit 1
		rules 1 || exit 1
	fi
	rm -rf "$dir"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$dir/config" "$dir/overrides" "$dir/delta" "$dir/writer"
: >"$dir/lock"
cp "$live" "$dir/original"
cp "$live" "$dir/config/firewall"
native() {
	clean
	uci -c "$dir/config" -C "$dir/overrides" -t "$dir/delta" "$@"
}
rules() {
	nft list chain inet fw4 forward_wan >"$dir/rules" || return 1
	grep -Fq 'jump drop_to_wan' "$dir/rules" || return 1
	awk -v expected="$1" 'index($0, "log prefix \"reject wan forward: \"") {count++}
		END {exit (count+0 != expected)}' "$dir/rules"
}
mount_config() {
	cmp "$live" "$dir/original"
	unmounted
	mounting=1
	mount -o bind "$1" "$live"
	cmp "$live" "$1"
}
release_config() {
	umount "$live"
	unmounted
	mounting=0
}
# Keep the running rules intact while making the service reject a reload.
# The state file is moved only during this call on the disposable overlay.
refuse_reload() {
	mv "$state" "$dir/fw4.state"
	rc=0
	/etc/init.d/firewall reload >"$dir/error" 2>&1 || rc=$?
	restore_state
	[ "$rc" = 1 ]
	grep -Fq 'firewall does not appear to be loaded' "$dir/error"
}
# Append a faulty include only to the mount source. The writer must be
# able to compensate its own still-identical private commit.
reject_preflight() {
	printf 'not_a_valid_statement\n' >"$dir/invalid.nft"
	cp "$dir/config/firewall" "$dir/probe"
	printf "\nconfig include\n\toption type 'nftables'\n\toption path '%s'\n" \
		"$dir/invalid.nft" >>"$dir/probe"
	mount_config "$dir/probe"
	rc=0
	fw4 check >"$dir/error" 2>&1 || rc=$?
	[ "$rc" != 0 ]
	grep -Fq "$dir/invalid.nft" "$dir/error"
	grep -Fq 'syntax error' "$dir/error"
}
# Replay the same rejected input through the service independently.
probe_status() {
	mount_config "$dir/probe"
	rc=0
	/etc/init.d/firewall reload >"$dir/error" 2>&1 || rc=$?
	grep -Fq "$dir/invalid.nft" "$dir/error"
	grep -Fq 'syntax error' "$dir/error"
	rules 0
	release_config
	echo "OBSERVED syntax rejection with firewall service exit $rc and unchanged WAN rule count"
}
reload_case() {
	action=$1
	expected=$2
	outcome=${3:-success}
	rm -f "$dir/resume" "$dir/reloads"
	ucode -S -- ./test-lifecycle.uc "$dir" "$action" hold-result >"$dir/result" &
	worker=$!
	i=0
	while [ ! -s "$dir/reloads" ]; do
		kill -0 "$worker"
		[ "$i" -lt 4 ] || exit 1
		sleep 1
		i=$((i + 1))
	done
	# The writer committed and dropped its lock before requesting reload.
	( flock -n 7 ) 7>>"$dir/lock"
	clean
	[ ! -s "$dir/writer/firewall" ] && [ ! -s "$dir/delta/firewall" ] || exit 1
	native show firewall >"$dir/committed"
	if [ "$action" = enable ]; then
		cmp "$dir/before" "$dir/committed"
	else
		cmp "$dir/expected-off" "$dir/committed"
	fi
	if [ "$outcome" = preflight ]; then
		reject_preflight
	else
		mount_config "$dir/config/firewall"
		fw4 check
		dirty=1
		rc=0
		case "$outcome" in
			rollback|retain) refuse_reload ;;
			*) /etc/init.d/firewall reload || rc=$?; [ "$rc" = 0 ] ;;
		esac
	fi
	rules "$expected"
	release_config
	if [ "$rc" = 0 ]; then echo ok; else echo failed; fi >"$dir/status"
	mv "$dir/status" "$dir/resume"
	if ! wait "$worker"; then worker=; exit 1; fi
	worker=
	[ ! -s "$dir/writer/firewall" ] && [ ! -s "$dir/delta/firewall" ] || exit 1
	case "$outcome" in
		rollback|retain|preflight)
			[ "$(jsonfilter -i "$dir/result" -e '@.error')" = firewall_reload_failed ]
			rolled=true
			if [ "$outcome" = retain ]; then rolled=false; fi
			[ "$(jsonfilter -i "$dir/result" -e '@.rolledBack')" = "$rolled" ] ;;
		retry) [ "$(jsonfilter -i "$dir/result" -e '@.changed')" = false ] ;;
		success) [ "$(jsonfilter -i "$dir/result" -e '@.changed')" = true ] ;;
	esac
	rules "$expected"
	[ "$(cat "$dir/reloads")" = reload ]
	echo "PASS $action $outcome with $expected WAN forward log rule(s)"
}
[ "$(native get 'firewall.@zone[1].name')" = wan ]
[ "$(native get 'firewall.@zone[1].log')" = 1 ]
rules 1
native show firewall >"$dir/before"
sed '/^firewall[.]@zone\[1\][.]log=/d' "$dir/before" >"$dir/expected-off"
if [ "$recovery" = 1 ]; then
	reload_case disable 1 rollback
	native show firewall >"$dir/reverted"
	cmp "$dir/before" "$dir/reverted"
	[ ! -e "$dir/baseline" ]
	[ "$(cat "$dir/generation")" = 2 ]
fi
reload_case disable 0
native show firewall >"$dir/off"
cmp "$dir/expected-off" "$dir/off"
if [ "$recovery" = 1 ]; then
	reload_case enable 0 rollback
	native show firewall >"$dir/reverted"
	cmp "$dir/off" "$dir/reverted"
	[ "$(cat "$dir/generation")" = 5 ]
	[ -s "$dir/baseline" ]
	cp "$dir/baseline" "$dir/saved"
fi
reload_case enable 1
native show firewall >"$dir/on"
cmp "$dir/before" "$dir/on"
[ -s "$dir/baseline" ]
if [ "$recovery" = 1 ]; then
	cmp "$dir/saved" "$dir/baseline"
	reload_case restore 1 retain
	native show firewall >"$dir/reverted"
	cmp "$dir/off" "$dir/reverted"
	cmp "$dir/saved" "$dir/baseline"
	[ "$(cat "$dir/generation")" = 7 ]
	reload_case restore 0 retry
	[ "$(cat "$dir/generation")" = 8 ]
else
	reload_case restore 0
fi
native show firewall >"$dir/restored"
cmp "$dir/off" "$dir/restored"
[ ! -e "$dir/baseline" ]
if [ "$recovery" = 1 ]; then
	reload_case enable 0 preflight
	native show firewall >"$dir/reverted"
	cmp "$dir/off" "$dir/reverted"
	cmp "$dir/saved" "$dir/baseline"
	[ "$(cat "$dir/generation")" = 10 ]
	reload_case restore 0 retry
	[ ! -e "$dir/baseline" ]
	[ "$(cat "$dir/generation")" = 11 ]
	probe_status
fi
cmp "$live" "$dir/original"
fw4 reload
rules 1
dirty=0
clean
echo 'PASS original guest file and running WAN log rule restored'
