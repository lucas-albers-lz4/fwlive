#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Private fixture and stock ACL comparison. Disposable Q35 guest only.
set -eu
applied=0
concurrent=0
writers=0
case "$#:${1:-}:${2:-}" in
	1:--disposable-qemu:) ;;
	2:--disposable-qemu:--applied) applied=1 ;;
	2:--disposable-qemu:--concurrent) applied=1; concurrent=1 ;;
	2:--disposable-qemu:--writers) applied=1; writers=1 ;;
	*) exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw1505-rpc ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
umask 077
ucode -S -e '
	import { lstat } from "fs";
	const d = lstat("/tmp/fw1505-rpc");
	assert(d?.type == "directory" && d.uid == 0 && d.mode == 0700);
	let files = ["installed-fixture.uc", "installed-map.uc", "direct.uc", "wan-policy.uc", "lifecycle.uc", "state.uc", "lock.uc", "guest-rpc-overlay.sh"];
	if (ARGV[0] == "1") push(files, "guest-applied-worker.sh", "applied-reader", "applied-ns");
	for (let n in files) {
		const f = lstat("/tmp/fw1505-rpc/" + n);
		assert(f?.type == "file" && f.uid == 0 && f.nlink == 1 && !(f.mode & 0022));
	}
' "$applied"
if [ "$applied" = 1 ]; then [ -x applied-reader ] && [ -x applied-ns ] || exit 1; fi
target=/usr/libexec/rpcd/fwlive
helper=/usr/libexec/fwlive-logging.sh
acl=/usr/share/rpcd/acl.d/luci-app-fwlive.json
owner=/tmp/fw1505-rpc-owner
[ -f "$target" ] && [ ! -L "$target" ] && [ -x "$target" ] || exit 1
[ ! -e "$owner" ] && [ ! -L "$owner" ] || exit 1
[ "$(awk -v path="$target" '$5 == path { n++ } END { print n+0 }' /proc/self/mountinfo)" = 0 ]
apk --no-network --repositories-file /dev/null list --installed luci-app-fwlive | grep -q '^luci-app-fwlive-0[.]1[.]61-r2 '
printf '%s  %s\n' f4dbbfc52053581541eb068bf978e88e91ad7ea9c9816d0b2c7b1666407c1348 "$target" | sha256sum -c -
printf '%s  %s\n' d0c1bf47fc3a9867ed628a9be4a8cf6989fdc3f3bc2ab7a691d664bc3d482fa1 "$helper" | sha256sum -c -
printf '%s  %s\n' 6bfcb9ae2a9927969a11cd7fcf59e24ed92c44615d043cc61843402a7fd23d49 "$acl" | sha256sum -c -
pending_clean() {
	rpcd_pending=$(uci changes rpcd) || return 1
	firewall_pending=$(uci changes firewall) || return 1
	[ -z "$rpcd_pending" ] && [ -z "$firewall_pending" ]
}
pending_clean
for path in /tmp/.uci/firewall /var/run/uci/firewall; do
	[ ! -e "$path" ] && [ ! -L "$path" ] || exit 1
done
objects=$(ubus list)
printf '%s\n' "$objects" | grep -qx fwlive
if uci show rpcd | grep -q fw1505-fixture; then exit 1; fi
identity() {
	ucode -S -e '
		import { stat } from "fs";
		const s = stat(ARGV[0]); if (!s) exit(1);
		printf("%d:%d:%d", s.dev.major, s.dev.minor, s.inode);
	' "$1"
}
signatures() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
wait_owner() {
	for _ in 1 2 3 4 5; do
		if sig=$(signatures 2>/dev/null) && [ "$(printf '%s\n' "$sig" | wc -l)" = 6 ] &&
			status=$(ubus -t 1 call fwlive logging_status 2>/dev/null); then return 0; fi
		sleep 1
	done
	return 1
}
file_state() {
	for path in /etc/fwlive/wan-log-baseline-v2 /etc/fwlive/wan-log-baseline /var/run/fwlive/wan-log-generation; do
		if [ -L "$path" ]; then return 1; fi
		if [ -e "$path" ]; then
			[ -f "$path" ] || return 1
			sha256sum "$path"
		else
			printf 'absent %s\n' "$path"
		fi
	done
}
before=$(sha256sum "$target" "$helper" "$acl" /etc/config/rpcd /etc/config/firewall /etc/config/system /etc/config/network)
real_state=$(file_state)
wait_owner
original_signatures=$sig
original_status=$status
work=''
fixture=''
mount_id=''
owner_id=''
owner_created=0
mounted=0
rpcd_changed=0
ns_worker=''
ns_start=''
http_client=''
http_second=''
nft_baseline=0
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	failed=0
	if [ -n "$http_client" ] || [ -n "$http_second" ]; then
		[ -z "$fixture" ] || : >"$fixture/applied.resume"
		if [ -n "$http_client" ]; then wait "$http_client" 2>/dev/null || :; http_client=''; fi
		if [ -n "$http_second" ]; then wait "$http_second" 2>/dev/null || :; http_second=''; fi
	fi
	if [ -n "$ns_worker" ]; then
		if [ -n "$ns_start" ] &&
			[ "$(readlink "/proc/$ns_worker/exe" 2>/dev/null || :)" = /tmp/fw1505-rpc/applied-reader ] &&
			[ "$(awk '{print $22}' "/proc/$ns_worker/stat" 2>/dev/null || :)" = "$ns_start" ]; then
			kill "$ns_worker" 2>/dev/null || :
		fi
		wait "$ns_worker" 2>/dev/null || :
		ns_worker=''
	fi
	if [ "$(awk -v path="$target" '$5 == path { n++ } END { print n+0 }' /proc/self/mountinfo)" != 0 ]; then
		if [ -n "$mount_id" ] && [ "$(identity "$target" 2>/dev/null || :)" = "$mount_id" ]; then
			umount "$target" || failed=1
			mounted=1
		else
			echo 'Overlay identity changed; discard guest' >&2
			failed=1
		fi
	fi
	if [ "$rpcd_changed" = 1 ]; then
		uci revert rpcd || failed=1
		cp -p "$work/rpcd.original" /etc/config/rpcd || failed=1
	fi
	if [ "$mounted" = 1 ] || [ "$rpcd_changed" = 1 ]; then /etc/init.d/rpcd restart || failed=1; fi
	wait_owner || failed=1
	[ "$original_signatures" = "$sig" ] && [ "$original_status" = "$status" ] || failed=1
	[ "$before" = "$(sha256sum "$target" "$helper" "$acl" /etc/config/rpcd /etc/config/firewall /etc/config/system /etc/config/network)" ] || failed=1
	[ "$real_state" = "$(file_state)" ] || failed=1
	pending_clean || failed=1
	if [ "$nft_baseline" = 1 ]; then
		nft -s list ruleset > "$work/nft.after" || failed=1
		cmp "$work/nft.before" "$work/nft.after" || failed=1
	fi
	if [ "$applied" = 1 ] && [ -n "$fixture" ] && [ -e "$fixture/baseline" ]; then
		failed=1
	elif [ -n "$fixture" ] && [ -e "$fixture/baseline" ]; then
		ucode -S -- ./installed-fixture.uc "$fixture" restore ok >"$work/cleanup.restore" || failed=1
		[ ! -s "$work/cleanup.restore" ] && [ ! -e "$fixture/baseline" ] || failed=1
	fi
	if [ "$failed" = 0 ]; then
		[ -z "$fixture" ] || rm -rf "$fixture"
		[ -z "$work" ] || rm -rf "$work"
		if [ "$owner_created" = 1 ]; then
			if [ -n "$owner_id" ] && [ ! -L "$owner" ] && [ "$(identity "$owner" 2>/dev/null || :)" = "$owner_id" ]; then
				rm -f "$owner/original" "$owner/delegate" "$owner/wrapper" "$owner/fixture.path"
				rmdir "$owner" || failed=1
			else
				failed=1
			fi
		fi
	fi
	if [ "$failed" = 0 ]; then
		echo 'PASS stock executable, six signatures, status, config, ACL and real WAN state restored'
	else
		echo 'Cleanup failed; preserve evidence and discard guest' >&2
		result=1
	fi
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -m 700 "$owner"
owner_created=1
owner_id=$(identity "$owner")
work=$(mktemp -d /tmp/fw1505-rpc.XXXXXXXX)
if [ "$applied" = 1 ]; then nft -s list ruleset >"$work/nft.before"; nft_baseline=1; fi
cp -p /etc/config/rpcd "$work/rpcd.original"
fixture=$(mktemp -d /tmp/fw1505.XXXXXXXX)
mkdir "$fixture/config" "$fixture/overrides" "$fixture/delta" "$fixture/writer"
: >"$fixture/lock"
cat >"$fixture/config/firewall" <<'CONFIG'
config zone
	option name 'lan'
	list network 'lan'
config zone
	option name 'wan'
	list network 'wan'
	list network 'wan6'
	option log '002'
CONFIG
if [ "$applied" = 1 ]; then
	cat >>"$fixture/config/firewall" <<'APPLIED_CONFIG'
config defaults
	option input ACCEPT
	option output ACCEPT
	option forward REJECT
config forwarding
	option src lan
	option dest wan
config rule
	option name fwlive_applied_canary
	option src lan
	option dest wan
	option proto tcp
	option dest_port 65000
	option target ACCEPT
APPLIED_CONFIG
	printf '%s\n' "$fixture" >"$owner/fixture.path"
	./applied-reader >"$work/applied.stdout" 2>"$work/applied.stderr" &
	ns_worker=$!
	for _ in 1 2 3 4 5; do
		if [ "$(readlink "/proc/$ns_worker/exe" 2>/dev/null || :)" = /tmp/fw1505-rpc/applied-reader ]; then
			ns_start=$(awk '{print $22}' "/proc/$ns_worker/stat")
			break
		fi
		sleep 1
	done
	[ -n "$ns_start" ] || exit 1
	ready=0
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		if [ -f "$fixture/applied.ready" ]; then ready=1; break; fi
		kill -0 "$ns_worker" 2>/dev/null || break
		sleep 1
	done
	if [ "$ready" != 1 ]; then cat "$work/applied.stderr" >&2; exit 1; fi
	[ "$(readlink "/proc/$ns_worker/exe")" = /tmp/fw1505-rpc/applied-reader ] || exit 1
	[ "$(awk '{print $22}' "/proc/$ns_worker/stat")" = "$ns_start" ] || exit 1
	echo 'PASS private namespace initial off state and canary'
fi
cp "$target" "$owner/original"
printf '%s  %s\n' f4dbbfc52053581541eb068bf978e88e91ad7ea9c9816d0b2c7b1666407c1348 "$owner/original" | sha256sum -c -
awk '
	/^LIBEXEC_DIR=/ { print "LIBEXEC_DIR=/usr/libexec"; path++; next }
	$0 == "\tLC_ALL=C exec ucode -S \"$status_dir/fwlive-logging-status-worker.uc\"" {
		print "\tLC_ALL=C exec ucode -S /usr/libexec/fwlive-logging-status-worker.uc"; status++; next
	}
	{ print }
	END { if (path != 1 || status != 1) exit 1 }
' "$owner/original" >"$owner/delegate"
fixture_mode=ok
if [ "$applied" = 1 ]; then fixture_mode=applied; fi
if [ "$writers" = 1 ]; then fixture_mode=multi; fi
cat >"$owner/wrapper" <<EOF_WRAPPER
#!/bin/sh
case "\${1:-}:\${2:-}" in
	call:enable_wan_logging) exec /usr/bin/ucode -S -- /tmp/fw1505-rpc/installed-fixture.uc $fixture enable $fixture_mode ;;
	call:disable_wan_logging) exec /usr/bin/ucode -S -- /tmp/fw1505-rpc/installed-fixture.uc $fixture disable $fixture_mode ;;
esac
exec /tmp/fw1505-rpc-owner/delegate "\$@"
EOF_WRAPPER
chmod 700 "$owner/original" "$owner/delegate" "$owner/wrapper"
password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
for role in reader writer; do
	section=$(uci add rpcd login)
	rpcd_changed=1
	uci set "rpcd.$section.username=fw1505-fixture-$role"
	uci set "rpcd.$section.password=$hash"
	uci add_list "rpcd.$section.read=luci-app-fwlive"
	if [ "$role" = writer ]; then uci add_list "rpcd.$section.write=luci-app-fwlive"; fi
done
uci commit rpcd
mount_id=$(identity "$owner/wrapper")
mount -o bind "$owner/wrapper" "$target"
mounted=1
[ "$(identity "$target")" = "$mount_id" ]
/etc/init.d/rpcd restart
wait_owner
[ "$sig" = "$original_signatures" ] && [ "$status" = "$original_status" ] || exit 1
prepare_request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$1" "$2" "$3" "$4" >"$work/request"
}
fetch_timeout=5
if [ "$applied" = 1 ]; then fetch_timeout=20; fi
fetch() { uclient-fetch -T "$fetch_timeout" -q -O - --header='Content-Type: application/json' --post-file="$work/request" http://127.0.0.1/ubus; }
login() {
	prepare_request 00000000000000000000000000000000 session login "{\"username\":\"fw1505-fixture-$1\",\"password\":\"$password\"}"
	fetch
}
call() { prepare_request "$1" fwlive "$2" '{}'; fetch; }
call_file() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","%s",{}]}' "$1" "$2" >"$3"
	uclient-fetch -T "$fetch_timeout" -q -O - --header='Content-Type: application/json' --post-file="$3" http://127.0.0.1/ubus
}
private_mask() { /sbin/uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" -q get 'firewall.@zone[1].log'; }
reader_login=$(login reader)
writer_login=$(login writer)
reader_sid=$(printf '%s' "$reader_login" | jsonfilter -e '@.result[1].ubus_rpc_session')
writer_sid=$(printf '%s' "$writer_login" | jsonfilter -e '@.result[1].ubus_rpc_session')
[ "${#reader_sid}" = 32 ] && [ "${#writer_sid}" = 32 ] && [ "$reader_sid" != "$writer_sid" ] || exit 1
# Login ACL data is the effective session grant; neither role changes stock ACL files.
printf '%s\n' "$reader_login" | ucode -S -e '
	import { stdin } from "fs"; const r = json(stdin); const a = r?.result?.[1]?.acls?.ubus?.fwlive ?? [];
	assert(index(a, "logging_status") >= 0 && index(a, "enable_wan_logging") < 0 && index(a, "disable_wan_logging") < 0);
'
printf '%s\n' "$writer_login" | ucode -S -e '
	import { stdin } from "fs"; const r = json(stdin); const a = r?.result?.[1]?.acls?.ubus?.fwlive ?? [];
	assert(index(a, "logging_status") >= 0 && index(a, "enable_wan_logging") >= 0 && index(a, "disable_wan_logging") >= 0);
'
fixture_inventory() {
	find "$fixture" -print | LC_ALL=C sort
	find "$fixture" -type f -print | LC_ALL=C sort | while IFS= read -r path; do sha256sum "$path"; done
}
# Both roles retain the stock read permission, with the native status worker.
for sid in "$reader_sid" "$writer_sid"; do
	response=$(call "$sid" logging_status)
	printf '[%s,%s]' "$response" "$original_status" | ucode -S -e '
		import { stdin } from "fs"; const a = json(stdin);
		assert(a[0]?.result?.[0] === 0 && sprintf("%J", a[0].result[1]) == sprintf("%J", a[1]));
	'
done
fixture_before=$(fixture_inventory)
for method in enable_wan_logging disable_wan_logging; do
	call "$reader_sid" "$method" | ucode -S -e 'import { stdin } from "fs"; const r = json(stdin); assert(r?.error?.code === -32002);'
	[ "$fixture_before" = "$(fixture_inventory)" ]
	[ ! -e "$fixture/baseline" ] && [ ! -e "$fixture/generation" ] && [ ! -e "$fixture/reloads" ] || exit 1
	[ ! -s "$fixture/delta/firewall" ] && [ ! -s "$fixture/writer/firewall" ] || exit 1
done
echo 'PASS stock read-only session denied both WAN writes without fixture changes'
assert_write() {
	call "$writer_sid" "$1" | ucode -S -e '
		import { stdin } from "fs"; const r = json(stdin); const d = r?.result?.[1];
		assert(r?.result?.[0] === 0 && d?.ok === true && d?.changed === true && d?.wan_zone === "@zone[1]");
	'
}
if [ "$writers" = 1 ]; then
	# The first writer waits at the applied callback, after its commit and
	# lock release. The second writer uses a distinct HTTP request and reply.
	: >"$fixture/applied.hold-next"
	call_file "$writer_sid" enable_wan_logging "$work/writer-one.request" >"$work/writer-one.reply" &
	http_client=$!
	paused=0
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		if [ -f "$fixture/applied.in-validation" ]; then paused=1; break; fi
		kill -0 "$http_client" 2>/dev/null || break
		sleep 1
	done
	[ "$paused" = 1 ] || exit 1
	[ "$(private_mask)" = 3 ] && [ "$(cat "$fixture/generation")" = 1 ] && [ -s "$fixture/baseline" ] || exit 1
	( flock -n -x 7 ) 7<"$fixture/lock"
	call_file "$writer_sid" disable_wan_logging "$work/writer-two.request" >"$work/writer-two.reply" &
	http_second=$!
	queued=0
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		count=0
		for slot in "$fixture"/apply.??????; do
			[ -d "$slot" ] && [ ! -L "$slot" ] || continue
			count=$((count + 1))
		done
		if [ "$count" = 2 ] && [ "$(private_mask)" = 2 ] && [ "$(cat "$fixture/generation")" = 2 ]; then queued=1; break; fi
		kill -0 "$http_second" 2>/dev/null || break
		sleep 1
	done
	[ "$queued" = 1 ] && [ -s "$fixture/baseline" ] || exit 1
	: >"$fixture/applied.resume"
	first_rc=0; wait "$http_client" || first_rc=$?; http_client=''
	second_rc=0; wait "$http_second" || second_rc=$?; http_second=''
	[ "$first_rc" = 0 ] && [ "$second_rc" = 0 ] || exit 1
	ucode -S -e '
		import { readfile } from "fs";
		const first = json(readfile(ARGV[0])); const second = json(readfile(ARGV[1]));
		assert(first?.result?.[0] === 0 && first.result[1]?.ok === false && exists(first.result[1], "changed") && first.result[1].changed === null && first.result[1]?.error === "firewall_reload_failed");
		assert(second?.result?.[0] === 0 && second.result[1]?.ok === true && second.result[1]?.changed === true && second.result[1]?.wan_zone === "@zone[1]");
	' "$work/writer-one.reply" "$work/writer-two.reply"
	[ "$(private_mask)" = 2 ] && [ "$(cat "$fixture/generation")" = 2 ] && [ ! -e "$fixture/baseline" ] || exit 1
	[ ! -s "$fixture/delta/firewall" ] && [ ! -s "$fixture/writer/firewall" ] || exit 1
	grep -F 'tcp dport 65000' "$fixture/applied.lan" | grep -Fq 'comment "!fw4: fwlive_applied_canary"'
	[ "$(grep -Fc 'log prefix "reject wan forward: "' "$fixture/applied.wan" || :)" = 0 ] || exit 1
	grep -Fxq 'fail:apply:enable:mask=2:log=1' "$fixture/applied.events"
	grep -Fxq 'ok:apply:disable:mask=2:log=0' "$fixture/applied.events"
	for slot in "$fixture"/apply.??????; do [ ! -e "$slot" ] && [ ! -L "$slot" ] || exit 1; done
	echo 'PASS two HTTP writers received distinct replies; later Disable owned applied off state'
	assert_write enable_wan_logging
	[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 3 ] || exit 1
	ucode -S -- ./installed-fixture.uc "$fixture" restore multi >"$work/restore"
	[ ! -s "$work/restore" ] && [ "$(private_mask)" = 2 ] && [ ! -e "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 4 ] || exit 1
	[ ! -s "$fixture/delta/firewall" ] && [ ! -s "$fixture/writer/firewall" ] || exit 1
	grep -Fxq 'ok:apply:restore:mask=2:log=0' "$fixture/applied.events"
	cat "$fixture/applied.events" "$fixture/applied.evidence"
	: >"$fixture/applied.stop"
	ns_status=0; wait "$ns_worker" || ns_status=$?; ns_worker=''
	[ "$ns_status" = 0 ] || exit 1
	echo 'PASS two-writer recovery and private applied restore'
	exit 0
fi
if [ "$concurrent" = 1 ]; then
	# Pause one authorized HTTP Enable at its unlocked applied check.
	: >"$fixture/applied.hold-next"
	call "$writer_sid" enable_wan_logging >"$work/concurrent.reply" &
	http_client=$!
	paused=0
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		if [ -f "$fixture/applied.in-validation" ]; then paused=1; break; fi
		kill -0 "$http_client" 2>/dev/null || break
		sleep 1
	done
	[ "$paused" = 1 ] || exit 1
	[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 1 ] || exit 1
	# The reload callback must not hold the writer lock.
	( flock -n -x 7 ) 7<"$fixture/lock"
	cp "$fixture/config/firewall" "$work/committed.before"
	cp "$fixture/baseline" "$work/baseline.before"
	cp "$fixture/generation" "$work/generation.before"
	/sbin/uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" set 'firewall.@zone[0].input=REJECT'
	[ -s "$fixture/delta/firewall" ] || exit 1
	cp "$fixture/delta/firewall" "$work/pending.before"
	/sbin/uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" changes firewall >"$work/changes.before"
	[ -s "$work/changes.before" ] || exit 1
	: >"$fixture/applied.resume"
	http_status=0
	wait "$http_client" || http_status=$?
	http_client=''
	[ "$http_status" = 0 ] || exit 1
	ucode -S -e '
		import { readfile } from "fs"; const r = json(readfile(ARGV[0])); const d = r?.result?.[1];
		assert(r?.result?.[0] === 0 && d?.ok === true && d?.changed === true && d?.wan_zone === "@zone[1]");
	' "$work/concurrent.reply"
	cmp "$work/committed.before" "$fixture/config/firewall"
	cmp "$work/baseline.before" "$fixture/baseline"
	cmp "$work/generation.before" "$fixture/generation"
	cmp "$work/pending.before" "$fixture/delta/firewall"
	/sbin/uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" changes firewall >"$work/changes.after"
	cmp "$work/changes.before" "$work/changes.after"
	[ ! -s "$fixture/writer/firewall" ] || exit 1
	grep -F 'tcp dport 65000' "$fixture/applied.lan" | grep -Fq 'comment "!fw4: fwlive_applied_canary"'
	[ "$(grep -Fc 'log prefix "reject wan forward: "' "$fixture/applied.wan")" = 1 ] || exit 1
	grep -Fxq 'ok:apply:enable:mask=3:log=1' "$fixture/applied.events"
	/sbin/uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" revert 'firewall.@zone[0].input'
	[ ! -s "$fixture/delta/firewall" ] || exit 1
	echo 'PASS authorized Enable applied while private operator delta and generation were preserved'
else
	assert_write enable_wan_logging
fi
[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 1 ] || exit 1
assert_write disable_wan_logging
[ "$(private_mask)" = 2 ] && [ ! -e "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 2 ] || exit 1
assert_write enable_wan_logging
[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 3 ] || exit 1
echo 'PASS stock writer session enables, disables and enables private native fixture'
if [ "$applied" = 1 ]; then
	# A valid private nft state with the named canary removed must not yield
	# a successful no-op Enable. This does not submit malformed fw4 input.
	printf 'remove-canary\n' >"$fixture/applied.control.new"
	mv "$fixture/applied.control.new" "$fixture/applied.control"
	control_ready=0
	for _ in 1 2 3 4 5; do
		if [ -f "$fixture/applied.control.response" ]; then control_ready=1; break; fi
		sleep 1
	done
	[ "$control_ready" = 1 ] && [ "$(cat "$fixture/applied.control.response")" = removed-canary ] || exit 1
	rm "$fixture/applied.control.response"
	call "$writer_sid" enable_wan_logging | ucode -S -e '
		import { stdin } from "fs"; const r = json(stdin); const d = r?.result?.[1];
		assert(r?.result?.[0] === 0 && d?.ok === false && d?.changed === false && d?.error === "firewall_reload_failed");
	'
	[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 4 ] || exit 1
	echo 'PASS no-op Enable reports failure when private applied canary is absent'
	assert_write disable_wan_logging
	[ "$(private_mask)" = 2 ] && [ ! -e "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 5 ] || exit 1
	assert_write enable_wan_logging
	[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 6 ] || exit 1
fi
ucode -S -- ./installed-fixture.uc "$fixture" restore "$fixture_mode" >"$work/restore"
[ ! -s "$work/restore" ] && [ "$(private_mask)" = 2 ] && [ ! -e "$fixture/baseline" ] || exit 1
if [ "$applied" = 1 ]; then
	[ "$(cat "$fixture/generation")" = 7 ] && [ "$(wc -l <"$fixture/reloads")" = 6 ] || exit 1
else
	[ "$(cat "$fixture/generation")" = 4 ] && [ "$(wc -l <"$fixture/reloads")" = 4 ] || exit 1
fi
[ ! -s "$fixture/delta/firewall" ] && [ ! -s "$fixture/writer/firewall" ] || exit 1

echo 'PASS same fixture writer restores baseline for removal simulation'

if [ "$applied" = 1 ]; then
	[ "$(grep -c '^ok:apply:enable:mask=3:log=1$' "$fixture/applied.events")" = 3 ]
	[ "$(grep -c '^ok:apply:disable:mask=2:log=0$' "$fixture/applied.events")" = 2 ]
	[ "$(grep -c '^fail:verify:enable:mask=3:log=1$' "$fixture/applied.events")" = 1 ]
	[ "$(grep -c '^control:removed-canary$' "$fixture/applied.events")" = 1 ]
	[ "$(grep -c '^ok:apply:restore:mask=2:log=0$' "$fixture/applied.events")" = 1 ]
	cat "$fixture/applied.events"
	cat "$fixture/applied.evidence"
	: >"$fixture/applied.stop"
	ns_status=0
	wait "$ns_worker" || ns_status=$?
	ns_worker=''
	[ "$ns_status" = 0 ] || exit 1
	echo 'PASS applied canary and WAN rules in private namespace across HTTP and restore'
fi
