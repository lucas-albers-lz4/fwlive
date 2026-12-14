#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Run only with the known private APK on a networkless Q35 overlay.
set -eu
expiry_status=0
restart_guard=''
case "$#:${1:-}:${2:-}" in
	1:--disposable-qemu:) ;;
	3:--disposable-qemu:--restart)
		restart_guard=$3
		[ -f "$restart_guard" ] && [ ! -L "$restart_guard" ] && [ -x "$restart_guard" ] || exit 2
		;;
	2:--disposable-qemu:--rules-expiry-status) expiry_status=1 ;;
	*) exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /tmp/fw1504 ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$(uname -m)" = x86_64 ]
ucode -S -e 'const d = require("fs").lstat("."); assert(d?.type == "directory" && d.uid == 0 && d.mode == 448);'
companion=/usr/libexec/fwlive-poll-lab/fwlive.sh
acl=/usr/share/rpcd/acl.d/luci-app-fwlive.json
guard=/usr/libexec/rpcd/fwlive
mount_count() { awk -v p="$1" '$5 == p { n++ } END { print n+0 }' /proc/self/mountinfo; }
[ "$(mount_count "$companion")" = 0 ] && [ "$(mount_count "$guard")" = 0 ] || exit 1
printf '%s  %s\n' \
	279bd4dac69befab6b19d2dcd715cd5a6b989af0383c7ab1c1eb293d4148b592 "$companion" \
	e3aca7356bfe67e1caf4234d873c5abf312a9cd9d95fd44bf1fe667e4475e2fe "$guard" | sha256sum -c -
for path in silent omit-nft slot-one slot-two companion.sh failure-bin rules-expiry-status; do
	[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
for package in firewall rpcd; do
	changes=$(uci changes "$package")
	[ -z "$changes" ]
done

umask 077
work=$(mktemp -d /tmp/fwlive-methods.XXXXXX)
cp -p /etc/config/rpcd "$work/original"
configuration() { sha256sum "$companion" "$guard" "$acl" /etc/config/rpcd /etc/config/firewall; }
signatures() {
	local listing
	listing=$(ubus -v list fwlive) || return 1
	printf '%s\n' "$listing" | sed -n '/^[[:space:]]/p'
}
state() { awk '{printf "%d", $1*100}' /proc/uptime; }
identity() {
	ucode -S -e '''
		import { stat } from "fs";
		const info = stat(ARGV[0]);
		assert(info?.type == "file");
		printf("%d:%d:%d", info.dev.major, info.dev.minor, info.inode);
	''' "$1"
}
proc_fields() {
	local entry
	entry=$(cat "/proc/$1/stat" 2>/dev/null) || return 1
	printf '%s\n' "${entry##*) }"
}
proc_start() { proc_fields "$1" | awk 'NF >= 20 { print $20 }'; }
proc_parent() { proc_fields "$1" | awk 'NF >= 20 { print $2 }'; }
same_proc() { [ -n "$2" ] && [ "$(proc_start "$1")" = "$2" ]; }
slot_free() { (flock -n 9) 9<"$1"; }
slots_free() { slot_free slot-one && slot_free slot-two; }

before=$(configuration)
before_methods=$(signatures)
[ "$(printf '%s\n' "$before_methods" | wc -l)" = 6 ]
before_status=$(ubus -t 2 call fwlive logging_status)
mount_id=''
guard_mount_id=''
lock_held=0
silent_owned=0
nft_owned=0
expiry_owned=0
proc_sink=''
sink_start=''
rules_client=''
resolve_client=''
release_bind() {
	local count
	count=$(mount_count "$1") || return 1
	case "$count" in
		0) return 0 ;;
		1) [ "$(identity "$1")" = "$2" ] && umount "$1" ;;
		*) return 1 ;;
	esac
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	if [ "$lock_held" = 1 ]; then flock -u 8 || result=1; exec 8<&-; fi
	if [ "$silent_owned" = 1 ]; then rm silent || result=1; fi
	if [ "$nft_owned" = 1 ]; then rm omit-nft || result=1; fi
	if [ "$expiry_owned" = 1 ]; then rm rules-expiry-status || result=1; fi
	if [ -n "$rules_client" ]; then wait "$rules_client" || :; fi
	if [ -n "$resolve_client" ]; then wait "$resolve_client" || :; fi
	if [ -n "$proc_sink" ] && same_proc "$proc_sink" "$sink_start"; then
		if [ "$(readlink "/proc/$proc_sink/exe")" = /tmp/fw1504/fixture ]; then
			kill -TERM "$proc_sink" || result=1
			wait "$proc_sink" || :
		else
			result=1
		fi
	fi
	if [ -n "$guard_mount_id" ]; then
		if pidof rpcd >/dev/null; then /etc/init.d/rpcd stop || result=1; fi
		if [ -z "$(pidof rpcd || :)" ]; then
			release_bind "$guard" "$guard_mount_id" || result=1
		else
			result=1
		fi
	fi
	if [ -n "$mount_id" ]; then release_bind "$companion" "$mount_id" || result=1; fi
	uci revert rpcd || result=1
	cp -p "$work/original" /etc/config/rpcd || result=1
	if pidof rpcd >/dev/null; then
		/etc/init.d/rpcd restart || result=1
	else
		/etc/init.d/rpcd start || result=1
	fi
	sleep 2
	[ "$(configuration)" = "$before" ] && [ "$(signatures)" = "$before_methods" ] || result=1
	[ "$(ubus -t 2 call fwlive logging_status)" = "$before_status" ] || result=1
	if [ "$result" = 0 ]; then
		rm -r "$work"
		echo 'PASS original installed companion, six signatures, status, ACL and configuration restored'
	else
		printf 'Fixture failed; discard the guest. Private evidence retained at %s\n' "$work" >&2
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

password=$(cat /proc/sys/kernel/random/uuid)
password_hash=$(uhttpd -m "$password")
case "$password_hash" in '$'*) ;; *) exit 1 ;; esac
user="fw1500-${password%%-*}"
for role in luci-app-fwlive luci-mod-status-logs; do
	section=$(uci add rpcd login)
	uci set "rpcd.$section.username=$user-$role"
	uci set "rpcd.$section.password=$password_hash"
	uci add_list "rpcd.$section.read=luci-base"
	uci add_list "rpcd.$section.read=$role"
done
uci commit rpcd
/etc/init.d/rpcd restart
sleep 2

request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}\n' "$2" "$3" "$4" "$5" >"$work/$1"
}
fetch() {
	uclient-fetch -T "$2" -q -O - --header='Content-Type: application/json' \
		--post-file="$work/$1" http://127.0.0.1/ubus
}
login() {
	request login 00000000000000000000000000000000 session login "{\"username\":\"$user-$1\",\"password\":\"$password\"}"
	local sid
	sid=$(fetch login 3 | jsonfilter -e '@.result[1].ubus_rpc_session')
	case "$sid" in ''|*[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
	[ "${#sid}" = 32 ] || return 1
	printf '%s\n' "$sid"
}
known='{"addresses":["127.0.0.1","127.0.0.1","::1"]}'
slow='{"addresses":["192.0.2.1","192.0.2.2","192.0.2.3","192.0.2.4","192.0.2.5","192.0.2.6"]}'
record_rules_wire() {
	ucode -S -e '''
		import { readfile } from "fs";
		printf("%s %s\n", ARGV[0], b64enc(readfile(ARGV[1])));
	''' "$1" "$2"
}
known_requests() {
	request rules "$1" fwlive rules '{}'
	request resolve "$1" fwlive resolve "$known"
}
initial_sid=$(login luci-app-fwlive)
known_requests "$initial_sid"
fetch rules 6 >"$work/stock-rules"
fetch resolve 6 >"$work/stock-resolve"

mkdir -m 700 failure-bin
printf '%s\n' '#!/bin/sh' 'exit 1' >failure-bin/nft
chmod 700 failure-bin/nft
( set -C; : >slot-one; : >slot-two )
first_slot_id=$(identity slot-one)
second_slot_id=$(identity slot-two)
check_slot_ids() {
	[ "$(identity slot-one)" = "$first_slot_id" ] && [ "$(identity slot-two)" = "$second_slot_id" ]
}
sh stage.sh "$companion"
mount_id=$(identity companion.sh)
mount -o bind companion.sh "$companion"
[ "$(mount_count "$companion")" = 1 ] && [ "$(identity "$companion")" = "$mount_id" ] || exit 1
if [ -n "$restart_guard" ]; then
	guard_mount_id=$(identity "$restart_guard")
	mount -o bind "$restart_guard" "$guard"
	[ "$(mount_count "$guard")" = 1 ] && [ "$(identity "$guard")" = "$guard_mount_id" ] || exit 1
fi
[ "$(signatures)" = "$before_methods" ] && [ "$(ubus -t 2 call fwlive logging_status)" = "$before_status" ] || exit 1
slots_free
sid=$(login luci-app-fwlive)
known_requests "$sid"
deny_sid=$(login luci-mod-status-logs)
for method in rules resolve; do
	request denied "$deny_sid" fwlive "$method" '{}'
	[ "$(fetch denied 3 | jsonfilter -e '@.error.code')" = -32002 ]
done
echo 'PASS stock log-only role denied both original RPC methods'
if [ "$expiry_status" = 1 ]; then
	( set -C; : >rules-expiry-status )
	expiry_owned=1
	sha256sum /www/luci-static/resources/rpc.js
fi
fetch rules 6 >"$work/local-rules"
fetch resolve 6 >"$work/local-resolve"
ucode -S -e '
	import { readfile } from "fs";
	function reply(path) {
		const r = json(readfile(path)).result;
		assert(r[0] === 0 && !r[1].error, path + ": " + (r[1]?.error ?? r[0]));
		return r[1];
	}
	function canonical(x) {
		if (type(x) != "object") return x;
		let out = {};
		for (let k in sort(keys(x))) out[k] = canonical(x[k]);
		return out;
	}
	for (let method in ["rules", "resolve"]) {
		const stock = reply(ARGV[0] + "/stock-" + method);
		const lab = reply(ARGV[0] + "/local-" + method);
		if (method == "rules") assert(lab.backend == "nft" && length(keys(lab.rules)) > 0);
		else {
			assert(length(keys(lab.names)) == 2);
			for (let key in ["127.0.0.1", "::1"]) assert(match(lab.names[key], /^localhost([.]lan)?$/));
		}
		assert(sprintf("%J", canonical(stock)) == sprintf("%J", canonical(lab)), "stock parity " + method);
	}
' "$work"
echo 'PASS complete installed rules and deduplicated loopback PTR match stock semantics'
if [ "$expiry_status" = 1 ]; then record_rules_wire RULES_SUCCESS_B64 "$work/local-rules"; fi

( set -C; : >omit-nft )
nft_owned=1
fetch rules 6 >"$work/partial"
rm omit-nft
nft_owned=0
ucode -S -e '
	import { readfile } from "fs";
	const base = json(readfile(ARGV[0] + "/local-rules")).result[1];
	const partial = json(readfile(ARGV[0] + "/partial")).result[1];
	assert(partial.backend == "unknown" && partial.error == "no_backend" && partial.truncated === false);
	assert(length(keys(partial.rules)) > 0 && length(keys(partial.targets)) > 0);
	for (let field in ["rules", "targets", "target_folds"])
		for (let key in keys(partial[field])) assert(partial[field][key] == base[field][key]);
' "$work"
echo 'PASS completed nft failure retains UCI labels and targets'
if [ "$expiry_status" = 1 ]; then record_rules_wire RULES_PARTIAL_B64 "$work/partial"; fi

pin_reader() {
	local name="$1" pid inner owner
	for pid in $(pidof "$name" || :); do
		[ "$(readlink "/proc/$pid/exe" 2>/dev/null)" = "/tmp/fw1504/$name" ] || continue
		owner=$(proc_parent "$pid")
		[ "$(proc_parent "$owner")" = "$daemon" ] || continue
		tr '\000' '\n' <"/proc/$owner/cmdline" | grep -Fqx "$companion" || continue
		for inner in $(pidof ucode || :); do
			[ "$(proc_parent "$inner")" = "$pid" ] || continue
			[ "$(awk '/^NSpid:/{print $NF}' "/proc/$inner/status")" = 1 ] || continue
			printf '%s %s %s %s %s %s %s\n' "$pid" "$(proc_start "$pid")" "$inner" \
				"$(proc_start "$inner")" "$(readlink "/proc/$inner/ns/pid")" "$owner" "$(proc_start "$owner")"
			return 0
		done
	done
	return 1
}
chain_alive() {
	# The record contains pinned reader, namespace init and owner identities.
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
assert_error() {
	ucode -S -e '
		import { stdin } from "fs";
		const r = json(stdin).result;
		assert(r?.[0] == 0 && r[1].error == ARGV[0]);
		if (ARGV[0] == "rules_unavailable") {
			assert(r[1].backend == "unknown" && r[1].truncated === false);
			for (let k in ["rules", "targets", "target_folds"]) assert(type(r[1][k]) == "object" && !length(keys(r[1][k])));
		} else assert(type(r[1].names) == "object" && !length(keys(r[1].names)));
	' "$1"
}

daemon=$(pidof rpcd)
daemon_start=$(proc_start "$daemon")
[ -n "$daemon_start" ]
./fixture sink >"$work/queries" &
proc_sink=$!
sink_start=$(proc_start "$proc_sink")
[ -n "$sink_start" ]
( set -C; : >silent )
silent_owned=1
exec 8</etc/config/firewall
flock -n -x 8
lock_held=1
request slow "$sid" fwlive resolve "$slow"
start=$(state)
fetch rules 8 8<&- >"$work/held-rules" &
rules_client=$!
fetch slow 1 8<&- >"$work/early-resolve" 2>"$work/early-error" &
resolve_client=$!
until rule_chain=$(pin_reader reader-rules) && ptr_chain=$(pin_reader reader-resolve) && [ -s "$work/queries" ]; do
	[ "$(( $(state) - start ))" -lt 100 ]
	ucode -e 'sleep(10)'
done
chain_alive "$rule_chain"
chain_alive "$ptr_chain"
if slot_free slot-one || slot_free slot-two; then exit 1; fi
rule_pid=${rule_chain%% *}
ptr_pid=${ptr_chain%% *}
rule_slot=$(readlink "/proc/$rule_pid/fd/6")
ptr_slot=$(readlink "/proc/$ptr_pid/fd/6")
case "$rule_slot:$ptr_slot" in
	/tmp/fw1504/slot-one:/tmp/fw1504/slot-two|/tmp/fw1504/slot-two:/tmp/fw1504/slot-one) ;;
	*) exit 1 ;;
esac
check_slot_ids
held_init=$(printf '%s\n' "$rule_chain" | awk '{print $3}')
uci_waiting() {
	local pid
	for pid in $(pidof uci || :); do
		if [ "$(proc_parent "$pid")" = "$held_init" ]; then return 0; fi
	done
	return 1
}
uci_waiting
fetch rules 2 | assert_error rules_unavailable
if wait "$resolve_client"; then exit 1; fi
resolve_client=''
early_done=$(state)
[ "$((early_done - start))" -ge 90 ] && [ "$((early_done - start))" -lt 160 ] || exit 1
[ ! -s "$work/early-resolve" ]
chain_alive "$ptr_chain"
chain_alive "$rule_chain"
if slot_free slot-one || slot_free slot-two; then exit 1; fi
printf 'PASS HTTP timeout at %s cs retained both isolated workers and occupied slots\n' "$((early_done - start))"

until chain_gone "$ptr_chain"; do
	[ "$(( $(state) - start ))" -lt 360 ]
	ucode -e 'sleep(20)'
done
ptr_gone=$(state)
chain_alive "$rule_chain"
slot_free "$ptr_slot"
! slot_free "$rule_slot" || exit 1
check_slot_ids
query_count=$(wc -l <"$work/queries")
second_start=$(state)
fetch slow 6 >"$work/full-timeout" &
resolve_client=$!
until second_chain=$(pin_reader reader-resolve) && [ "$(wc -l <"$work/queries")" -gt "$query_count" ]; do
	[ "$(( $(state) - second_start ))" -lt 100 ]
	ucode -e 'sleep(20)'
done
[ "$second_chain" != "$ptr_chain" ]
chain_alive "$second_chain"
[ "$(readlink "/proc/${second_chain%% *}/fd/6")" = "$ptr_slot" ]
! slot_free "$ptr_slot" || exit 1
wait "$rules_client"
rules_client=''
if [ "$expiry_status" = 1 ]; then
	ucode -S -e '''
		import { stdin } from "fs";
		const wire = json(stdin);
		assert(wire?.jsonrpc == "2.0" && wire.id == 1);
		printf("RULES_EXPIRY_HTTP %J\n", wire);
	''' <"$work/held-rules"
else
	assert_error rules_unavailable <"$work/held-rules"
fi
until chain_gone "$rule_chain" && slot_free "$rule_slot"; do
	[ "$(( $(state) - start ))" -lt 560 ]
	ucode -e 'sleep(20)'
done
rules_gone=$(state)
chain_alive "$second_chain"
! slot_free "$ptr_slot" || exit 1
wait "$resolve_client"
resolve_client=''
assert_error resolve_unavailable <"$work/full-timeout"
until chain_gone "$second_chain" && slot_free "$ptr_slot"; do
	[ "$(( $(state) - second_start ))" -lt 360 ]
	ucode -e 'sleep(20)'
done
second_gone=$(state)
slots_free
check_slot_ids
[ "$((ptr_gone - start))" -ge 280 ] && [ "$((rules_gone - start))" -ge 480 ] || exit 1
[ "$((second_gone - second_start))" -ge 280 ]
printf 'PASS resolver released its slot in %s cs, rules in %s cs, and second resolver in %s cs with timed typed reply\n' \
	"$((ptr_gone - start))" "$((rules_gone - start))" "$((second_gone - second_start))"
flock -u 8
exec 8<&-
lock_held=0
rm silent
silent_owned=0
same_proc "$daemon" "$daemon_start"
fetch rules 6 >"$work/recovered-rules"
fetch resolve 6 >"$work/recovered-resolve"
cmp "$work/local-rules" "$work/recovered-rules"
cmp "$work/local-resolve" "$work/recovered-resolve"
same_proc "$daemon" "$daemon_start"
slots_free
echo 'PASS same-session, same-rpcd rules and loopback PTR recovery'

assert_interrupted() {
	if wait "$1" && [ -s "$2" ]; then
		ucode -S -e '
			import { stdin } from "fs";
			const reply = json(stdin);
			assert(reply?.error || reply?.result?.[0] !== 0);
		' <"$2"
	fi
}

if [ -n "$restart_guard" ]; then
	query_count=$(wc -l <"$work/queries")
	( set -C; : >silent )
	silent_owned=1
	exec 8</etc/config/firewall
	flock -n -x 8
	lock_held=1
	restart_start=$(state)
	fetch rules 8 8<&- >"$work/restart-rules" 2>/dev/null &
	rules_client=$!
	fetch slow 6 8<&- >"$work/restart-resolve" 2>/dev/null &
	resolve_client=$!
	until rule_chain=$(pin_reader reader-rules) && ptr_chain=$(pin_reader reader-resolve) &&
		[ "$(wc -l <"$work/queries")" -gt "$query_count" ]; do
		[ "$(( $(state) - restart_start ))" -lt 100 ]
		ucode -e 'sleep(10)'
	done
	held_init=$(printf '%s\n' "$rule_chain" | awk '{print $3}')
	uci_waiting
	rule_slot=$(readlink "/proc/${rule_chain%% *}/fd/6")
	ptr_slot=$(readlink "/proc/${ptr_chain%% *}/fd/6")
	case "$rule_slot:$ptr_slot" in
		/tmp/fw1504/slot-one:/tmp/fw1504/slot-two|/tmp/fw1504/slot-two:/tmp/fw1504/slot-one) ;;
		*) exit 1 ;;
	esac
	chain_alive "$rule_chain"
	chain_alive "$ptr_chain"
	! slot_free "$rule_slot" && ! slot_free "$ptr_slot" || exit 1
	check_slot_ids
	same_proc "$daemon" "$daemon_start"
	printf 'PASS pinned rules and PTR owners, readers and namespaces before stock rpcd stop\n'
	stop_at=$(state)
	/etc/init.d/rpcd stop
	until [ -z "$(pidof rpcd || :)" ] && ! same_proc "$daemon" "$daemon_start" &&
		chain_gone "$rule_chain" && chain_gone "$ptr_chain" && slots_free; do
		[ "$(( $(state) - stop_at ))" -lt 150 ]
		ucode -e 'sleep(20)'
	done
	stopped_at=$(state)
	[ "$((stopped_at - restart_start))" -lt 200 ]
	check_slot_ids
	[ -f silent ] && same_proc "$proc_sink" "$sink_start" || exit 1
	! (flock -n -x 9) 9</etc/config/firewall || exit 1
	printf 'PASS stock stop removed both guarded chains and namespaces and released their original slots in %s cs (%s cs from launch)\n' \
		"$((stopped_at - stop_at))" "$((stopped_at - restart_start))"
	assert_interrupted "$rules_client" "$work/restart-rules"
	rules_client=''
	assert_interrupted "$resolve_client" "$work/restart-resolve"
	resolve_client=''
	flock -u 8
	exec 8<&-
	lock_held=0
	rm silent
	silent_owned=0
	/etc/init.d/rpcd start
	sleep 2
	[ "$(signatures)" = "$before_methods" ] && [ "$(ubus -t 2 call fwlive logging_status)" = "$before_status" ] || exit 1
	new_daemon=$(pidof rpcd)
	new_start=$(proc_start "$new_daemon")
	[ -n "$new_start" ] && ! same_proc "$daemon" "$daemon_start" || exit 1
	new_sid=$(login luci-app-fwlive)
	[ "$new_sid" != "$sid" ]
	known_requests "$new_sid"
	fetch rules 6 >"$work/restarted-rules"
	fetch resolve 6 >"$work/restarted-resolve"
	cmp "$work/local-rules" "$work/restarted-rules"
	cmp "$work/local-resolve" "$work/restarted-resolve"
	same_proc "$new_daemon" "$new_start"
	slots_free
	check_slot_ids
	echo 'PASS both original methods recovered through a fresh app session after stock rpcd restart'
fi
