#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run from the extracted bundle on an isolated disposable Q35 guest.
set -eu
[ "${1:-}" = --disposable-qemu ]
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
[ -z "$(uci changes system)" ]

target=/usr/libexec/rpcd/fwlive
[ -f "$target" ] && [ ! -L "$target" ] || exit 1
[ "$(awk -v target="$target" '$5 == target { n++ } END { print n+0 }' /proc/self/mountinfo)" = 0 ]
umask 077
work=$(mktemp -d /tmp/fw1502-reply.XXXXXX)
before=$(sha256sum "$target" /etc/config/system)
cp -p /etc/config/system "$work/system"
configured=0
mount_identity=''

identity() {
	ucode -S -e '
		import { stat } from "fs";
		const info = stat(ARGV[0]);
		if (!info) exit(1);
		printf("%d:%d:%d", info.dev.major, info.dev.minor, info.inode);
	' "$1"
}

cleanup() {
	status=$?
	trap - EXIT
	trap '' HUP INT TERM
	if [ -n "$mount_identity" ] && [ "$(identity "$target")" = "$mount_identity" ]; then
		umount "$target" || status=1
	fi
	if [ "$configured" = 1 ]; then
		uci revert system || status=1
		cp -p "$work/system" /etc/config/system || status=1
		/etc/init.d/log restart || status=1
	fi
	[ "$before" = "$(sha256sum "$target" /etc/config/system)" ] || status=1
	rm -f "$work/system" "$work/baseline" "$work/collected" "$work/fwlive"
	rmdir "$work" || status=1
	if [ "$status" = 0 ]; then echo 'PASS original poll owner and System Log configuration restored'; fi
	exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# Compare full serialized replies when the idle guest has enough log rows.
configured=1
uci set 'system.@system[0].log_buffer_size=1024'
uci commit system
/etc/init.d/log restart
sleep 2
awk 'BEGIN { for (i=1; i<=2100; i++) print "known reply-budget row", i }' | logger -t fw1502
sleep 1
for lines in 50 500 2000; do
	request=$(printf '{"lines":%s,"stream":false}' "$lines")
	ubus -t 5 call log read "$request" >"$work/baseline"
	ucode -S read-reply.uc "$lines" >"$work/collected"
	cmp -s "$work/baseline" "$work/collected"
	ucode -S -e 'import { stdin } from "fs"; assert(length(json(stdin).log) === int(ARGV[0]));' \
		"$lines" <"$work/collected"
	printf 'PASS %s logd rows, %s matching serialized bytes\n' "$lines" "$(wc -c <"$work/collected")"
done

awk '
	$0 == "\t\tubus -t 5 call log read \"{\\\"lines\\\":$3,\\\"stream\\\":false}\"" {
		print "\t\tucode -S /tmp/fw1502/read-reply.uc \"$3\""
		changes++
		next
	}
	{ print }
	END { if (changes != 1) exit 1 }
' "$target" >"$work/fwlive"
chmod 700 "$work/fwlive"
mount_identity=$(identity "$work/fwlive")
mount -o bind "$work/fwlive" "$target"
[ "$(identity "$target")" = "$mount_identity" ]
sh roles.sh --disposable-qemu --installed-reply-budget
