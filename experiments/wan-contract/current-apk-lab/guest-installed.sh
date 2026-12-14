#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Qualify staged native RPC and apk pre-deinstall on one disposable guest.
set -eu
[ "$#" = 1 ] || { [ "$#" = 2 ] && [ "$2" = --feed-package ]; } || exit 2
[ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do
	[ ! -e "$interface/device" ]
done
sha256sum -c SHA256SUMS
umask 077
case "${2-}" in
	--feed-package) work=/tmp/fw1505-feed-writer; baseline_revision=1; candidate_revision=4 ;;
	'') work=/tmp/fw1505-installed; baseline_revision=2; candidate_revision=1610 ;;
esac
package=luci-app-fwlive
acl=/usr/share/rpcd/acl.d/luci-app-fwlive.json
marker=/etc/fwlive/wan-log-baseline-v2
writer=/var/run/fwlive/wan-writer
mkdir -m 0700 "$work"
installed() { apk --no-network --repositories-file /dev/null list --installed "$package" | grep -q "^$package-0[.]1[.]61-r$1 "; }
add() {
	apk --no-network --repositories-file /dev/null add --allow-untrusted --force-reinstall "/mnt/fixture/$package-0.1.61-r$1.apk" > "$work/apk" 2>&1 || {
		cat "$work/apk" >&2
		return 1
	}
	installed "$1"
}
remove() {
	apk --no-network --repositories-file /dev/null del "$package" > "$work/apk" 2>&1 || {
		cat "$work/apk" >&2
		return 1
	}
	grep -Fq "Executing $package-0.1.61-r$1.pre-deinstall" "$work/apk"
}
mask() { uci -q get 'firewall.@zone[1].log'; }
signatures() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
wait_owner() {
	/etc/init.d/rpcd restart
	for attempt in 1 2 3 4 5; do
		test "$(signatures)" = "$original_signatures" && return 0
		sleep "$attempt"
	done
	return 1
}
verify_rules() {
	nft list chain inet fw4 forward_wan > "$work/forward-wan"
	awk -v count="$1" 'index($0, "log prefix \"reject wan forward: \"") { logs++ } END { exit logs+0 != count }' "$work/forward-wan"
}
reset_writer() {
	[ ! -L "$writer" ]
	if [ -d "$writer" ]; then
		[ ! -s "$writer/firewall" ]
		[ ! -L "$writer/firewall" ]
		rm -f "$writer/firewall"
		rmdir "$writer"
	fi
	[ ! -e "$writer" ]
}

add "$baseline_revision"
for path in "$marker" /etc/fwlive/wan-log-baseline /etc/fwlive/logging.lock \
	/var/run/fwlive/wan-log-generation /var/run/fwlive/wan-log-reload-intent "$writer"; do
	[ ! -e "$path" ]
	[ ! -L "$path" ]
done
original_signatures=$(signatures)
[ "$(printf '%s\n' "$original_signatures" | wc -l)" = 6 ]
sha256sum "$acl" /etc/config/network /etc/config/system /etc/apk/world /usr/libexec/rpcd/fwlive > "$work/original"
sha256sum "$acl" > "$work/acl"
cp -p /etc/config/firewall "$work/firewall"
cp -p /etc/config/rpcd "$work/rpcd"
pending=$(uci changes firewall)
[ -z "$pending" ]
pending=$(uci changes rpcd)
[ -z "$pending" ]
fw4 check
/etc/init.d/firewall reload
nft -s list ruleset > "$work/initial-rules"
verify_rules 0

uci set 'firewall.@zone[1].log=002'
uci commit firewall
password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
for role in reader writer; do
	section=$(uci add rpcd login)
	uci set "rpcd.$section.username=fwlive-guest-$role"
	uci set "rpcd.$section.password=$hash"
	uci add_list "rpcd.$section.read=luci-app-fwlive"
	if [ "$role" = writer ]; then uci add_list "rpcd.$section.write=luci-app-fwlive"; fi
done
uci commit rpcd
request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$1" "$2" "$3" "$4" > "$work/request"
	uclient-fetch -T 10 -q -O - --header='Content-Type: application/json' --post-file="$work/request" http://127.0.0.1/ubus
}
login() {
	response=$(request 00000000000000000000000000000000 session login "{\"username\":\"fwlive-guest-$1\",\"password\":\"$password\"}") || return 1
	printf '%s' "$response" | jsonfilter -e '@.result[1].ubus_rpc_session'
}
assert_toggle() {
	response=$(request "$writer_session" fwlive "$1" '{}') || return 1
	printf '%s' "$response" | ucode -S -e '
		import { stdin } from "fs";
		const response = json(stdin), result = response?.result?.[1];
		assert(response?.result?.[0] === 0 && result?.wan_zone === ARGV[1], sprintf("%J", response));
		if (ARGV[0] === "pending")
			assert(result?.ok === false && result?.changed === false && result?.error === "firewall_changes_pending", sprintf("%J", result));
		else if (ARGV[0] === "legacy")
			assert(result?.ok === false && result?.changed === false && result?.error === "legacy_baseline_present", sprintf("%J", result));
		else
			assert(result?.ok === true && result?.changed === (ARGV[0] === "changed"), sprintf("%J", result));
	' "$2" "${3:-@zone[1]}"
}

add "$candidate_revision"
grep -Fq 'Upgrading luci-app-fwlive' "$work/apk"
wait_owner
sha256sum -c "$work/acl"
reader_session=$(login reader)
writer_session=$(login writer)
[ "${#reader_session}" = 32 ]
[ "${#writer_session}" = 32 ]
[ "$writer_session" != "$reader_session" ]
before=$(sha256sum /etc/config/firewall)
for method in enable_wan_logging disable_wan_logging; do
	response=$(request "$reader_session" fwlive "$method" '{}')
	printf '%s' "$response" | ucode -S -e '
		import { stdin } from "fs";
		assert(json(stdin)?.error?.code === -32002);
	'
	[ "$before" = "$(sha256sum /etc/config/firewall)" ]
	[ ! -e "$marker" ]
done
echo 'PASS stock HTTP roles denied both WAN methods to the read-only session'
for session in "$reader_session" "$writer_session"; do
	response=$(request "$session" fwlive logging_status '{}')
	printf '%s' "$response" | ucode -S -e '
		import { stdin } from "fs";
		assert(json(stdin)?.result?.[0] === 0);
	'
done

uci set 'firewall.@zone[0].input=DROP'
pending=$(uci changes firewall)
[ -n "$pending" ]
before=$(sha256sum /etc/config/firewall /tmp/.uci/firewall)
assert_toggle enable_wan_logging pending
[ "$before" = "$(sha256sum /etc/config/firewall /tmp/.uci/firewall)" ]
[ ! -e "$marker" ]
verify_rules 0
uci revert firewall

if [ "$candidate_revision" = 4 ]; then
	legacy=/etc/fwlive/wan-log-baseline
	printf '002\n' > "$legacy"
	assert_toggle enable_wan_logging legacy
	printf '002\n' | cmp - "$legacy"
	[ "$(mask)" = 002 ]
	[ ! -e "$marker" ]
	[ ! -e "$writer" ]
	rm "$legacy"
	echo 'PASS the regular package delegated a legacy marker to the stock writer'
	(
		# shellcheck source=/dev/null
		. /usr/libexec/fwlive-logging.sh
		wan_log_capture_toggle enable
		entry=/usr/libexec/fwlive-wan-native/installed-entry.uc
		set -- enable "${zone:?missing captured zone}" "$WAN_LOG_OPERATION_WRITE_ID" "$WAN_LOG_OPERATION_NAME" \
			"$WAN_LOG_OPERATION_NETWORK" "$WAN_LOG_OPERATION_DEVICE" "${WAN_LOG_OPERATION_SECTION:--}"
		selection=$(ucode -S "$entry" --check "$@")
		old_input=$(uci -q get 'firewall.@zone[1].input')
		[ "$old_input" != ACCEPT ]
		uci set 'firewall.@zone[1].input=ACCEPT'
		uci commit firewall
		response=$(ucode -S "$entry" "$@" "$selection")
		printf '%s' "$response" | ucode -S -e '
			import { stdin } from "fs";
			const r = json(stdin);
			assert(r?.changed === false && r?.error === "wan_zone_identity_changed", sprintf("%J", r));
		'
		[ "$(mask)" = 002 ]
		[ ! -e "$marker" ]
		uci set "firewall.@zone[1].input=$old_input"
		uci commit firewall
	)
	echo 'PASS the native lock check refused a change to the captured WAN section'
	generation=/var/run/fwlive/wan-log-generation
	prior_generation=0
	if [ -f "$generation" ]; then prior_generation=$(cat "$generation"); fi
	printf 'interrupted baseline\n' > "$marker.new"
	printf '999\n' > "$generation.new"
fi

reset_writer
assert_toggle enable_wan_logging changed
[ "$(mask)" = 3 ]
[ -d "$writer" ]
[ -s "$marker" ]
if [ "$candidate_revision" = 4 ]; then
	[ ! -e "$marker.new" ]
	[ ! -e "$generation.new" ]
	[ "$(cat "$generation")" = "$((prior_generation + 1))" ]
	[ "$(tail -n 1 "$marker")" = 002 ]
	echo 'PASS native WAN retried after unfinished baseline and generation writes'
fi
verify_rules 1
saved=$(sha256sum "$marker")
assert_toggle enable_wan_logging unchanged
[ "$saved" = "$(sha256sum "$marker")" ]
reset_writer
assert_toggle disable_wan_logging changed
[ -d "$writer" ]
[ "$(mask)" = 2 ]
[ ! -e "$marker" ]
verify_rules 0
echo 'PASS native WAN RPC preserved pending staging and applied Enable and Disable'

uci set 'firewall.@zone[1].log=002'
uci commit firewall
reset_writer
assert_toggle enable_wan_logging changed
[ -d "$writer" ]
saved=$(sha256sum /etc/config/firewall "$marker")
add "$baseline_revision"
grep -Fq 'Downgrading luci-app-fwlive' "$work/apk"
[ "$saved" = "$(sha256sum /etc/config/firewall "$marker")" ]
verify_rules 1
remove "$baseline_revision"
[ "$(mask)" = 002 ]
[ ! -e "$marker" ]
verify_rules 0
echo 'PASS downgrade preserved the native baseline and the stock removal hook restored it'

add "$candidate_revision"
wait_owner
writer_session=$(login writer)
[ "${#writer_session}" = 32 ]
uci rename 'firewall.@zone[1]=wan_test'
uci commit firewall
reset_writer
assert_toggle enable_wan_logging changed wan_test
[ -d "$writer" ]
verify_rules 1
reset_writer
remove "$candidate_revision"
[ -d "$writer" ]
[ "$(mask)" = 002 ]
[ ! -e "$marker" ]
verify_rules 0
echo 'PASS native pre-deinstall used the installed writer and applied Restore'

add "$baseline_revision"
cp -p "$work/firewall" /etc/config/firewall
cp -p "$work/rpcd" /etc/config/rpcd
wait_owner
fw4 check
/etc/init.d/firewall reload
nft -s list ruleset > "$work/restored-rules"
cmp "$work/initial-rules" "$work/restored-rules"
cmp "$work/firewall" /etc/config/firewall
cmp "$work/rpcd" /etc/config/rpcd
sha256sum -c "$work/original"
rm -r "$work"
echo 'PASS restored the original app, ACL, config, world and stateless nft rules'
