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
original_signatures=$(signatures)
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
add fwlive-poll-runtime-1-r3.apk
package verify /mnt/fixture/base-feed/packages.adb
package -X /mnt/fixture/base-feed/packages.adb add 'ucode-mod-resolv=2026.07.09~b885dd0f-r5'
ucode -S -e 'require("resolv");'
login
assert_denied
assert_rules
assert_resolve '{"addresses":["127.0.0.1","::1"]}' lookup
[ -d "$pool" ]
slot1="$pool/slot-one"
slot2="$pool/slot-two"
identity() { ucode -S -e 'import {stat} from "fs"; const x=stat(ARGV[0]); assert(x?.type == "file"); printf("%d:%d:%d", x.dev.major,x.dev.minor,x.inode);' "$1"; }
slot1_id=$(identity "$slot1")
slot2_id=$(identity "$slot2")
slot_free() { (flock -n 9) 9<"$1"; }
proc_fields() { local v; v=$(cat "/proc/$1/stat" 2>/dev/null) || return 1; printf '%s\n' "${v##*) }"; }
proc_start() { proc_fields "$1" | awk 'NF >= 20 { print $20 }'; }
proc_parent() { proc_fields "$1" | awk 'NF >= 20 { print $2 }'; }
same_proc() { [ -n "$2" ] && [ "$(proc_start "$1" 2>/dev/null || :)" = "$2" ]; }
ticks() { awk '{printf "%.0f", $1 * 100}' /proc/uptime; }
daemon=$(pidof rpcd)
case "$daemon" in ''|*[!0-9]*|0|1) exit 1 ;; esac
daemon_start=$(proc_start "$daemon")
[ -n "$daemon_start" ]
pin_reader() {
 local name="$1" pid owner inner ancestor depth
 for pid in $(pidof "$name" || :); do
  [ "$(readlink "/proc/$pid/exe" 2>/dev/null)" = "/usr/libexec/fwlive-poll-runtime/$name" ] || continue
  owner=$(proc_parent "$pid")
  ancestor=$owner
  for depth in 1 2 3 4 5 6; do
   [ "$ancestor" = "$daemon" ] && break
   ancestor=$(proc_parent "$ancestor" 2>/dev/null || :)
   [ -n "$ancestor" ] || break
  done
  [ "$ancestor" = "$daemon" ] || continue
  for inner in $(pidof ucode || :); do
   [ "$(proc_parent "$inner" 2>/dev/null || :)" = "$pid" ] || continue
   [ "$(awk '/^NSpid:/{print $NF}' "/proc/$inner/status")" = 1 ] || continue
   printf '%s %s %s %s %s %s %s\n' "$pid" "$(proc_start "$pid")" "$inner" "$(proc_start "$inner")" "$(readlink "/proc/$inner/ns/pid")" "$owner" "$(proc_start "$owner")"
   return 0
  done
 done
 return 1
}
chain_alive() { set -- $1; [ "$#" = 7 ] && same_proc "$1" "$2" && same_proc "$3" "$4" && same_proc "$6" "$7" && [ "$(proc_parent "$3")" = "$1" ] && [ "$(readlink "/proc/$3/ns/pid")" = "$5" ]; }
chain_gone() {
 local path ns
 set -- $1
 [ "$#" = 7 ] && ! same_proc "$1" "$2" && ! same_proc "$3" "$4" && ! same_proc "$6" "$7" || return 1
 ns=$5
 for path in /proc/[0-9]*/ns/pid; do [ "$(readlink "$path" 2>/dev/null || :)" != "$ns" ] || return 1; done
}
resolver=$(readlink -f /etc/resolv.conf)
case "$resolver" in /tmp/*) ;; *) exit 1 ;; esac
[ -f "$resolver" ]
[ ! -L "$resolver" ]
resolver_before=$(sha256sum "$resolver")
printf 'nameserver 127.0.0.2\n' > "$work/resolv"
mount --bind "$work/resolv" "$resolver"
/mnt/fixture/dns-sink sink >"$work/dns-queries" &
sink=$!
sink_start=$(proc_start "$sink")
[ -n "$sink_start" ]
exec 8</etc/config/firewall
flock -n -x 8
printf '{"jsonrpc":"2.0","id":11,"method":"call","params":["%s","fwlive","rules",{}]}\n' "$session" >"$work/rules-request"
printf '{"jsonrpc":"2.0","id":12,"method":"call","params":["%s","fwlive","resolve",{"addresses":["192.0.2.1","192.0.2.2","192.0.2.3"]}]}\n' "$session" >"$work/resolve-request"
start=$(ticks)
uclient-fetch -T 10 -q -O - --header='Content-Type: application/json' --post-file="$work/rules-request" http://127.0.0.1/ubus 8<&- >"$work/rules-response" 2>"$work/rules-error" & rules_client=$!
uclient-fetch -T 10 -q -O - --header='Content-Type: application/json' --post-file="$work/resolve-request" http://127.0.0.1/ubus 8<&- >"$work/resolve-response" 2>"$work/resolve-error" & resolve_client=$!
until rule_chain=$(pin_reader reader-rules) && ptr_chain=$(pin_reader reader-resolve) && [ -s "$work/dns-queries" ]; do
 [ "$(( $(ticks) - start ))" -lt 150 ] || { echo 'Readers or local DNS query did not become ready' >&2; exit 1; }
 ucode -e 'sleep(10)'
done
chain_alive "$rule_chain"
chain_alive "$ptr_chain"
if slot_free "$slot1"; then exit 1; fi
if slot_free "$slot2"; then exit 1; fi
[ "$(identity "$slot1")" = "$slot1_id" ]
[ "$(identity "$slot2")" = "$slot2_id" ]
same_proc "$daemon" "$daemon_start"
printf 'PINNED rules=%s resolve=%s elapsed_cs=%s\n' "$rule_chain" "$ptr_chain" "$(( $(ticks) - start ))"
stop_at=$(ticks)
/etc/init.d/rpcd stop
until [ -z "$(pidof rpcd || :)" ] && ! same_proc "$daemon" "$daemon_start" && chain_gone "$rule_chain" && chain_gone "$ptr_chain" && slot_free "$slot1" && slot_free "$slot2"; do
 [ "$(( $(ticks) - stop_at ))" -lt 150 ] || { echo 'Workers or slots remained after rpcd stop' >&2; exit 1; }
 ucode -e 'sleep(20)'
done
stopped=$(ticks)
[ "$((stopped - start))" -lt 300 ]
[ "$(identity "$slot1")" = "$slot1_id" ]
[ "$(identity "$slot2")" = "$slot2_id" ]
printf 'PASS rpcd stop removed both pinned native chains and namespaces and released both original slots in %s cs\n' "$((stopped-stop_at))"
for entry in "$rules_client:rules" "$resolve_client:resolve"; do
 client=${entry%%:*}; name=${entry#*:}; code=0; wait "$client" || code=$?
 printf 'TRANSPORT method=%s exit=%s bytes=%s\n' "$name" "$code" "$(wc -c <"$work/$name-response")"
 if [ "$code" = 0 ] && [ -s "$work/$name-response" ]; then
  ucode -S -e 'import {stdin} from "fs"; const x=json(stdin); assert(x?.error || x?.result?.[0] !== 0, sprintf("%J", x));' <"$work/$name-response"
 fi
done
flock -u 8
exec 8<&-
umount "$resolver"
[ "$(sha256sum "$resolver")" = "$resolver_before" ]
[ "$(readlink "/proc/$sink/exe")" = /mnt/fixture/dns-sink ]
same_proc "$sink" "$sink_start"
kill -TERM "$sink"
wait "$sink" || :
/etc/init.d/rpcd start
login
[ "$(pidof rpcd)" != "$daemon" ] || ! same_proc "$daemon" "$daemon_start"
assert_denied
assert_rules
assert_resolve '{"addresses":["127.0.0.1","::1"]}' lookup
slot_free "$slot1"
slot_free "$slot2"
[ "$(identity "$slot1")" = "$slot1_id" ]
[ "$(identity "$slot2")" = "$slot2_id" ]
echo 'PASS fresh session recovered native Rules and PTR after ordinary rpcd stop and restart'
add "$baseline"
if package info -e fwlive-poll-runtime; then package del fwlive-poll-runtime; fi
package del ucode-mod-resolv
cp -p "$work/rpcd" /etc/config/rpcd
/etc/init.d/rpcd restart
for attempt in 1 2 3 4 5; do [ "$(signatures)" = "$original_signatures" ] && break; sleep "$attempt"; done
[ "$(signatures)" = "$original_signatures" ]
cmp "$work/rpcd" /etc/config/rpcd
sha256sum -c "$work/original"
rm -r "$work"
echo 'PASS baseline app, ACL, firewall, network and package world restored'
