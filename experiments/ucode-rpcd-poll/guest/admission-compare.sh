#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Compare temporary admission domains on an isolated disposable Q35 guest.
set -eu
sampler=
case "$#:${1:-}:${3:-}" in
	2:--disposable-qemu:) ;;
	4:--disposable-qemu:--measure-mixed)
		sampler=$4
		case "$sampler" in /*) ;; *) exit 2 ;; esac
		[ -f "$sampler" ] && [ ! -L "$sampler" ] && [ -x "$sampler" ] || exit 2
		;;
	*) exit 2 ;;
esac
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
[ -f "$2" ] && [ ! -L "$2" ] && [ -x "$2" ]
[ -f owner-overlay.sh ] && [ ! -L owner-overlay.sh ]
peer=/tmp/fw1504
plugin=/usr/libexec/rpcd/fw1500shared
[ -d "$peer" ] && [ ! -L "$peer" ]
if [ -n "$sampler" ]; then
	[ -f "$peer/fixture" ] && [ ! -L "$peer/fixture" ] && [ -x "$peer/fixture" ] || exit 1
	ucode -S -e '
		import { lstat } from "fs";
		const file = lstat(ARGV[0]);
		assert(file?.type == "file" && file.uid == 0 && !(file.mode & 0022));
	' "$peer/fixture"
fi
# No target path, stale object or previous lock inode may be reused.
for path in "$plugin" "$peer/slot-one" "$peer/slot-two"; do
	if [ -e "$path" ] || [ -L "$path" ]; then
		echo "Refusing existing path: $path" >&2
		exit 1
	fi
done
objects=$(ubus list)
if printf '%s\n' "$objects" | grep -qx fw1500shared; then
	echo 'Refusing existing fw1500shared object' >&2
	exit 1
fi
ucode -S -e '
	import { lstat } from "fs";
	const dir = lstat(ARGV[0]);
	assert(dir?.type == "directory" && dir.uid == 0 && dir.mode == 0700);
	for (let name in ["fw1500shared", "reader-rules", "reader-resolve", "rules.uc", "worker", "resolve.uc", "resolve-stdin.uc"]) {
		const f = lstat(ARGV[0] + "/" + name);
		assert(f?.type == "file" && f.uid == 0 && !(f.mode & 0022));
	}
' "$peer"
for file in fw1500shared reader-rules reader-resolve rules.uc worker; do
	[ -x "$peer/$file" ]
done
identity() {
	ucode -S -e '
		import { lstat } from "fs";
		const f = lstat(ARGV[0]);
		if (!f) exit(1);
		printf("%d:%d:%d", f.dev.major, f.dev.minor, f.inode);
	' "$1"
}
signatures() {
	listing=$(ubus -v list fwlive) || return 1
	printf '%s\n' "$listing" | sed -n '/^[[:space:]]/p'
}
wait_objects() {
	for _ in 1 2 3 4 5; do
		objects=$(ubus list 2>/dev/null) || objects=''
		if printf '%s\n' "$objects" | grep -qx session &&
			printf '%s\n' "$objects" | grep -qx system &&
			printf '%s\n' "$objects" | grep -qx fwlive; then
			return 0
		fi
		sleep 1
	done
	return 1
}
before=$(sha256sum /usr/libexec/rpcd/fwlive /etc/config/rpcd /etc/config/firewall /etc/config/system /usr/share/rpcd/acl.d/luci-app-fwlive.json)
original_signatures=$(signatures)
[ "$(printf '%s\n' "$original_signatures" | wc -l)" -eq 6 ]
umask 077
slot_one_id=''
slot_two_id=''
plugin_id=''
slot_one_created=0
slot_two_created=0
plugin_created=0
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	failed=0
	if [ "$plugin_created" = 1 ]; then
		if [ -n "$plugin_id" ] && [ -L "$plugin" ] && [ "$(identity "$plugin" 2>/dev/null || :)" = "$plugin_id" ] &&
			[ "$(readlink "$plugin")" = "$peer/fw1500shared" ]; then
			rm "$plugin" || failed=1
			/etc/init.d/rpcd restart || failed=1
		else
			echo 'Temporary plugin identity changed; discard guest' >&2
			failed=1
		fi
	fi
	wait_objects || failed=1
	objects=$(ubus list 2>/dev/null) || failed=1
	if printf '%s\n' "$objects" | grep -qx fw1500shared; then failed=1; fi
	[ "$before" = "$(sha256sum /usr/libexec/rpcd/fwlive /etc/config/rpcd /etc/config/firewall /etc/config/system /usr/share/rpcd/acl.d/luci-app-fwlive.json)" ] || failed=1
	[ "$original_signatures" = "$(signatures)" ] || failed=1
	for entry in "slot-one:$slot_one_created:$slot_one_id" "slot-two:$slot_two_created:$slot_two_id"; do
		name=${entry%%:*}
		rest=${entry#*:}
		created=${rest%%:*}
		id=${rest#*:}
		[ "$created" = 1 ] || continue
		path=$peer/$name
		if [ -n "$id" ] && [ -f "$path" ] && [ ! -L "$path" ] && [ "$(identity "$path" 2>/dev/null || :)" = "$id" ] &&
			( exec 9<"$path"; flock -n 9 ); then
			rm "$path" || failed=1
		else
			echo "Temporary slot changed or still held: $path; discard guest" >&2
			failed=1
		fi
	done
	if [ "$failed" = 0 ]; then
		echo 'PASS temporary peer removed; rpcd, fwlive, firewall and ACL restored'
	else
		result=1
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
(set -C; : >"$peer/slot-one")
slot_one_created=1
slot_one_id=$(identity "$peer/slot-one")
(set -C; : >"$peer/slot-two")
slot_two_created=1
slot_two_id=$(identity "$peer/slot-two")
ln -s "$peer/fw1500shared" "$plugin"
plugin_created=1
plugin_id=$(identity "$plugin")
/etc/init.d/rpcd restart
wait_objects
peer_ready=0
for _ in 1 2 3 4 5; do
	if ubus list fw1500shared 2>/dev/null | grep -qx fw1500shared; then
		peer_ready=1
		break
	fi
	sleep 1
done
[ "$peer_ready" = 1 ]
if [ -n "$sampler" ]; then
	sh owner-overlay.sh --disposable-qemu "$2" --measure-mixed "$sampler"
else
	sh owner-overlay.sh --disposable-qemu "$2" --poll-admission dedicated
	sh owner-overlay.sh --disposable-qemu "$2" --poll-admission shared
	echo 'PASS dedicated and shared admission comparisons'
fi
