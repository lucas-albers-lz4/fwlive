#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Run from a read-only fixture volume on a fresh, networkless ARM virt guest.
set -eu
umask 077
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = aarch64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-qemu-virtual-machine ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
grep -qx "DISTRIB_TARGET='armsr/armv8'" /etc/openwrt_release
for iface in /sys/class/net/*; do
	[ ! -e "$iface/device" ] || exit 1
done
sha256sum -c SHA256SUMS
command -v flock >/dev/null
command -v uclient-fetch >/dev/null

app=luci-app-fwlive
baseline="$PWD/$app-0.1.61-r2.apk"
candidate="$PWD/$app-0.1.61-r1504.apk"
feed="$PWD/feed/packages.adb"
resolver_version=2026.07.09~b885dd0f-r5
owner=/usr/libexec/fwlive-poll-lab
target=/usr/libexec/rpcd/fwlive
view=/www/luci-static/resources/view/status/fwlive.js
apk_local() { apk --no-network --repositories-file /dev/null "$@"; }
package_version() {
	local packages
	packages=$(apk_local list --installed "$app") || return 1
	printf '%s\n' "$packages" | grep -q "^$app-0[.]1[.]61-r$1 "
}
signatures() {
	local methods
	methods=$(ubus -v list fwlive) || return 1
	printf '%s\n' "$methods" | sed -n '/^[[:space:]]/p'
}
wait_signatures() {
	local attempt=0 methods
	while [ "$attempt" -lt 20 ]; do
		if methods=$(signatures 2>/dev/null) && [ "$(printf '%s\n' "$methods" | wc -l)" = 6 ]; then
			printf '%s\n' "$methods"
			return 0
		fi
		sleep 1
		attempt=$((attempt + 1))
	done
	echo 'The six fwlive methods did not register' >&2
	return 1
}
configuration() {
	sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/system \
		/usr/share/rpcd/acl.d/luci-app-fwlive.json /usr/libexec/fwlive-logging.sh
}
rpc() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","%s",%s]}\n' "$1" "$2" "$3" >"$work/request"
	uclient-fetch -T 10 -q -O - --header='Content-Type: application/json' \
		--post-file="$work/request" http://127.0.0.1/ubus
}
new_session() {
	local result sid
	result=$(ubus call session create '{"timeout":90}') || return 1
	sid=$(printf '%s\n' "$result" | jsonfilter -e '@.ubus_rpc_session') || return 1
	case "$sid" in ''|*[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
	[ "${#sid}" = 32 ] || return 1
	ubus call session grant "{\"ubus_rpc_session\":\"$sid\",\"scope\":\"ubus\",\"objects\":$1}" >/dev/null || return 1
	printf '%s\n' "$sid"
}

# A fresh TCG guest may still be initializing its stock services at login.
attempt=0
until ubus -v list session 2>/dev/null | grep -q '"create"' && pidof uhttpd >/dev/null; do
	if [ "$attempt" -ge 60 ]; then
		echo 'Stock rpcd or uhttpd did not become ready' >&2
		exit 1
	fi
	sleep 1
	attempt=$((attempt + 1))
done
installed=$(apk_local list --installed "$app" ucode-mod-resolv)
[ -z "$installed" ]
[ ! -e "$owner" ]
[ ! -L "$owner" ]
apk_local add --allow-untrusted "$baseline"
package_version 2
/etc/init.d/rpcd restart
before_signatures=$(wait_signatures)
before_configuration=$(configuration)
before_status=$(ubus -t 2 call fwlive logging_status)
before_payload=$(sha256sum "$target" "$view")
apk_local add --allow-untrusted "$candidate"
package_version 1504
/etc/init.d/rpcd restart
[ "$(wait_signatures)" = "$before_signatures" ]
[ "$(configuration)" = "$before_configuration" ]
[ "$(ubus -t 2 call fwlive logging_status)" = "$before_status" ]
candidate_payload=$(sha256sum "$target" "$view")
[ "$candidate_payload" != "$before_payload" ]
echo 'PASS ARM64 install preserved all six signatures, WAN status, configuration, and ACL bytes'

work=$(mktemp -d /tmp/fwlive-arm64.XXXXXX)
app_methods='[["fwlive","poll"],["fwlive","rules"],["fwlive","resolve"]]'
combined_methods='[["fwlive","poll"],["fwlive","rules"],["fwlive","resolve"],["log","read"]]'
combined_session=$(new_session "$combined_methods")
rpc "$combined_session" rules '{}' >"$work/rules"
addresses='{"addresses":["127.0.0.1","::1"]}'
# Check the resolver before the first poll can publish measured-load feedback.
rpc "$combined_session" resolve "$addresses" >"$work/module-absent"
ucode -S -e '
	import { readfile } from "fs";
	function body(name) {
		const wire = json(readfile(ARGV[0] + "/" + name));
		assert(wire.result?.[0] === 0, name + ": " + sprintf("%J", wire));
		return wire.result[1];
	}
	const rules = body("rules");
	assert(rules.backend == "nft" && !rules.error && length(keys(rules.rules)) > 0);
	const absent = body("module-absent");
	assert(absent.error == "no_resolver" && !length(keys(absent.names)), sprintf("%J", absent));
' "$work"
echo 'PASS ARM64 installed HTTP Rules and typed missing resolver reply'

apk_local verify "$feed"
apk_local -X "$feed" add "ucode-mod-resolv=$resolver_version"
combined_session=$(new_session "$combined_methods")
rpc "$combined_session" resolve "$addresses" >"$work/resolved"
ucode -S -e '
	import { stdin } from "fs";
	const result = json(stdin).result;
	assert(result?.[0] === 0 && !result[1].error, sprintf("%J", result));
	for (let addr in ["127.0.0.1", "::1"]) assert(match(result[1].names[addr], /^localhost([.]lan)?$/));
' <"$work/resolved"
echo 'PASS ARM64 optional stock-signed PTR module resolved loopback IPv4 and IPv6'
apk_local del ucode-mod-resolv
installed=$(apk_local list --installed ucode-mod-resolv)
[ -z "$installed" ]

app_session=$(new_session "$app_methods")
combined_session=$(new_session "$combined_methods")
logger -t fw4 'DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP SPT=12345 DPT=443'
sleep 1
poll_args='{"addresses":["50"]}'
rpc "$app_session" poll "$poll_args" >"$work/denied"
rpc "$combined_session" poll "$poll_args" >"$work/poll"
ucode -S -e '
	import { readfile } from "fs";
	const denied = json(readfile(ARGV[0] + "/denied")).result;
	const poll = json(readfile(ARGV[0] + "/poll")).result;
	assert(denied?.[0] === 0 && denied[1].error == "poll_access_denied");
	assert(poll?.[0] === 0 && !poll[1].error && length(filter(poll[1].log,
		row => match(sprintf("%J", row), /192[.]0[.]2[.]1.*198[.]51[.]100[.]1/))) > 0);
' "$work"
echo 'PASS ARM64 installed HTTP Poll separate System Log grant and controlled log row'

/etc/init.d/rpcd stop
for slot in "$owner/slot-one" "$owner/slot-two" "$owner/peers/slot-one" "$owner/peers/slot-two"; do
	[ -f "$slot" ]
	[ ! -L "$slot" ]
	(flock -n -x 9) 9<"$slot"
done
apk_local add --allow-untrusted --force-reinstall "$baseline"
package_version 2
/etc/init.d/rpcd start
[ "$(wait_signatures)" = "$before_signatures" ]
[ "$(configuration)" = "$before_configuration" ]
[ "$(ubus -t 2 call fwlive logging_status)" = "$before_status" ]
[ "$(sha256sum "$target" "$view")" = "$before_payload" ]
[ ! -e "$owner" ]
[ ! -L "$owner" ]
echo 'PASS ARM64 downgrade restored original owner, view, configuration, ACL, status and signatures'
