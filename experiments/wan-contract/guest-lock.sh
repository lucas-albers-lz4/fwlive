#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Only use private UCI directories on the disposable Q35 lab images.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$PWD" = /tmp/fw-probe ] && [ "$(id -u)" = 0 ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
release=$(sed -n "s/^DISTRIB_RELEASE='\\(.*\\)'$/\\1/p" /etc/openwrt_release)
case "$release" in 23.05.5|24.10.8|25.12.5) ;; *) exit 2 ;; esac
clean() {
	for path in /tmp/.uci/firewall /var/run/uci/firewall; do
		[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
	done
}
clean
umask 077
dir=$(mktemp -d /tmp/fw1505.XXXXXXXX)
readonly dir
trap 'rm -rf "$dir"' EXIT
: >"$dir/lock"
# BusyBox ash on the three lab images supports the descriptor limit.
# shellcheck disable=SC3045
(ulimit -n 16; ucode -S -- ./test-state.uc "$dir")
mkdir "$dir/config" "$dir/delta" "$dir/overrides" "$dir/writer"
cp /etc/config/firewall "$dir/original"
native() {
	clean
	# The 23.05 CLI has no -C override-directory option.
	if [ "$release" != 23.05.5 ]; then set -- -C "$dir/overrides" "$@"; fi
	uci -c "$dir/config" -t "$dir/delta" "$@"
}
for mode in timeout handoff superseded cleanup; do
	rm -f "$dir/baseline" "$dir/generation" "$dir/reloads"
	cat >"$dir/config/firewall" <<'CONFIG'
config zone 'wide'
	option name 'wan'
	list network 'wan'
	option device 'eth9'
	option log '2'
config zone 'local'
	option name 'lan'
	list network 'lan'
	option log '4'
CONFIG
	action=enable
	if [ "$mode" = cleanup ]; then
		ucode -S -- ./test-lifecycle.uc "$dir" enable ok >"$dir/setup"
		[ "$(jsonfilter -i "$dir/setup" -e '@.changed')" = true ]
		action=restore
	fi
	ucode -S -- ./test-lock-retry.uc "$dir" "$action" "$mode" 5 >"$dir/result"
	ucode -S -e '
		import { readfile } from "fs";
		const expected = {
			timeout: { result: { error: "lock_failed" }, reloads: 0 },
			handoff: { result: { changed: true }, reloads: 1 },
			superseded: { result: { error: "firewall_reload_failed", rolledBack: false }, reloads: 1 },
			cleanup: { result: { changed: true }, reloads: 1 }
		};
		assert(sprintf("%J", json(readfile(ARGV[0]))) === sprintf("%J", expected[ARGV[1]]), "unexpected reply");
	' "$dir/result" "$mode"
	case "$mode" in
		timeout) mask=2; [ ! -e "$dir/generation" ] ;;
		handoff) mask=3; [ "$(cat "$dir/generation")" = 1 ] ;;
		superseded) mask=3; [ "$(cat "$dir/generation")" = 2 ] ;;
		cleanup) mask=2; [ "$(cat "$dir/generation")" = 2 ] ;;
	esac
	if [ "$mask" = 3 ]; then
		printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan\neth9\nwide\n2\n' | cmp - "$dir/baseline"
	else
		[ ! -e "$dir/baseline" ]
	fi
	[ ! -s "$dir/delta/firewall" ] && [ ! -s "$dir/writer/firewall" ] || exit 1
	[ "$(native get firewall.wide.log)" = "$mask" ]
	[ "$(native get firewall.local.log)" = 4 ]
	cmp "$dir/original" /etc/config/firewall
	echo "PASS $release lock $mode"
done
