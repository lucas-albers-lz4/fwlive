#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Test the installed state paths with private UCI and a stubbed reload.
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
unset FWLIVE_WAN_LOG_BASELINE_FILE FWLIVE_WAN_LOG_GENERATION_FILE FWLIVE_WAN_LOG_LOCK_FILE

etc_dir=/etc/fwlive
run_dir=/var/run/fwlive
lock=$etc_dir/logging.lock
baseline=$etc_dir/wan-log-baseline-v2
legacy=$etc_dir/wan-log-baseline
intent=$run_dir/wan-log-reload-intent
generation=$run_dir/wan-log-generation
for path in "$lock" "$baseline" "$legacy" "$intent" "$intent.new" "$generation" "$generation.new" "$baseline.new"; do
	[ ! -e "$path" ]
	[ ! -L "$path" ]
done
etc_present=0 run_present=0
if [ -e "$etc_dir" ]; then etc_present=1; fi
if [ -e "$run_dir" ]; then run_present=1; fi
original=$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd /usr/libexec/fwlive-logging.sh)
umask 077
work=$(mktemp -d /tmp/fw1505.XXXXXXXX)
cleanup() {
	status=$?
	trap - EXIT
	rm -f "$lock" "$baseline" "$legacy" "$intent" "$intent.new" "$generation" "$generation.new" "$baseline.new"
	if [ "$etc_present" = 0 ] && [ -d "$etc_dir" ]; then rmdir "$etc_dir" || status=1; fi
	if [ "$run_present" = 0 ] && [ -d "$run_dir" ]; then rmdir "$run_dir" || status=1; fi
	rm -rf "$work"
	[ "$original" = "$(sha256sum /etc/config/firewall /etc/config/network /etc/config/rpcd /usr/libexec/fwlive-logging.sh)" ] || status=1
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mkdir "$work/config" "$work/delta" "$work/overrides" "$work/writer"
cat >"$work/config/firewall" <<'CONFIG'
config zone
	option name 'lan'
	list network 'lan'

config zone
	option name 'wan'
	list network 'wan'
	list network 'wan6'
	option log '002'
CONFIG

native() {
	/sbin/uci -c "$work/config" -C "$work/overrides" -t "$work/delta" "$@"
}
mask() { native -q get 'firewall.@zone[1].log'; }
assert_clean() {
	changes=$(native changes firewall) || return 1
	[ -z "$changes" ] && [ ! -s "$work/delta/firewall" ] && [ ! -s "$work/writer/firewall" ]
}
native_action() {
	ucode -S -e '
		import { lstat, open } from "fs";
		import { installedState } from "./state.uc";
		import { transactWithState } from "./lifecycle.uc";
		const layout = installedState();
		const result = transactWithState(ARGV[0], layout, ARGV[1], () => {
			const intent = lstat(layout.intent);
			assert(intent?.type == "file" && intent.uid == 0 && intent.mode == 0600, "incorrect pending reload path");
			const file = open(ARGV[0] + "/reloads", "a", 0600);
			assert(file && file.write("reload\n") === 7 && file.close(), "cannot record reload");
			return true;
		});
		printf("%J\n", result);
	' "$work" "$1"
}
assert_result() {
	ucode -S -e '
		const reply = json(ARGV[0]), expected = ARGV[1];
		if (expected === "changed")
			assert(reply?.changed === true && !exists(reply, "error"));
		else
			assert(reply?.error === expected);
	' "$1" "$2"
}

# The shell helper reads only its default state paths. Route its UCI and
# reload calls to the private fixture so the live firewall stays untouched.
# shellcheck disable=SC2034,SC2329
shell_action() (
	# shellcheck source=/dev/null
	. /usr/libexec/fwlive-logging.sh
	WAN_LOG_LOCK_WAIT_SEC=0
	uci() ( native "$@" )
	logger() { :; }
	compute_nf_log_state() { NF_LOG_IPV4_READY=true; NF_LOG_IPV6_READY=true; }
	reload_firewall() { printf 'reload\n' >>"$work/reloads"; }
	case "$1" in
		enable) enable_wan_logging ;;
		restore) restore_wan_log_baseline ;;
	esac
)

reply=$(native_action enable)
assert_result "$reply" changed
[ "$(mask)" = 3 ]
ucode -S -e '
	import { lstat } from "fs";
	for (let path in ARGV) {
		const entry = lstat(path);
		assert(entry?.type == "file" && entry.uid == 0 && entry.mode == 0600);
	}
' "$lock" "$baseline" "$generation"
inode=$(ls -i "$lock")
printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan wan6\n\n-\n002\n' >"$work/expected"
cmp "$work/expected" "$baseline"
[ "$(cat "$generation")" = 1 ]

(
	flock -n -x 7
	reply=$(native_action disable)
	assert_result "$reply" lock_failed
) 7<"$lock"
[ "$(mask)" = 3 ]
[ "$(cat "$generation")" = 1 ]
[ "$(wc -l <"$work/reloads")" -eq 1 ]

shell_action restore
[ "$(mask)" = 002 ]
[ ! -e "$baseline" ]
[ "$(cat "$generation")" = 2 ]
echo 'PASS shell restored the native marker through the installed lock and generation'

shell_action enable >"$work/shell-result"
ucode -S -e 'import { readfile } from "fs"; assert(json(readfile(ARGV[0]))?.changed === true);' "$work/shell-result"
cmp "$work/expected" "$baseline"
[ "$(cat "$generation")" = 3 ]
reply=$(native_action restore)
assert_result "$reply" changed
[ "$(mask)" = 002 ]
[ ! -e "$baseline" ]
[ ! -e "$intent" ]
[ "$(cat "$generation")" = 4 ]
[ "$(ls -i "$lock")" = "$inode" ]
[ "$(wc -l <"$work/reloads")" -eq 4 ]
assert_clean
echo 'PASS native restore accepted the shell marker and preserved the installed lock inode'

printf '002\n' >"$legacy"
reply=$(native_action restore)
assert_result "$reply" state_failed
printf '002\n' | cmp - "$legacy"
[ "$(mask)" = 002 ]
[ "$(cat "$generation")" = 4 ]
[ "$(wc -l <"$work/reloads")" -eq 4 ]
assert_clean
echo 'PASS the native fixture retained a legacy marker at the installed path'
