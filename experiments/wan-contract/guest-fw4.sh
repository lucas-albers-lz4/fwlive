#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Changes the running guest firewall. Disposable, isolated Q35 overlay only.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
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
umask 077
dir=$(mktemp -d /tmp/fw1505.XXXXXXXX)
readonly dir
dirty=0
mounting=0
worker=
cleanup() {
	trap '' HUP INT TERM
	if [ -n "$worker" ]; then
		kill "$worker" 2>/dev/null || :
		wait "$worker" || :
	fi
	if [ "$mounting" = 1 ] && ! unmounted; then umount "$live" || exit 1; fi
	if [ "$dirty" = 1 ]; then fw4 reload || exit 1; fi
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
	nft list chain inet fw4 forward_wan >"$dir/rules"
	grep -Fq 'jump drop_to_wan' "$dir/rules"
	awk -v expected="$1" 'index($0, "log prefix \"reject wan forward: \"") {count++}
		END {exit (count+0 != expected)}' "$dir/rules"
}
reload_case() {
	action=$1
	expected=$2
	rm -f "$dir/resume" "$dir/reloads"
	ucode -S -- ./test-lifecycle.uc "$dir" "$action" hold-ok >"$dir/result" &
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
	cmp "$live" "$dir/original"
	unmounted
	mounting=1
	mount -o bind "$dir/config/firewall" "$live"
	cmp "$live" "$dir/config/firewall"
	fw4 check
	dirty=1
	fw4 reload
	rules "$expected"
	umount "$live"
	unmounted
	mounting=0
	: >"$dir/resume"
	if ! wait "$worker"; then worker=; exit 1; fi
	worker=
	[ "$(jsonfilter -i "$dir/result" -e '@.changed')" = true ]
	[ "$(cat "$dir/reloads")" = reload ]
	echo "PASS $action with $expected WAN forward log rule(s)"
}
[ "$(native get 'firewall.@zone[1].name')" = wan ]
[ "$(native get 'firewall.@zone[1].log')" = 1 ]
rules 1
native show firewall >"$dir/before"
sed '/^firewall[.]@zone\[1\][.]log=/d' "$dir/before" >"$dir/expected-off"
reload_case disable 0
native show firewall >"$dir/off"
cmp "$dir/expected-off" "$dir/off"
reload_case enable 1
native show firewall >"$dir/on"
cmp "$dir/before" "$dir/on"
[ -s "$dir/baseline" ]
reload_case restore 0
native show firewall >"$dir/restored"
cmp "$dir/off" "$dir/restored"
[ ! -e "$dir/baseline" ]
cmp "$live" "$dir/original"
fw4 reload
rules 1
dirty=0
clean
echo 'PASS original guest file and running WAN log rule restored'
