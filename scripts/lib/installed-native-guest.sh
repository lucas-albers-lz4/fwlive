#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Only invoked from the read-only disk of qemu-installed-native-smoke.py.
set -eu
[ "$#" = 3 ]
[ "$1" = --disposable-qemu ]
[ "$(id -u)" = 0 ]
[ "$(pwd -P)" = /mnt/fixture ]
arch=$2
mode=$3
case "$arch:$(uname -m):$(cat /tmp/sysinfo/board_name)" in
	x86_64:x86_64:qemu-standard-pc-q35-ich9-2009|aarch64_generic:aarch64:qemu-qemu-virtual-machine) ;;
	*) exit 2 ;;
esac
case "$mode" in standalone|optional) ;; *) exit 2 ;; esac
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do [ ! -e "$interface/device" ]; done
sha256sum -c SHA256SUMS
umask 077
work=$(mktemp -d /tmp/fwlive-six.XXXXXX)
for _ in $(seq 1 40); do
	if [ "$(ubus list session 2>/dev/null)" = session ] && netstat -ltn | grep -qE '[.:]80[[:space:]]'; then break; fi
	sleep 1
done
[ "$(ubus list session)" = session ]
[ -z "$(uci changes)" ]
sha256sum /etc/config/network /etc/config/firewall /etc/config/rpcd /etc/apk/world > "$work/baseline"
cp -p /etc/config/rpcd /etc/config/firewall "$work/"
mkdir "$work/keys"
cp -a /etc/apk/keys/. "$work/keys/"
cp fwlive-feed.rsa.pub "$work/keys/"
base=/mnt/fixture/base/packages.adb
feed=/mnt/fixture/feed/packages.adb
app=$(sed -n '1p' versions)
runtime=$(sed -n '2p' versions)

pkg() { apk --no-network --repositories-file /dev/null --keys-dir "$work/keys" "$@"; }
revision() {
	pkg query --installed --format json --fields name,version,arch "$1" > "$work/query"
	[ "$(jsonfilter -i "$work/query" -e '@[*].name')" = "$1" ]
	[ "$(jsonfilter -i "$work/query" -e '@[0].version')" = "$2" ]
	[ "$(jsonfilter -i "$work/query" -e '@[0].arch')" = "$3" ]
	echo "PASS $1 $2 $3"
}
absent() {
	if pkg info -e "$1"; then echo "Unexpected $1" >&2; exit 1; fi
}
absent luci-app-fwlive
absent fwlive-poll-runtime
absent ucode-mod-resolv
pkg verify "$base" "$feed"
stock=/usr/libexec/fwlive-poll/fwlive-stock.sh
if [ "$mode" = optional ]; then
	pkg -X "$feed" -X "$base" add "luci-app-fwlive=$app"
	revision fwlive-poll-runtime "$runtime" "$arch"
	[ -x /usr/libexec/fwlive-poll-runtime/guard ]
	[ -f /usr/libexec/fwlive-poll-runtime/abi-1 ]
	pkg info -e ucode-mod-resolv
	ucode -S -e 'require("resolv");'
	cmp /usr/libexec/fwlive-poll/poll-native-1 /usr/libexec/fwlive-poll-runtime/poll-native-1
else
	pkg -X "$feed" -X "$base" add "luci-app-fwlive=$app" "!fwlive-poll-runtime"
	absent fwlive-poll-runtime
	absent ucode-mod-resolv
fi
revision luci-app-fwlive "$app" noarch

# Stock-role subset of qemu-acl-session-smoke.sh, using the System Log
# role. Keep credentials, session IDs and HTTP bodies out of serial output.
password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
for role in reader writer app logs neither; do
	section=$(uci add rpcd login)
	uci set "rpcd.$section.username=six-$role"
	uci set "rpcd.$section.password=$hash"
	case "$role" in reader|writer|app) uci add_list "rpcd.$section.read=luci-app-fwlive" ;; esac
	case "$role" in reader|writer|logs) uci add_list "rpcd.$section.read=luci-mod-status-logs" ;; esac
	if [ "$role" = neither ]; then uci add_list "rpcd.$section.read=luci-base"; fi
	if [ "$role" = writer ]; then uci add_list "rpcd.$section.write=luci-app-fwlive"; fi
done
uci commit rpcd
/etc/init.d/rpcd restart
request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$1" "$2" "$3" "$4" > "$work/request"
	uclient-fetch -T 15 -q -O "$work/reply" --header='Content-Type: application/json' \
		--post-file="$work/request" http://127.0.0.1/ubus
}
login() {
	for attempt in 1 2 3 4 5; do
		if request 00000000000000000000000000000000 session login "{\"username\":\"six-$1\",\"password\":\"$password\"}" &&
			sid=$(jsonfilter -i "$work/reply" -e '@.result[1].ubus_rpc_session') &&
			[ "${#sid}" = 32 ] && [ "$sid" != 00000000000000000000000000000000 ]; then
			printf '%s' "$sid"
			return
		fi
		sleep "$attempt"
	done
	return 1
}
reader=$(login reader)
writer=$(login writer)
app_only=$(login app)
logs_only=$(login logs)
neither=$(login neither)
denied() {
	request "$@"
	[ "$(jsonfilter -i "$work/reply" -e '@.error.code')" = -32002 ]
}
denied "$app_only" log read '{}'
request "$app_only" fwlive poll '{}'
ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result; assert(r[0]===0 && r[1].error==="poll_access_denied" && length(r[1].log)===0);' < "$work/reply"
request "$neither" file list '{"path":"/etc/config"}'
[ "$(jsonfilter -i "$work/reply" -e '@.result[0]')" = 0 ]
denied "$neither" log read '{}'
for sid in "$logs_only" "$neither"; do
	for method in poll rules resolve logging_status; do
		denied "$sid" fwlive "$method" '{}'
	done
done
for sid in "$logs_only" "$reader"; do
	request "$sid" log read '{"lines":1,"stream":false}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[0]')" = 0 ]
done
marker=/etc/fwlive/wan-log-baseline-v2
clean_state() {
	for path in "$@" /var/run/fwlive/wan-log-reload-intent "$marker"; do
		[ ! -e "$path" ]
		[ ! -L "$path" ]
	done
}
before=$(sha256sum /etc/config/firewall)
for method in enable_wan_logging disable_wan_logging; do
	for sid in "$reader" "$app_only" "$logs_only" "$neither"; do
		denied "$sid" fwlive "$method" '{}'
	done
	[ "$before" = "$(sha256sum /etc/config/firewall)" ]
	[ -z "$(uci changes firewall)" ]
	clean_state /var/run/fwlive/wan-writer
done
echo 'PASS separate grants denied Poll, both writes denied to read-only session'

# Bind only in the disposable overlay. Emit a fixed label, never script
# arguments or session IDs. Each request must hit its own expected worker.
bin=/usr/bin/ucode
logging=/usr/libexec/fwlive-logging.sh
sha256sum "$bin" "$logging" > "$work/installed"
cp -p "$bin" "$work/ucode"
ln -s ucode "$work/utpl"
ln -s ucode "$work/ucc"
{
	printf '#!/bin/sh\nwork=%s\n' "$work"
	cat <<'TRACE'
case "$1:${2-}:${3-}" in
	-S:/usr/libexec/fwlive-poll-runtime/poll-owner.uc:50) echo poll ;;
	/usr/libexec/fwlive-poll-runtime/rules.uc:list:ruleset) echo rules ;;
	-S:/usr/libexec/fwlive-poll-runtime/resolve-stdin.uc:) echo resolve ;;
	-S:/usr/libexec/fwlive-logging-status-worker.uc:) echo logging_status ;;
	-S:/usr/libexec/fwlive-wan-native/preflight-entry.uc:enable) echo enable_wan_logging ;;
	-S:/usr/libexec/fwlive-wan-native/preflight-entry.uc:disable) echo disable_wan_logging ;;
esac >> "$work/calls"
# fw4 uses template mode through the utpl symlink. Preserve argv[0] semantics.
case "${0##*/}" in utpl|ucc) exec "$work/${0##*/}" "$@" ;; esac
exec "$work/ucode" "$@"
TRACE
} > "$work/trace"
chmod 0700 "$work/trace"
mount --bind "$work/trace" "$bin"
cp -p "$logging" "$work/logging"
printf '\nwan_log_capture_toggle() { exit 99; }\n' >> "$work/logging"
mount --bind "$work/logging" "$logging"
# The standalone app uses shell functions for these three methods. Record
# entry into those functions without changing their inputs or return codes.
if [ "$mode" = standalone ]; then
	sha256sum "$stock" >> "$work/installed"
	awk -v trace="$work/calls" '
		{ print }
		$0 == "fetch_firewall_logs() {" { print "echo stock-poll >> " trace }
		$0 == "build_rules_map() {" { print "echo stock-rules >> " trace }
		$0 == "resolve_addresses() {" { print "echo stock-resolve >> " trace }
	' "$stock" > "$work/stock"
	chmod 0700 "$work/stock"
	sh -n "$work/stock"
	mount --bind "$work/stock" "$stock"
fi
call() {
	: > "$work/calls"
	request "$1" fwlive "$2" "$3"
	[ "$(jsonfilter -i "$work/reply" -e '@.result[0]')" = 0 ]
	expected=$2
	case "$mode:$2" in standalone:poll|standalone:rules|standalone:resolve) expected="stock-$2" ;; esac
	[ "$(cat "$work/calls")" = "$expected" ]
	echo "PASS worker $expected"
}
logger -t fw4 'SIX_NATIVE: DROP IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.10 PROTO=TCP SPT=12345 DPT=443 LEN=52'
sleep 1
call "$reader" poll '{"addresses":["50"]}'
ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(!r.error && type(r.log)==="array" && type(r.summary)==="object");
	assert(length(filter(r.log, (row) => index(row.msg, "SIX_NATIVE: DROP IN=wan OUT= SRC=192.0.2.10") > -1))>0);' < "$work/reply"
call "$reader" rules '{}'
ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(r.backend==="nft" && type(r.rules)==="object");' < "$work/reply"
call "$reader" resolve '{"addresses":["127.0.0.1","::1"]}'
ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(!r.error); for(let a in ["127.0.0.1","::1"]) assert(match(r.names[a],/^localhost([.]lan)?$/));' < "$work/reply"
echo "PASS $mode Poll, Rules and PTR worker selection and replies"
call "$reader" logging_status '{}'
ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(type(r.blockers)==="array" && r.wan_zone==="@zone[1]");' < "$work/reply"
echo 'PASS native logging status'
uci set 'firewall.@zone[0].input=DROP'
[ -n "$(uci changes firewall)" ]
pending=$(sha256sum /etc/config/firewall /tmp/.uci/firewall)
for method in enable_wan_logging disable_wan_logging; do
	call "$writer" "$method" '{}'
	ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(r.ok===false && r.changed===false && r.error==="firewall_changes_pending");' < "$work/reply"
	[ "$pending" = "$(sha256sum /etc/config/firewall /tmp/.uci/firewall)" ]
	clean_state /var/run/fwlive/wan-writer
done
echo 'PASS native staged refusal preserved firewall, delta and lifecycle state'
uci revert firewall
uci set 'firewall.@zone[1].log=002'
uci commit firewall
fw4 check
/etc/init.d/firewall reload
wan_change() {
	call "$writer" "$1" '{}'
	echo "PASS $1 preflight"
	ucode -S -e 'import {stdin} from "fs"; let r=json(stdin).result[1]; assert(r.ok===true && r.changed===true);' < "$work/reply"
	[ "$(uci -q get 'firewall.@zone[1].log')" = "$2" ]
	[ -z "$(uci changes firewall)" ]
	nft list chain inet fw4 forward_wan > "$work/rules"
	echo "PASS $1 mask $2"
}
wan_change enable_wan_logging 3
[ -s "$marker" ]
grep -Fq 'log prefix "reject wan forward: "' "$work/rules"
wan_change disable_wan_logging 2
[ -d /var/run/fwlive/wan-writer ]
[ ! -s /var/run/fwlive/wan-writer/firewall ]
clean_state
if grep -Fq 'log prefix "reject wan forward: "' "$work/rules"; then exit 1; fi
echo 'PASS changed native Enable and Disable with canonical mask, marker and nft rules'
if [ "$mode" = standalone ]; then umount "$stock"; fi
umount "$logging"
umount "$bin"
sha256sum -c "$work/installed"
if [ "$mode" = standalone ]; then
	pkg del luci-app-fwlive fwlive-poll-runtime
else
	pkg del luci-app-fwlive
fi
absent luci-app-fwlive
absent fwlive-poll-runtime
cp -p "$work/firewall" "$work/rpcd" /etc/config/
/etc/init.d/rpcd restart
/etc/init.d/firewall reload
sha256sum -c "$work/baseline"
echo 'PASS restored helpers, configuration and APK world'
