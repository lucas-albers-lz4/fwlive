#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Install and remove only the private candidate in the disposable guest.
set -eu
case "$#:${1:-}:${4:-}" in
	3:--disposable-qemu:) role_check=--installed-reply-budget ;;
	4:--disposable-qemu:--synthetic-reply-cap) role_check=--installed-package-reply-cap ;;
	*) exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw1502 ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$(uname -m)" = x86_64 ]
baseline=$(readlink -f "$2")
candidate=$(readlink -f "$3")
[ -s "$baseline" ] && [ -s "$candidate" ] || exit 2
[ "${baseline##*/}" = luci-app-fwlive-0.1.61-r2.apk ]
case "${candidate##*/}" in
	luci-app-fwlive-0.1.61-r1502.apk) release=1502 ;;
	luci-app-fwlive-0.1.61-r1503.apk) release=1503 ;;
	luci-app-fwlive-0.1.61-r1504.apk) release=1504 ;;
	*) exit 2 ;;
esac
[ -f owner-lifecycle.sh ] && [ ! -L owner-lifecycle.sh ] || exit 2

package=luci-app-fwlive
target=/usr/libexec/rpcd/fwlive
owner=/usr/libexec/fwlive-poll-lab
view=/www/luci-static/resources/view/status/fwlive.js
readonly package target owner view
[ -f "$target" ] && [ ! -L "$target" ] || exit 1
[ ! -e "$owner" ] && [ ! -L "$owner" ] || exit 1
for config in firewall rpcd system; do
	changes=$(uci changes "$config")
	[ -z "$changes" ]
done

installed() {
	apk --no-network --repositories-file /dev/null list --installed "$package" |
		grep -q "^$package-0[.]1[.]61-r$1 "
}
signatures() {
	listing=$(ubus -v list fwlive) || return 1
	printf '%s\n' "$listing" | sed -n '/^[[:space:]]/p'
}
configuration() {
	sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/system \
		/usr/share/rpcd/acl.d/luci-app-fwlive.json \
		/usr/libexec/fwlive-logging.sh /usr/libexec/fwlive-logging-status-worker.uc
}
wait_owner() {
	for _ in 1 2 3 4 5; do
		if [ "$(signatures 2>/dev/null)" = "$before_signatures" ] &&
			[ "$(ubus -t 1 call fwlive logging_status 2>/dev/null)" = "$before_status" ]; then
			return 0
		fi
		sleep 1
	done
	return 1
}

installed 2
before_signatures=$(signatures)
[ "$(printf '%s\n' "$before_signatures" | wc -l)" = 6 ]
before_status=$(ubus -t 1 call fwlive logging_status)
before_configuration=$(configuration)
before_exec=$(sha256sum "$target")
before_view=$(sha256sum "$view")
umask 077
work=$(mktemp -d /tmp/fw1502-package.XXXXXX)
candidate_attempted=0
baseline_restored=0

admission_slots_idle() {
	local slot
	for slot in "$owner/slot-one" "$owner/slot-two" "$owner/peers/slot-one" "$owner/peers/slot-two"; do
		if [ ! -e "$slot" ] && [ ! -L "$slot" ]; then continue; fi
		[ -f "$slot" ] && [ ! -L "$slot" ] || return 1
		( exec 9<"$slot"; flock -n -x 9 ) || return 1
	done
}
restore_baseline() {
	local attempt
	# Drain owners before replacing any package-owned admission inodes.
	if [ "$release" -ge 1503 ]; then
		if pidof rpcd >/dev/null; then /etc/init.d/rpcd stop || return 1; fi
		# shellcheck disable=SC2034 # Count bounded retries.
		for attempt in 1 2 3 4 5 6 7 8 9 10; do
			if [ -z "$(pidof rpcd || :)" ] && admission_slots_idle; then break; fi
			ucode -e 'sleep(100)' || return 1
		done
		if [ -n "$(pidof rpcd || :)" ] || ! admission_slots_idle; then
			echo 'Failed to drain rpcd and its installed slots before downgrade' >&2
			return 1
		fi
	fi
	apk --no-network --repositories-file /dev/null add --allow-untrusted --force-reinstall "$baseline" || return 1
	/etc/init.d/rpcd restart || return 1
	wait_owner || return 1
	installed 2 || return 1
	[ "$(sha256sum "$target")" = "$before_exec" ] || return 1
	[ "$(sha256sum "$view")" = "$before_view" ] || return 1
	[ "$(configuration)" = "$before_configuration" ] || return 1
	[ ! -e "$owner" ] && [ ! -L "$owner" ] || return 1
	baseline_restored=1
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	if [ "$candidate_attempted" = 1 ] && [ "$baseline_restored" = 0 ]; then
		if ! restore_baseline; then
			echo 'Fixture cleanup could not restore the original APK' >&2
			result=1
		fi
	fi
	rm -f "$work/lifecycle.sh"
	rmdir "$work" || result=1
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

candidate_attempted=1
apk --no-network --repositories-file /dev/null add --allow-untrusted "$candidate"
installed "$release"
/etc/init.d/rpcd restart
wait_owner
[ "$(sha256sum "$target")" != "$before_exec" ]
[ "$(configuration)" = "$before_configuration" ]
ucode -S -e '
	import { lstat } from "fs";
	const owner = lstat("/usr/libexec/fwlive-poll-lab");
	assert(owner?.type == "directory" && owner.uid == 0 && owner.mode == 448);
	for (let path in ["/usr/libexec/rpcd/fwlive", "/usr/libexec/fwlive-poll-lab/fwlive.sh"]) {
		const file = lstat(path);
		assert(file?.type == "file" && file.uid == 0 && file.mode == 448);
	}
	for (let path in ["guarded-reply.uc", "reply-budget.uc"]) {
		const file = lstat("/usr/libexec/fwlive-poll-lab/" + path);
		assert(file?.type == "file" && file.uid == 0 && file.mode == 384);
	}
'
[ "$(awk -v target="$target" '$5 == target { n++ } END { print n+0 }' /proc/self/mountinfo)" = 0 ]
echo 'PASS candidate APK, root-only paths and installed stock signatures'
sh roles.sh --disposable-qemu "$role_check"

# Reuse the reviewed lifetime fixture with the installed paths.
awk '
	/^owner_script=/ {
		print "owner_script=/usr/libexec/fwlive-poll-lab/fwlive.sh"
		owner++
		next
	}
	/^collector_script=/ {
		print "collector_script=/usr/libexec/fwlive-poll-lab/guarded-reply.uc"
		collector++
		next
	}
	/\/proc\/self\/mountinfo/ {
		sub(/ = 1 \]/, " = 0 ]")
		mount_check++
	}
	{ print }
	END { if (owner != 1 || collector != 1 || mount_check != 1) exit 1 }
' owner-lifecycle.sh >"$work/lifecycle.sh"
sh "$work/lifecycle.sh" --disposable-qemu
if [ "$release" -ge 1503 ]; then
	# All package-owned admission data stays under the private owner directory.
	ucode -S -e '''
		import { lstat } from "fs";
		for (let path in ["admission.sh", "slot-one", "slot-two"]) {
			const file = lstat("/usr/libexec/fwlive-poll-lab/" + path);
			assert(file?.type == "file" && file.uid == 0 && file.mode == 384);
		}
	'''
	sh admission-check.sh --disposable-qemu packaged-dedicated
fi
if [ "$release" -eq 1504 ]; then
	sh integrated-reads.sh --disposable-qemu /mnt/fixture/feed /mnt/fixture/read-sink
fi
restore_baseline
echo 'PASS downgraded APK restored the original executable, signatures, state and ACL'
