#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Runs inside private mount, network and PID namespaces in the disposable guest.
set -eu
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$(readlink /proc/self/ns/net)" != "$(readlink /proc/1/ns/net)" ]
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
fixture=$(cat /tmp/fw1505-rpc-owner/fixture.path)
ucode -S -e '
	import { lstat } from "fs";
	assert(match(ARGV[0], /^\/tmp\/fw1505\.[a-zA-Z0-9]{8}$/));
	const d = lstat(ARGV[0]);
	assert(d?.type == "directory" && d.uid == 0 && d.mode == 0700);
' "$fixture"
[ -f "$fixture/config/firewall" ] && [ ! -L "$fixture/config/firewall" ] || exit 1
[ ! -e "$fixture/run" ] && [ ! -L "$fixture/run" ] || exit 1
mkdir -m 700 "$fixture/run"
mount -o bind "$fixture/run" /var/run
nft list ruleset >"$fixture/applied.initial"
[ ! -s "$fixture/applied.initial" ]
mounted=0
cleanup() {
	result=$?
	trap - EXIT
	if [ "$mounted" = 1 ]; then umount /etc/config/firewall || result=1; fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mount_fixture() {
	[ "$mounted" = 0 ]
	mount -o bind "$fixture/config/firewall" /etc/config/firewall
	mounted=1
}
release_fixture() {
	umount /etc/config/firewall
	mounted=0
}
verify_rules() {
	expected=$1
	nft list chain inet fw4 forward_lan >"$fixture/applied.lan" || return 1
	nft list chain inet fw4 forward_wan >"$fixture/applied.wan" || return 1
	grep -F 'tcp dport 65000' "$fixture/applied.lan" |
		grep -Fq 'comment "!fw4: fwlive_applied_canary"' || return 1
	awk -v n="$expected" 'index($0, "log prefix \"reject wan forward: \"") { count++ } END { exit (count+0 != n) }' "$fixture/applied.wan"
}
# Establish and attest the initial off state in this private network namespace.
mount_fixture
fw4 check >"$fixture/applied.check" 2>&1
fw4 start >"$fixture/applied.fw4" 2>&1
verify_rules 0
release_fixture
printf 'baseline:off\n' >"$fixture/applied.events"
: >"$fixture/applied.ready"
while [ ! -e "$fixture/applied.stop" ]; do
	if [ -f "$fixture/applied.control" ]; then
		[ "$(cat "$fixture/applied.control")" = remove-canary ] || exit 1
		rm "$fixture/applied.control"
		handles=$(nft -a list chain inet fw4 forward_lan | sed -n '/comment "!fw4: fwlive_applied_canary"/s/.* # handle \([0-9][0-9]*\)$/\1/p')
		# Exactly one handle, generated locally by nft; no arbitrary command.
		case "$handles" in *[!0-9]*|'') exit 1 ;; esac
		nft delete rule inet fw4 forward_lan handle "$handles"
		nft list chain inet fw4 forward_lan >"$fixture/applied.control.rules" || exit 1
		if grep -Fq 'comment "!fw4: fwlive_applied_canary"' "$fixture/applied.control.rules"; then exit 1; fi
		printf 'removed-canary\n' >"$fixture/applied.control.response.new"
		mv "$fixture/applied.control.response.new" "$fixture/applied.control.response"
		printf 'control:removed-canary\n' >>"$fixture/applied.events"
		continue
	fi
	request_file=''
	response_file=''
	if [ -f "$fixture/apply.request" ]; then
		request_file=$fixture/apply.request
		response_file=$fixture/apply.response
	else
		for slot in "$fixture"/apply.??????; do
			[ -d "$slot" ] && [ ! -L "$slot" ] || continue
			[ -f "$slot/request" ] && [ ! -L "$slot/request" ] || continue
			request_file=$slot/request
			response_file=$slot/response
			break
		done
	fi
	if [ -z "$request_file" ]; then ucode -e 'sleep(50)'; continue; fi
	request=$(cat "$request_file")
	rm "$request_file"
	# The single-flight overlap test pauses this one request after the
	# writer has committed and released its lock, before fw4 validation.
	if [ "$request" = apply:enable ] && [ -f "$fixture/applied.hold-next" ]; then
		rm "$fixture/applied.hold-next"
		: >"$fixture/applied.in-validation"
		resumed=0
		attempt=0
		while [ "$attempt" -lt 200 ]; do
			if [ -f "$fixture/applied.resume" ]; then resumed=1; break; fi
			ucode -e 'sleep(50)'
			attempt=$((attempt + 1))
		done
		[ "$resumed" = 1 ] || exit 1
		rm "$fixture/applied.resume"
	fi
	case "$request" in
		apply:enable|verify:enable) expected=1; mask=3 ;;
		apply:disable|verify:disable|apply:restore|verify:restore) expected=0; mask=2 ;;
		*) exit 1 ;;
	esac
	result=fail
	actual=$(/sbin/uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" -q get 'firewall.@zone[1].log' || :)
	if [ "$actual" = "$mask" ]; then
		case "$request" in
			apply:*)
				mount_fixture
				check=0; fw4 check >"$fixture/applied.check" 2>&1 || check=$?
				if [ "$check" = 0 ]; then fw4 reload >"$fixture/applied.fw4" 2>&1 || check=$?; fi
				release_fixture
				if [ "$check" = 0 ] && verify_rules "$expected"; then result=ok; fi ;;
			verify:*) if verify_rules "$expected"; then result=ok; fi ;;
		esac
	fi
	if [ "$result" = ok ]; then
		{
			printf '\n%s\n' "$request"
			cat "$fixture/applied.lan" "$fixture/applied.wan"
		} >>"$fixture/applied.evidence"
	fi
	printf '%s:%s:mask=%s:log=%s\n' "$result" "$request" "$actual" "$expected" >>"$fixture/applied.events"
	printf '%s:%s\n' "$result" "$request" >"$response_file.new"
	mv "$response_file.new" "$response_file"
done
