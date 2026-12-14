#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Run as legacy-check.sh inside the networkless ARM package fixture.
set -eu
owner=/usr/libexec/rpcd/fwlive
[ "$#" = 4 ] && [ "$1" = --disposable-qemu ] && [ "$2" = "$owner" ] &&
	[ "$3" = --installed-package ] || exit 2
[ "$(id -u)" = 0 ]
grep -qx "DISTRIB_TARGET='armsr/armv8'" /etc/openwrt_release
grep -qx "DISTRIB_ARCH='aarch64_generic'" /etc/openwrt_release
case "$4" in ''|*[!0-9a-f]*) exit 2 ;; esac
[ "${#4}" = 64 ]
printf '%s  %s\n' "$4" "$owner" | sha256sum -c -
[ "$(uname -m):$(cat /tmp/sysinfo/board_name)" = aarch64:qemu-qemu-virtual-machine ]
[ "$(pwd -P)" = /tmp/fw1502 ]
release=$(sed -n "s/^DISTRIB_RELEASE='\(.*\)'$/\1/p" /etc/openwrt_release)
acl=/usr/share/rpcd/acl.d/luci-app-fwlive.json
stock=/usr/share/rpcd/acl.d/luci-mod-status.json
printf '%s  %s\n' 6bfcb9ae2a9927969a11cd7fcf59e24ed92c44615d043cc61843402a7fd23d49 "$acl" | sha256sum -c -
stock_before=$(sha256sum "$stock")
umask 077
work=$(mktemp -d /tmp/fw1502-arm.XXXXXX)
app=''
combined=''
destroy() {
	[ -z "$1" ] || ubus call session destroy "{\"ubus_rpc_session\":\"$1\"}" >/dev/null
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	destroy "$app" || result=1
	destroy "$combined" || result=1
	rm -r "$work" || result=1
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
create() {
	local sid
	ubus call session create '{"timeout":90}' >"$work/new" || return 1
	sid=$(jsonfilter -i "$work/new" -e '@.ubus_rpc_session') || return 1
	case "$sid" in ''|*[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
	[ "${#sid}" -eq 32 ] || return 1
	printf '%s\n' "$sid"
}
grant() {
	ubus call session grant "{\"ubus_rpc_session\":\"$1\",\"scope\":\"$2\",\"objects\":$3}" >/dev/null
}
rpc() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","poll",{"addresses":["50"]}]}\n' "$1" >"$work/request"
	if ! uclient-fetch -T 9 -O "$work/$2" --post-file="$work/request" http://127.0.0.1/ubus; then
		echo "Stock loopback HTTP transfer failed for $2" >&2
		return 1
	fi
}
app=$(create)
combined=$(create)
[ "$app" != "$combined" ]
for sid in "$app" "$combined"; do grant "$sid" ubus '[["fwlive","poll"]]'; done
# Check the relevant stock role grants before delegating those exact scopes.
ucode -S -e '
	import { readfile } from "fs";
	const grants = json(readfile(ARGV[0]))["luci-mod-status-logs"].read;
	assert(index(grants["cgi-io"], "exec") >= 0);
	if (ARGV[1] == "23.05.5") {
		assert(index(grants.ubus.file, "stat") >= 0);
		for (let path in ["/sbin/logread", "/usr/sbin/logread"]) {
			assert(index(grants.file[path], "stat") >= 0);
			assert(index(grants.file[path + " -e ^"], "exec") >= 0);
		}
	} else {
		assert(index(grants.file["/usr/libexec/syslog-wrapper"], "exec") >= 0);
	}
' "$stock" "$release"
grant "$combined" cgi-io '[["exec","read"]]'
case "$release" in
	24.10.8)
		grant "$combined" file '[["/usr/libexec/syslog-wrapper","exec"]]'
		;;
	23.05.5)
		grant "$combined" ubus '[["file","stat"]]'
		grant "$combined" file '[["/sbin/logread","stat"],["/sbin/logread -e ^","exec"],["/usr/sbin/logread","stat"],["/usr/sbin/logread -e ^","exec"]]'
		;;
	*) exit 2 ;;
esac
for sid in "$app" "$combined"; do
	ubus call session access "{\"ubus_rpc_session\":\"$sid\",\"scope\":\"ubus\",\"object\":\"log\",\"function\":\"read\"}" >"$work/access"
	[ "$(jsonfilter -i "$work/access" -e '@.access')" = false ]
done
logger -t fw4 'DROP FWLIVEARMTRUSTED IN=wan OUT= SRC=192.0.2.42 DST=198.51.100.42 PROTO=TCP SPT=12345 DPT=443'
sleep 1
rpc "$app" denied
rpc "$combined" poll
for name in denied poll; do
	printf '%s ' "$name"
	ucode -S -e '
		import { readfile } from "fs";
		let data = json(readfile(ARGV[0]));
		let response = data?.result?.[1];
		const rows = response?.log ?? [];
		printf("status=%J transport=%J typed=%J rows=%d fixture=%d\n", data?.result?.[0], data?.error?.code, response?.error,
			length(rows), length(filter(rows, row => index(row.msg, "FWLIVEARMTRUSTED") >= 0)));
	' "$work/$name"
done
ucode -S -e '
	import { readfile } from "fs";
	const denied = json(readfile(ARGV[0] + "/denied")).result;
	const poll = json(readfile(ARGV[0] + "/poll")).result;
	assert(denied?.[0] === 0 && denied[1].error == "poll_access_denied");
	assert(poll?.[0] === 0 && !poll[1].error && length(filter(poll[1].log, row => index(row.msg, "FWLIVEARMTRUSTED") >= 0)) == 1);
' "$work"
[ "$(sha256sum "$stock")" = "$stock_before" ]
printf '%s  %s\n' 6bfcb9ae2a9927969a11cd7fcf59e24ed92c44615d043cc61843402a7fd23d49 "$acl" | sha256sum -c -
echo "PASS $release ARM64 installed guarded live poll with split stock grants"
