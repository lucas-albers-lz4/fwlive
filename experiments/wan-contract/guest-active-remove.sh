#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Qualify staged native RPC and apk pre-deinstall on one disposable guest.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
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
work=/tmp/fw1505-installed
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

add 2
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
	uclient-fetch -T 30 -q -O - --header='Content-Type: application/json' --post-file="$work/request" http://127.0.0.1/ubus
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
		else
			assert(result?.ok === true && result?.changed === (ARGV[0] === "changed"), sprintf("%J", result));
	' "$2" "${3:-@zone[1]}"
}

add 1610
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

# Hold only this guest's firewall reload after the native transaction commits.
init=/etc/init.d/firewall
[ -f "$init" ]
[ ! -L "$init" ]
[ "$(awk -v path="$init" '$5 == path {n++} END {print n+0}' /proc/self/mountinfo)" = 0 ]
init_hash=$(sha256sum "$init")
cp -p "$init" "$work/firewall.init"
mkdir -m 0700 "$work/gate"
cat >"$work/reload-wrapper" <<'WRAPPER'
#!/bin/sh
phase=other
if [ "$1" = reload ] && [ -f /tmp/fw1505-installed/gate/armed ]; then
	if mkdir /tmp/fw1505-installed/gate/claimed 2>/dev/null; then
		phase=first
		printf '%s\n' "$PPID" > /tmp/fw1505-installed/gate/actor
		printf 'first-held\n' >> /tmp/fw1505-installed/gate/progress
		: > /tmp/fw1505-installed/gate/ready
		until [ -f /tmp/fw1505-installed/gate/release ]; do ucode -e 'sleep(100)'; done
	else
		phase=second
	fi
fi
printf '%s-enter\n' "$phase" >> /tmp/fw1505-installed/gate/progress
rc=0
/bin/sh /etc/rc.common /tmp/fw1505-installed/firewall.init "$@" || rc=$?
printf '%s-exit=%s\n' "$phase" "$rc" >> /tmp/fw1505-installed/gate/progress
exit "$rc"
WRAPPER
chmod 0700 "$work/reload-wrapper"
client=''
mounted=0
cleanup_active() {
	status=$?
	trap - EXIT
	: >"$work/gate/release"
	if [ -n "$client" ]; then wait "$client" || :; fi
	if [ "$mounted" = 1 ]; then umount "$init" || status=1; fi
	exit "$status"
}
trap cleanup_active EXIT
trap 'exit 1' HUP INT TERM
mount --bind "$work/reload-wrapper" "$init"
mounted=1
: >"$work/gate/armed"
request "$writer_session" fwlive enable_wan_logging '{}' >"$work/active.reply" &
client=$!
ready=0
for attempt in $(seq 1 200); do
	if [ -s "$work/gate/actor" ] && [ -f "$work/gate/ready" ]; then ready=1; break; fi
	ucode -e 'sleep(100)'
done
[ "$ready" = 1 ]
printf '%s\n' first-held >"$work/expected-progress"
cmp "$work/expected-progress" "$work/gate/progress"
actor=$(cat "$work/gate/actor")
case "$actor" in ''|*[!0-9]*|0|1) exit 1 ;; esac
actor_start=$(awk '{ sub(/^.*\) /, ""); print $20 }' "/proc/$actor/stat")
[ -n "$actor_start" ]
actor_same() {
	current_start=$(awk '{ sub(/^.*\) /, ""); print $20 }' "/proc/$actor/stat" 2>/dev/null || :)
	[ -n "$current_start" ] && [ "$current_start" = "$actor_start" ]
}
wait_actor_gone() {
	for attempt in $(seq 1 100); do
		if ! actor_same; then return 0; fi
		ucode -e 'sleep(50)'
	done
	echo 'Pinned actor remained after client completion' >&2
	return 1
}
[ "$(readlink "/proc/$actor/exe")" = /usr/bin/ucode ]
[ "$(mask)" = 3 ]
[ -s "$marker" ]
verify_rules 0
rpcd_before=$(pidof rpcd)
printf 'PAUSED native_actor=%s start=%s rpcd=%s mask=3 marker=present applied=off\n' "$actor" "$actor_start" "$rpcd_before"
remove 1610
[ "$(awk '{ sub(/^.*\) /, ""); print $20 }' "/proc/$actor/stat")" = "$actor_start" ]
[ "$(readlink "/proc/$actor/exe")" = /usr/bin/ucode ]
[ "$(mask)" = 002 ]
[ ! -e "$marker" ]
verify_rules 0
printf '%s\n' first-held second-enter second-exit=0 >"$work/expected-progress"
cmp "$work/expected-progress" "$work/gate/progress"
printf 'PASS native removal restored mask and marker and completed a real second fw4 reload while original actor remained paused\n'
rm "$work/gate/armed"
: >"$work/gate/release"
client_status=0
wait "$client" || client_status=$?
client=''
printf 'HTTP_STATUS=%s ACTOR_PROC=%s MASK=%s MARKER=%s\n' "$client_status" "$(test -e "/proc/$actor/stat" && echo present || echo absent)" "$(mask || :)" "$(test -s "$marker" && echo present || echo absent)"
cat "$work/gate/progress"
printf '%s\n' first-held second-enter second-exit=0 first-enter first-exit=0 >"$work/expected-progress"
cmp "$work/expected-progress" "$work/gate/progress"
wait_actor_gone
[ "$client_status" = 0 ]
ucode -S -e '
 import { readfile } from "fs";
 const response = json(readfile(ARGV[0])), reply = response?.result?.[1];
 assert(response?.result?.[0] === 0 && reply?.ok === true && reply?.changed === true && reply?.wan_zone === "@zone[1]", sprintf("%J", response));
' "$work/active.reply"
[ "$(mask)" = 002 ]
[ ! -e "$marker" ]
verify_rules 0
ucode -e 'sleep(2000)'
[ "$(mask)" = 002 ]
[ ! -e "$marker" ]
verify_rules 0
echo 'PASS released old actor did not restore the marker, mask or nft rule after native removal'
umount "$init"
mounted=0
[ "$(sha256sum "$init")" = "$init_hash" ]

add 2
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
[ "$(sha256sum "$init")" = "$init_hash" ]
trap - EXIT HUP INT TERM
rm -r "$work"
echo 'PASS exact stock executable, ACL, config, world and nft baseline restored after active removal'
