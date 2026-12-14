#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Additional r1504 checks called by the lab package fixture after upgrade.
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /tmp/fw1502 ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$(uname -m)" = x86_64 ]
feed=$2
sink=$3
owner=/usr/libexec/fwlive-poll-lab
peers=$owner/peers
resolver=ucode-mod-resolv
version=2026.07.09~b885dd0f-r5
[ ! -L "$sink" ] && [ -x "$sink" ] || exit 1
resolver_inventory() { apk --no-network --repositories-file /dev/null list --installed "$resolver"; }
prepared_inventory=$(resolver_inventory) || exit 1
[ -z "$prepared_inventory" ]
rpcd_pending=$(uci changes rpcd) || exit 1
[ -z "$rpcd_pending" ]
for marker in omit-nft silent hot; do
	[ ! -e "$peers/$marker" ] && [ ! -L "$peers/$marker" ] || exit 1
done
ucode -S -e '
	import { lstat, readfile } from "fs";
	const p = ARGV[0];
	const privateDir = lstat(p);
	assert(privateDir?.uid == 0 && privateDir.mode == 448 && privateDir.type == "directory");
	for (let name in ["reader-rules", "reader-resolve", "rules.uc", "worker", "failure-bin/nft"]) {
		const file = lstat(p + "/" + name);
		assert(file?.uid == 0 && file.mode == 448 && file.type == "file");
	}
	for (let name in ["slot-one", "slot-two", "dispatch.sh", "resolve.uc", "resolve-stdin.uc"]) {
		const file = lstat(p + "/" + name);
		assert(file?.uid == 0 && file.mode == 384 && file.type == "file");
	}
	const view = readfile("/www/luci-static/resources/view/status/fwlive.js");
	const rules = match(view, /const\s+callFwliveRules\s*=\s*rpc\.declare\(\{[^}]+\}\)/);
	assert(rules && match(rules[0], /reject\s*:\s*true/));
' "$peers"
listing=$(ubus list)
if printf '%s\n' "$listing" | grep -Eq '^fw1500shared$|^fw1504$'; then exit 1; fi

umask 077
work=$(mktemp -d /tmp/fw1500-integrated.XXXXXX)
cp -p /etc/config/rpcd "$work/original"
firewall_before=$(sha256sum /etc/config/firewall)
module_owned=0
hold=0
omitted=0
silent=0
sink_pid=''
sink_start=''
rules_client=''
ptr_client=''
proc_fields() {
	local entry
	entry=$(cat "/proc/$1/stat" 2>/dev/null) || return 1
	printf '%s\n' "${entry##*) }"
}
proc_pid_start() { proc_fields "$1" | awk 'NF >= 20 { print $20 }'; }
proc_parent() { proc_fields "$1" | awk 'NF >= 20 { print $2 }'; }
same_proc() { [ -n "$2" ] && [ "$(proc_pid_start "$1")" = "$2" ]; }
ticks() { awk '{printf "%d", $1*100}' /proc/uptime; }
slot_idle() { (flock -n 9) 9<"$1"; }
all_idle() {
	slot_idle "$owner/slot-one" && slot_idle "$owner/slot-two" &&
		slot_idle "$peers/slot-one" && slot_idle "$peers/slot-two"
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	if [ "$hold" = 1 ]; then flock -u 8 || result=1; exec 8<&-; fi
	if [ "$silent" = 1 ]; then rm "$peers/silent" || result=1; fi
	if [ "$omitted" = 1 ]; then rm "$peers/omit-nft" || result=1; fi
	if [ -n "$rules_client" ]; then wait "$rules_client" || :; fi
	if [ -n "$ptr_client" ]; then wait "$ptr_client" || :; fi
	if [ -n "$sink_pid" ] && same_proc "$sink_pid" "$sink_start"; then
		if [ "$(readlink "/proc/$sink_pid/exe")" = "$sink" ]; then
			kill -TERM "$sink_pid" || result=1
			wait "$sink_pid" || :
		else
			result=1
		fi
	fi
	if inventory=$(resolver_inventory); then
		if [ "$module_owned" = 1 ] && [ -n "$inventory" ]; then
			apk --no-network --repositories-file /dev/null del "$resolver" || result=1
		fi
	else
		result=1
	fi
	if inventory=$(resolver_inventory); then
		[ "$inventory" = "$prepared_inventory" ] || result=1
	else
		result=1
	fi
	uci revert rpcd || result=1
	cp -p "$work/original" /etc/config/rpcd || result=1
	if pidof rpcd >/dev/null; then /etc/init.d/rpcd restart || result=1; else /etc/init.d/rpcd start || result=1; fi
	[ "$(sha256sum /etc/config/firewall)" = "$firewall_before" ] || result=1
	if [ "$result" = 0 ]; then
		rm -r "$work"
		echo 'PASS integrated reads restored RPC configuration, firewall checksum and optional module inventory'
	else
		printf 'Integrated fixture failed. Discard this guest; fixture evidence: %s\n' "$work" >&2
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
case "$hash" in '$'*) ;; *) exit 1 ;; esac
account="fw-integrated-${password%%-*}"
for role in luci-app-fwlive luci-mod-status-logs; do
	section=$(uci add rpcd login)
	uci set "rpcd.$section.username=$account-$role"
	uci set "rpcd.$section.password=$hash"
	uci add_list "rpcd.$section.read=luci-base"
	uci add_list "rpcd.$section.read=$role"
done
uci commit rpcd
/etc/init.d/rpcd restart
sleep 2
request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}\n' "$2" "$3" "$4" "$5" >"$work/request.$1"
}
fetch() {
	uclient-fetch -T "$2" -q -O - --header='Content-Type: application/json' \
		--post-file="$work/request.$1" http://127.0.0.1/ubus
}
login() {
	local session
	request login 00000000000000000000000000000000 session login "{\"username\":\"$account-$1\",\"password\":\"$password\"}"
	session=$(fetch login 3 | jsonfilter -e '@.result[1].ubus_rpc_session') || return 1
	case "$session" in ''|*[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
	[ "${#session}" = 32 ] || return 1
	printf '%s\n' "$session"
}
known='{"addresses":["127.0.0.1","127.0.0.1","::1"]}'
slow='{"addresses":["192.0.2.1","192.0.2.2","192.0.2.3","192.0.2.4","192.0.2.5","192.0.2.6"]}'
requests() {
	request rules "$1" fwlive rules '{}'
	request resolve "$1" fwlive resolve "$known"
	request slow "$1" fwlive resolve "$slow"
}
app=$(login luci-app-fwlive)
logs_only=$(login luci-mod-status-logs)
requests "$app"
for method in rules resolve; do
	request denied "$logs_only" fwlive "$method" '{}'
	[ "$(fetch denied 3 | jsonfilter -e '@.error.code')" = -32002 ]
done
fetch resolve 6 >"$work/missing"
ucode -S -e '
	import { stdin } from "fs";
	const r = json(stdin).result;
	assert(r?.[0] == 0 && r[1].error == "no_resolver" && !length(keys(r[1].names)));
' <"$work/missing"
echo 'PASS stock HTTP roles and typed PTR unavailable without the optional module'
printf '%s  %s\n' 828bd46ef68eefb6c2946706cf365bbfeda9e146785cc68bdc499e64b6c57e44 "$feed/packages.adb" \
	7f701dd61fccf6afbec831b93a851d766303c73964cc85f85cb10256c557876b "$feed/$resolver-$version.apk" | sha256sum -c -
apk verify "$feed/packages.adb"
module_owned=1
apk --no-network --repositories-file /dev/null -X "$feed/packages.adb" add "$resolver=$version"
# Package hooks can reload rpcd. Reauthenticate after the dependency change.
app=$(login luci-app-fwlive)
requests "$app"
fetch rules 6 >"$work/rules"
fetch resolve 6 >"$work/resolve"
( set -C; : >"$peers/omit-nft" )
omitted=1
fetch rules 6 >"$work/partial"
rm "$peers/omit-nft"
omitted=0
ucode -S -e '
	import { readfile } from "fs";
	function reply(name) {
		const wire = json(readfile(ARGV[0] + "/" + name));
		const r = wire.result;
		assert(r?.[0] === 0, name + ": " + (wire.error?.code ?? r?.[0]));
		return r[1];
	}
	const rules = reply("rules");
	const ptr = reply("resolve");
	const partial = reply("partial");
	assert(rules.backend == "nft" && !rules.error && length(keys(rules.rules)) > 0);
	assert(!ptr.error && length(keys(ptr.names)) == 2);
	for (let key in ["127.0.0.1", "::1"]) assert(match(ptr.names[key], /^localhost([.]lan)?$/));
	assert(partial.error == "no_backend" && length(keys(partial.rules)) > 0 && length(keys(partial.targets)) > 0);
	for (let field in ["rules", "targets", "target_folds"])
		for (let key in keys(partial[field])) assert(partial[field][key] == rules[field][key]);
' "$work"
echo "PASS installed rules, completed UCI partial and IPv4/IPv6 loopback PTR with $resolver-$version"

# Only the complete Rules deadline emits the nonzero ubus status used by
# the private LuCI declaration. The lock holds the ordinary UCI command.
exec 8</etc/config/firewall
flock -n -x 8
hold=1
started=$(ticks)
fetch rules 8 8<&- >"$work/timeout"
elapsed=$(( $(ticks) - started ))
[ "$elapsed" -ge 480 ] && [ "$elapsed" -lt 620 ] || exit 1
ucode -S -e '
	import { stdin } from "fs";
	const r = json(stdin);
	assert(r.result?.[0] == 5 && length(r.result) == 1);
' <"$work/timeout"
all_idle
flock -u 8
exec 8<&-
hold=0
printf 'PASS full Rules deadline emitted status 5 in %s cs, all installed slots reusable\n' "$elapsed"

pin() {
	local name="$1" p child process_owner
	for p in $(pidof "$name" || :); do
		[ "$(readlink "/proc/$p/exe" 2>/dev/null)" = "$peers/$name" ] || continue
		process_owner=$(proc_parent "$p")
		[ "$(proc_parent "$process_owner")" = "$daemon" ] || continue
		for child in $(pidof ucode || :); do
			[ "$(proc_parent "$child")" = "$p" ] || continue
			[ "$(awk '/^NSpid:/{print $NF}' "/proc/$child/status")" = 1 ] || continue
			printf '%s %s %s %s %s %s %s\n' "$p" "$(proc_pid_start "$p")" "$child" \
				"$(proc_pid_start "$child")" "$(readlink "/proc/$child/ns/pid")" \
				"$process_owner" "$(proc_pid_start "$process_owner")"
			return 0
		done
	done
	return 1
}
chain_live() {
	# shellcheck disable=SC2086
	set -- $1
	[ "$#" = 7 ] && same_proc "$1" "$2" && same_proc "$3" "$4" && same_proc "$6" "$7" &&
		[ "$(proc_parent "$1")" = "$6" ] && [ "$(proc_parent "$6")" = "$daemon" ] &&
		[ "$(proc_parent "$3")" = "$1" ] && [ "$(readlink "/proc/$3/ns/pid")" = "$5" ]
}
chain_gone() {
	local path
	# shellcheck disable=SC2086
	set -- $1
	[ "$#" = 7 ] && ! same_proc "$1" "$2" && ! same_proc "$3" "$4" && ! same_proc "$6" "$7" || return 1
	for path in /proc/[0-9]*/ns/pid; do
		[ "$(readlink "$path" 2>/dev/null || :)" != "$5" ] || return 1
	done
}

daemon=$(pidof rpcd)
daemon_start=$(proc_pid_start "$daemon")
[ -n "$daemon_start" ]
"$sink" sink >"$work/queries" &
sink_pid=$!
sink_start=$(proc_pid_start "$sink_pid")
[ -n "$sink_start" ]
( set -C; : >"$peers/silent" )
silent=1
exec 8</etc/config/firewall
flock -n -x 8
hold=1
launch=$(ticks)
fetch rules 8 8<&- >"$work/interrupted-rules" 2>/dev/null &
rules_client=$!
fetch slow 6 8<&- >"$work/interrupted-ptr" 2>/dev/null &
ptr_client=$!
until rules_chain=$(pin reader-rules) && ptr_chain=$(pin reader-resolve) && [ -s "$work/queries" ]; do
	[ "$(( $(ticks) - launch ))" -lt 100 ]
	ucode -e 'sleep(10)'
done
chain_live "$rules_chain"
chain_live "$ptr_chain"
rules_slot=$(readlink "/proc/${rules_chain%% *}/fd/6")
ptr_slot=$(readlink "/proc/${ptr_chain%% *}/fd/6")
case "$rules_slot:$ptr_slot" in
	"$peers/slot-one:$peers/slot-two"|"$peers/slot-two:$peers/slot-one") ;;
	*) exit 1 ;;
esac
! slot_idle "$rules_slot" && ! slot_idle "$ptr_slot" || exit 1
slot_idle "$owner/slot-one" && slot_idle "$owner/slot-two" || exit 1
stop=$(ticks)
/etc/init.d/rpcd stop
until [ -z "$(pidof rpcd || :)" ] && ! same_proc "$daemon" "$daemon_start" &&
	chain_gone "$rules_chain" && chain_gone "$ptr_chain" && all_idle; do
	[ "$(( $(ticks) - stop ))" -lt 150 ]
	ucode -e 'sleep(20)'
done
stopped=$(ticks)
[ "$((stopped - launch))" -lt 200 ]
[ -f "$peers/silent" ] && same_proc "$sink_pid" "$sink_start" || exit 1
! (flock -n -x 9) 9</etc/config/firewall || exit 1
printf 'PASS installed guard released both peer chains and all slots %s cs after stock rpcd stop\n' "$((stopped - stop))"
wait "$rules_client" || :
rules_client=''
wait "$ptr_client" || :
ptr_client=''
flock -u 8
exec 8<&-
hold=0
rm "$peers/silent"
silent=0
/etc/init.d/rpcd start
sleep 2
fresh=$(login luci-app-fwlive)
[ "$fresh" != "$app" ]
requests "$fresh"
fetch rules 6 >"$work/recovered-rules"
fetch resolve 6 >"$work/recovered-ptr"
cmp "$work/rules" "$work/recovered-rules"
cmp "$work/resolve" "$work/recovered-ptr"
all_idle
echo 'PASS installed Rules and PTR recovered unchanged through a fresh authorized session'
