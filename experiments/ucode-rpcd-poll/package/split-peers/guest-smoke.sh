#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Test the private split readers on one networkless OpenWrt guest.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
board=$(cat /tmp/sysinfo/board_name)
case "$(uname -m):$board" in
	x86_64:qemu-standard-pc-q35-ich9-2009) baseline=luci-app-fwlive-0.1.61-r2.apk ;;
	aarch64:qemu-qemu-virtual-machine)
		grep -qx "DISTRIB_TARGET='armsr/armv8'" /etc/openwrt_release
		baseline=luci-app-fwlive-0.1.61-r1.apk
		;;
	*) exit 2 ;;
esac
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do
	[ ! -e "$interface/device" ]
done
sha256sum -c SHA256SUMS
umask 077
work=$(mktemp -d /tmp/fwpeer.XXXXXXXX)
pool=/var/run/fwlive-peer-admission
poll_pool=/var/run/fwlive-poll-admission
acl=/usr/share/rpcd/acl.d/luci-app-fwlive.json
[ ! -e "$pool" ]
[ ! -L "$pool" ]
if ucode -S -e 'require("resolv");' 2>/dev/null; then
	echo 'Expected no resolver module on the starting image' >&2
	exit 1
fi
package() { apk --no-network --repositories-file /dev/null "$@"; }
add() { package add --allow-untrusted --force-reinstall "/mnt/fixture/$1"; }
signatures() { ubus -v list fwlive 2>/dev/null | sed -n '/^[[:space:]]/p'; }
add "$baseline"
for attempt in 1 2 3 4 5; do
	original_signatures=$(signatures)
	[ "$(printf '%s\n' "$original_signatures" | wc -l)" = 6 ] && break
	sleep "$attempt"
done
[ "$(printf '%s\n' "$original_signatures" | wc -l)" = 6 ]
sha256sum "$acl" /etc/config/firewall /etc/config/network /etc/apk/world /usr/libexec/rpcd/fwlive > "$work/original"
cp -p /etc/config/rpcd "$work/rpcd"
pending=$(uci changes rpcd)
[ -z "$pending" ]

password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
section=$(uci add rpcd login)
uci set "rpcd.$section.username=fwlive-peer-fixture"
uci set "rpcd.$section.password=$hash"
uci add_list "rpcd.$section.read=luci-app-fwlive"
uci commit rpcd
request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$1" "$2" "$3" "$4" > "$work/request"
	uclient-fetch -T 10 -q -O - --header='Content-Type: application/json' --post-file="$work/request" http://127.0.0.1/ubus
}
login() {
	/etc/init.d/rpcd restart
	for attempt in 1 2 3 4 5; do
		if [ "$(signatures)" = "$original_signatures" ] &&
			response=$(request 00000000000000000000000000000000 session login "{\"username\":\"fwlive-peer-fixture\",\"password\":\"$password\"}") &&
			session=$(printf '%s' "$response" | jsonfilter -e '@.result[1].ubus_rpc_session') &&
			[ "${#session}" = 32 ]; then
			return 0
		fi
		sleep "$attempt"
	done
	return 1
}
assert_rules() {
	response=$(request "$session" fwlive rules '{}')
	printf '%s' "$response" | ucode -S -e '
		import { stdin } from "fs";
		const r = json(stdin);
		assert(r?.result?.[0] === 0 && r?.result?.[1]?.backend === "nft", sprintf("%J", r));
		assert(type(r.result[1].rules) === "object");
	'
}
assert_resolve() {
	response=$(request "$session" fwlive resolve "$1")
	printf '%s' "$response" | ucode -S -e '
		import { stdin } from "fs";
		const r = json(stdin), result = r?.result?.[1];
		assert(r?.result?.[0] === 0 && type(result?.names) === "object", sprintf("%J", r));
		if (ARGV[0] === "bounded")
			assert(result?.error === "invalid_input", sprintf("%J", r));
		else if (ARGV[0] === "busy")
			assert(result?.error === "resolve_unavailable", sprintf("%J", r));
		else
			assert(!exists(result, "error"), sprintf("%J", r));
		if (ARGV[0] === "lookup")
			for (let address in ["127.0.0.1", "::1"])
				assert(match(result.names[address], /^localhost([.]lan)?$/), sprintf("%J", r));
	' "$2"
}
assert_denied() {
	for method in rules resolve; do
		response=$(request 00000000000000000000000000000000 fwlive "$method" '{}') || return 1
		printf '%s' "$response" | ucode -S -e '
			import { stdin } from "fs";
			assert(json(stdin)?.error?.code === -32002);
		' || return 1
	done
}
add luci-app-fwlive-0.1.61-r1620.apk
login
assert_denied
assert_rules
assert_resolve '{"addresses":["127.0.0.1","::1"]}' lookup
[ ! -e "$pool" ]
echo 'PASS app-only package retained stock Rules and PTR without starting the peer pool'

add fwlive-poll-runtime-1-r3.apk
login
assert_denied
awk -v path="$acl" '$2 == path' "$work/original" | sha256sum -c -
assert_resolve '{"addresses":["127.0.0.1","::1"]}' lookup
[ -d "$pool" ]
assert_rules
[ -d "$pool" ]
[ ! -e "$poll_pool" ]
(
	exec 7<"$pool/slot-one" 8<"$pool/slot-two"
	flock -n -x 7
	flock -n -x 8
	response=$(request "$session" fwlive rules '{}')
	printf '%s' "$response" | ucode -S -e '
		import { stdin } from "fs";
		const r = json(stdin);
		assert(r?.result?.[0] === 5 && length(r.result) === 1, sprintf("%J", r));
	'
	assert_resolve '{"addresses":[]}' busy
)
assert_rules
assert_resolve '{"addresses":["127.0.0.1","::1"]}' lookup
echo 'PASS native Rules and fallback PTR shared separate peer slots and recovered after contention'

package verify /mnt/fixture/base-feed/packages.adb
package -X /mnt/fixture/base-feed/packages.adb add 'ucode-mod-resolv=2026.07.09~b885dd0f-r5'
ucode -S -e 'require("resolv");'
login
assert_resolve '{"addresses":["127.0.0.1","::1"]}' lookup
padding=$(printf '%17000s' '')
assert_resolve "{\"addresses\":[\"127.0.0.1\"],\"padding\":\"$padding\"}" bounded
echo 'PASS signed resolver module enabled the native PTR reader on the installed package'

add "$baseline"
if package info -e fwlive-poll-runtime; then package del fwlive-poll-runtime; fi
package del ucode-mod-resolv
cp -p "$work/rpcd" /etc/config/rpcd
wait_owner() {
	/etc/init.d/rpcd restart
	for attempt in 1 2 3 4 5; do
		if [ "$(signatures)" = "$original_signatures" ]; then return 0; fi
		sleep "$attempt"
	done
	return 1
}
wait_owner
cmp "$work/rpcd" /etc/config/rpcd
sha256sum -c "$work/original"
rm -r "$work"
echo 'PASS restored baseline app, ACL, configuration and package world'
