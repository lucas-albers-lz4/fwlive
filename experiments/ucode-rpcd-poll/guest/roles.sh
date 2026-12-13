#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run only inside a throwaway, isolated, single-user OpenWrt QEMU guest.
set -eu
[ "${1:-}" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
umask 077
plugin=/usr/share/rpcd/ucode/fw1502
module=/usr/share/ucode/fw1502_contract.uc
acl=/usr/share/rpcd/acl.d/fw1502.json
for file in "$plugin" "$module" "$acl"; do
	[ ! -e "$file" ] && [ ! -L "$file" ] || exit 1
done
changes=$(uci changes rpcd)
[ -z "$changes" ]
objects=$(ubus list)
if echo "$objects" | grep -qx fw1502; then exit 1; fi
config=$(uci show rpcd)
if echo "$config" | grep -q fw1502; then exit 1; fi
work=$(mktemp -d /tmp/fw1502.XXXXXX)
cp -p /etc/config/rpcd "$work/original"
before=$(sha256sum /etc/config/rpcd /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json)
owned=''
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	failed=0
	uci revert rpcd || failed=1
	cp -p "$work/original" /etc/config/rpcd || failed=1
	for file in $owned; do rm "$file" || failed=1; done
	/etc/init.d/rpcd restart || failed=1
	sleep 2
	after=$(sha256sum /etc/config/rpcd /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json) || failed=1
	[ "$before" = "$after" ] || failed=1
	changes=$(uci changes rpcd) || failed=1
	[ -z "$changes" ] || failed=1
	objects=$(ubus list) || failed=1
	echo "$objects" | grep -qx session || failed=1
	echo "$objects" | grep -qx fwlive || failed=1
	if echo "$objects" | grep -qx fw1502; then failed=1; fi
	if [ -f "$work/request" ]; then rm "$work/request" || failed=1; fi
	if [ "$failed" != 0 ]; then
		echo "Cleanup failed. Original rpcd config retained at $work/original. Discard the guest." >&2
		exit 1
	fi
	rm "$work/original"
	rmdir "$work"
	echo 'PASS restored rpcd, firewall and package ACL hashes'
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
install_file() {
	(set -C; : > "$1")
	owned="$owned $1"
	cat > "$1"
}
install_file "$module" <poll-contract.uc
install_file "$plugin" <count.uc
install_file "$acl" <<'JSON'
{"fw1502":{"description":"Disposable count probe","read":{"ubus":{"fw1502":["count"]}}}}
JSON
password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
for role in neither app logs both writer; do
	s=$(uci add rpcd login)
	uci set "rpcd.$s.username=fw1502-$role"
	uci set "rpcd.$s.password=$hash"
	uci add_list "rpcd.$s.read=fw1502"
	case "$role" in app|both|writer) uci add_list "rpcd.$s.read=luci-app-fwlive" ;; esac
	case "$role" in logs|both) uci add_list "rpcd.$s.read=luci-mod-status-logs" ;; esac
	if [ "$role" = writer ]; then uci add_list "rpcd.$s.write=luci-app-fwlive"; fi
done
uci commit rpcd
/etc/init.d/rpcd restart
sleep 2
ubus list fw1502 | grep -qx fw1502
logger -t fw1502 'guest count test'
rpc() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$1" "$2" "$3" "$4" >"$work/request"
	uclient-fetch -T 5 -q -O - --header='Content-Type: application/json' --post-file="$work/request" http://127.0.0.1/ubus
}
for role in neither app logs both writer; do
	echo "Checking $role"
	login=$(rpc 00000000000000000000000000000000 session login "{\"username\":\"fw1502-$role\",\"password\":\"$password\"}")
	printf '%s' "$login" | ucode -S verify.uc "$role" login
	sid=$(printf '%s' "$login" | jsonfilter -e '@.result[1].ubus_rpc_session')
	[ "${#sid}" = 32 ]
	out=$(rpc "$sid" fw1502 count '{}')
	printf '%s' "$out" | ucode -S verify.uc "$role" count
	echo "PASS $role and WAN scope"
done
