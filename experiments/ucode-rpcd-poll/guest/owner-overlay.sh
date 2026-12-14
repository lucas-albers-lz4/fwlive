#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run from the extracted bundle on an isolated disposable Q35 guest.
set -eu
admission_mode=
admission_dir=
expect_unguarded=
sampler=
source_action=collector
memory_mode=guarded
case "$#:${1:-}:${3:-}:${4:-}" in
	2:--disposable-qemu::) ;;
	3:--disposable-qemu:--expect-unguarded:) expect_unguarded=$3 ;;
	3:--disposable-qemu:--native-reply:) source_action=source ;;
	4:--disposable-qemu:--measure-reply-memory:*|4:--disposable-qemu:--measure-mixed:*|4:--disposable-qemu:--measure-native-reply:*)
		sampler=$4
		[ -f "$sampler" ] && [ ! -L "$sampler" ] && [ -x "$sampler" ] || exit 1
		case "$3" in
			--measure-mixed)
				admission_mode=dedicated
				admission_dir=/tmp/fw1502-owner
				memory_mode=mixed
				;;
			--measure-native-reply)
				source_action=source
				memory_mode=native
				;;
		esac
		;;
	4:--disposable-qemu:--poll-admission:dedicated)
		admission_mode=dedicated
		admission_dir=/tmp/fw1502-owner
		;;
	4:--disposable-qemu:--poll-admission:shared)
		admission_mode=shared
		admission_dir=/tmp/fw1504
		;;
	*) exit 1 ;;
esac
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
if [ "$source_action" = source ]; then
	# Use the same absolute paths as the native guard before binding the owner.
	reader=/tmp/fw1502/read-log
	[ "$(pwd -P)" = /tmp/fw1502 ] && [ -x "$reader" ] || exit 1
	ucode -S -e '
		import { lstat } from "fs";
		const directory = lstat("/tmp/fw1502");
		const reader = lstat(ARGV[0]);
		assert(directory?.type == "directory" && directory.uid == 0 && !(directory.mode & 0022));
		assert(reader?.type == "file" && reader.uid == 0 && !(reader.mode & 0022));
	' "$reader"
fi

target=/usr/libexec/rpcd/fwlive
owner=/tmp/fw1502-owner
guard=$2
[ -f "$target" ] && [ ! -L "$target" ] || exit 1
[ -f "$guard" ] && [ ! -L "$guard" ] && [ -x "$guard" ] || exit 1
if [ "$source_action" = source ]; then
	[ "$("$guard" --lab-source-kind)" = native ] || exit 1
else
	capability_status=0
	"$guard" --lab-source-kind >/dev/null 2>&1 || capability_status=$?
	if [ "$capability_status" != 125 ]; then
		echo 'Expected the collector or disabled-control SDK guard' >&2
		exit 1
	fi
fi
[ ! -e "$owner" ] && [ ! -L "$owner" ] || exit 1
[ "$(awk -v target="$target" '$5 == target { n++ } END { print n+0 }' /proc/self/mountinfo)" = 0 ]
if [ -n "$admission_mode" ]; then
	command -v flock >/dev/null
	[ -r admission.sh ] && [ -r admission-check.sh ]
fi
if [ "$admission_mode" = shared ]; then
	[ -d "$admission_dir" ] && [ ! -L "$admission_dir" ]
	ucode -S -e '
		import { lstat } from "fs";
		const directory = lstat(ARGV[0]);
		assert(directory?.type == "directory" && directory.uid == 0 && directory.mode == 448);
	' "$admission_dir"
	[ -f "$admission_dir/slot-one" ] && [ ! -L "$admission_dir/slot-one" ]
	[ -f "$admission_dir/slot-two" ] && [ ! -L "$admission_dir/slot-two" ]
fi

signatures() {
	listing=$(ubus -v list fwlive) || return 1
	printf '%s\n' "$listing" | sed -n '/^[[:space:]]/p'
}

wait_owner() {
	for _ in 1 2 3 4 5; do
		if owner_signatures=$(signatures 2>/dev/null) &&
			[ "$(printf '%s\n' "$owner_signatures" | wc -l)" -eq 6 ] &&
			owner_status=$(ubus -t 1 call fwlive logging_status 2>/dev/null); then
			return 0
		fi
		sleep 1
	done
	return 1
}

identity() {
	ucode -S -e '
		import { stat } from "fs";
		const info = stat(ARGV[0]);
		if (!info) exit(1);
		printf("%d:%d:%d", info.dev.major, info.dev.minor, info.inode);
	' "$1"
}

before=$(sha256sum "$target" /etc/config/rpcd /etc/config/system /usr/share/rpcd/acl.d/luci-app-fwlive.json)
wait_owner
original_signatures=$owner_signatures
original_status=$owner_status
umask 077
mkdir "$owner"
mount_identity=''
cleanup() {
	status=$?
	trap - EXIT
	trap '' HUP INT TERM
	restored=0
	if [ -n "$mount_identity" ] && [ "$(identity "$target")" = "$mount_identity" ]; then
		umount "$target" || exit 1
		/etc/init.d/rpcd restart || restored=1
	fi
	wait_owner || restored=1
	[ "$before" = "$(sha256sum "$target" /etc/config/rpcd /etc/config/system /usr/share/rpcd/acl.d/luci-app-fwlive.json)" ] || restored=1
	[ "$owner_signatures" = "$original_signatures" ] && [ "$owner_status" = "$original_status" ] || restored=1
	rm -f "$owner/guard" "$owner/fwlive.sh"
	if [ "$admission_mode" = dedicated ]; then
		if (flock -n -x 6) 6<"$owner/slot-one" && (flock -n -x 6) 6<"$owner/slot-two"; then
			rm "$owner/slot-one" "$owner/slot-two" || restored=1
		else
			restored=1
		fi
	fi
	rmdir "$owner" || restored=1
	if [ "$restored" = 0 ]; then
		echo 'PASS original fwlive executable, configuration, ACL and signatures restored'
	else
		status=1
	fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

cp "$guard" "$owner/guard"
if [ "$admission_mode" = dedicated ]; then
	: >"$owner/slot-one"
	: >"$owner/slot-two"
fi
awk -v admission_dir="$admission_dir" -v source_action="$source_action" '
	/^LIBEXEC_DIR=/ {
		print "LIBEXEC_DIR=/usr/libexec"
		path++
		next
	}
	$0 == "\tLC_ALL=C exec ucode -S \"$status_dir/fwlive-logging-status-worker.uc\"" {
		print "\tLC_ALL=C exec ucode -S /usr/libexec/fwlive-logging-status-worker.uc"
		status++
		next
	}
	$0 == "\t\tubus -t 5 call log read \"{\\\"lines\\\":$3,\\\"stream\\\":false}\"" {
		printf "\t\texec /tmp/fw1502-owner/guard %s \"$$\" \"$3\"\n", source_action
		changes++
		next
	}
	admission_dir != "" && $0 == "\tfetch_firewall_logs \"$_poll_args\"" {
		print "\t. /tmp/fw1502/admission.sh"
		printf "\tpoll_admitted_fetch \"%s\" \"$_poll_args\"\n", admission_dir
		admission++
		next
	}
	{ print }
	END { if (path != 1 || status != 1 || changes != 1 || (admission_dir != "" && admission != 1)) exit 1 }
' "$target" >"$owner/fwlive.sh"
chmod 700 "$owner/guard" "$owner/fwlive.sh"
mount_identity=$(identity "$owner/guard")
mount -o bind "$owner/guard" "$target"
[ "$(identity "$target")" = "$mount_identity" ]
/etc/init.d/rpcd restart
wait_owner
[ "$owner_signatures" = "$original_signatures" ]
[ "$owner_status" = "$original_status" ]
if [ -n "$sampler" ]; then
	sh reply-memory.sh --disposable-qemu "$memory_mode" "$sampler"
	exit 0
fi
sh roles.sh --disposable-qemu --installed-reply-budget
if [ -n "$admission_mode" ]; then
	sh admission-check.sh --disposable-qemu "$admission_mode"
else
	set -- --disposable-qemu
	if [ -n "$expect_unguarded" ]; then set -- "$@" "$expect_unguarded"; fi
	if [ "$source_action" = source ]; then set -- "$@" --native-reply; fi
	sh owner-lifecycle.sh "$@"
fi
