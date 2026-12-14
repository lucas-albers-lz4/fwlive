#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
[ "$#" = 5 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /tmp/fw1502 ] || exit 2
board=$(cat /tmp/sysinfo/board_name)
status_deadline=1
case "$(uname -m):$board" in
	x86_64:qemu-standard-pc-q35-ich9-2009) ;;
	aarch64:qemu-qemu-virtual-machine)
		grep -qx "DISTRIB_TARGET='armsr/armv8'" /etc/openwrt_release
		grep -qx "DISTRIB_ARCH='aarch64_generic'" /etc/openwrt_release
		# Give the stock shell status reader time on an emulated ARM CPU.
		status_deadline=5
		;;
	*) exit 2 ;;
esac
baseline=$2
candidate=$3
guard_sha=$4
candidate_sha=$5
for digest in "$guard_sha" "$candidate_sha"; do
	case "$digest" in *[!0-9a-f]*|'') exit 2 ;; esac
	[ "${#digest}" = 64 ] || exit 2
done
[ -f "$baseline" ] && [ -f "$candidate" ] || exit 2
release=$(sed -n "s/^DISTRIB_RELEASE='\(.*\)'$/\1/p" /etc/openwrt_release)
case "$release" in
	23.05.5)
		expected=0.1.61
		baseline_sha=e143ca3bc3b532e5386d122cbff82163b9c2f1712c4885dea3f679de56787f87
		;;
	24.10.8)
		expected=0.1.61-r1
		baseline_sha=81c85c0ef39b036a6c644b48a0d2b7d0fdcdd037a6df613a4b8582b6b5dbe3d9
		;;
	*) exit 2 ;;
esac
printf '%s  %s\n' "$baseline_sha" "$baseline" "$candidate_sha" "$candidate" | sha256sum -c -
owner=/usr/libexec/rpcd/fwlive
lab=/usr/libexec/fwlive-poll-lab
[ ! -e "$lab" ] && [ ! -L "$lab" ] || exit 1
[ "$(awk -v p="$owner" '$5 == p {n++} END {print n+0}' /proc/self/mountinfo)" = 0 ]
version() { opkg status luci-app-fwlive | sed -n 's/^Version: //p'; }
[ "$(version)" = "$expected" ]
for config in firewall rpcd system; do pending=$(uci changes "$config"); [ -z "$pending" ]; done
package_paths() {
	sha256sum "$owner" /usr/libexec/fwlive-poll-legacy.uc \
		/usr/share/rpcd/acl.d/luci-app-fwlive.json /usr/libexec/fwlive-logging.sh \
		/etc/config/rpcd /etc/config/system /etc/config/firewall
}
stable_paths() { package_paths | sed '1d'; }
shared_modes() {
	ucode -S -e '
		import { lstat } from "fs";
		for (let path in ["/usr", "/usr/libexec", "/usr/libexec/rpcd"]) {
			let info = lstat(path);
			assert(info?.type == "directory");
			printf("%s %d %d\n", path, info.uid, info.mode);
		}
	'
}
methods() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
before=$(package_paths)
stable=$(stable_paths)
shared=$(shared_modes)
signatures=$(methods)
status=$(ubus -t "$status_deadline" call fwlive logging_status)
[ "$(printf '%s\n' "$signatures" | wc -l)" = 6 ]
installed_attempt=0
check_owner() {
	for _ in 1 2 3 4 5; do
		if [ "$(methods 2>/dev/null)" = "$signatures" ] &&
		   [ "$(ubus -t "$status_deadline" call fwlive logging_status 2>/dev/null)" = "$status" ]; then
			return 0
		fi
		sleep 1
	done
	return 1
}
restore() {
	[ "$installed_attempt" = 1 ] || return 0
	if pidof rpcd >/dev/null; then /etc/init.d/rpcd stop || return 1; fi
	[ -z "$(pidof rpcd || :)" ] || return 1
	if [ "$(version)" != "$expected" ]; then
		opkg --force-downgrade install "$baseline" || return 1
	fi
	if pidof rpcd >/dev/null; then
		/etc/init.d/rpcd restart || return 1
	else
		/etc/init.d/rpcd start || return 1
	fi
	[ "$(version)" = "$expected" ] || { echo 'Baseline version did not recover' >&2; return 1; }
	[ "$(package_paths)" = "$before" ] && [ "$(shared_modes)" = "$shared" ] || { echo 'Baseline files did not recover' >&2; return 1; }
	if [ -d "$lab" ] && [ ! -L "$lab" ]; then
		# opkg removes obsolete files on downgrade and can leave an empty directory.
		rmdir "$lab" || return 1
		echo 'Removed the empty fixture directory left by opkg'
	fi
	[ ! -e "$lab" ] && [ ! -L "$lab" ] || return 1
	check_owner || { echo 'Baseline RPC owner did not recover' >&2; return 1; }
	installed_attempt=0
}
cleanup() {
	result=$?
	trap - EXIT
	restore || result=1
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
installed_attempt=1
opkg install "$candidate"
/etc/init.d/rpcd restart
[ "$(version)" = 0.1.61-r1504 ]
[ "$(stable_paths)" = "$stable" ]
[ "$(shared_modes)" = "$shared" ]
check_owner
ucode -S -e '
	import { lstat } from "fs";
	let paths = [[ARGV[0], "file", 448], [ARGV[1], "directory", 448],
	             [ARGV[1]+"/fwlive.sh", "file", 448], [ARGV[1]+"/guarded-legacy.uc", "file", 384],
	             [ARGV[1]+"/reply-budget.uc", "file", 384]];
	for (let row in paths) {
		let st = lstat(row[0]);
		assert(st?.type == row[1] && st.uid == 0 && st.mode == row[2]);
	}
' "$owner" "$lab"
echo "PASS $release installed lab IPK with original grants and six RPC signatures"
sh ./legacy-check.sh --disposable-qemu "$owner" --installed-package "$guard_sha"
restore
echo "PASS $release downgraded to the exact baseline package"
