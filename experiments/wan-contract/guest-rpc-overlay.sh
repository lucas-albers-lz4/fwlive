#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Private fixture and stock ACL comparison. Disposable Q35 guest only.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw1505-rpc ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
umask 077
ucode -S -e '
	import { lstat } from "fs";
	const d = lstat("/tmp/fw1505-rpc");
	assert(d?.type == "directory" && d.uid == 0 && d.mode == 0700);
	for (let n in ["installed-fixture.uc", "installed-map.uc", "direct.uc", "lifecycle.uc", "state.uc", "lock.uc", "guest-rpc-overlay.sh"]) {
		const f = lstat("/tmp/fw1505-rpc/" + n);
		assert(f?.type == "file" && f.uid == 0 && f.nlink == 1 && !(f.mode & 0022));
	}
'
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
rpcd_pending=$(uci changes rpcd)
firewall_pending=$(uci changes firewall)
[ -z "$rpcd_pending" ]
[ -z "$firewall_pending" ]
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
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	failed=0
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
	rpcd_pending=$(uci changes rpcd)
firewall_pending=$(uci changes firewall)
[ -z "$rpcd_pending" ]
[ -z "$firewall_pending" ] || failed=1
	if [ -n "$fixture" ] && [ -e "$fixture/baseline" ]; then
		ucode -S -- ./installed-fixture.uc "$fixture" restore ok >"$work/cleanup.restore" || failed=1
		[ ! -s "$work/cleanup.restore" ] && [ ! -e "$fixture/baseline" ] || failed=1
	fi
	if [ "$failed" = 0 ]; then
		[ -z "$fixture" ] || rm -rf "$fixture"
		[ -z "$work" ] || rm -rf "$work"
		if [ "$owner_created" = 1 ]; then
			if [ -n "$owner_id" ] && [ ! -L "$owner" ] && [ "$(identity "$owner" 2>/dev/null || :)" = "$owner_id" ]; then
				rm -f "$owner/original" "$owner/delegate" "$owner/wrapper"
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
cat >"$owner/wrapper" <<EOF_WRAPPER
#!/bin/sh
case "\${1:-}:\${2:-}" in
	call:enable_wan_logging) exec /usr/bin/ucode -S -- /tmp/fw1505-rpc/installed-fixture.uc $fixture enable ok ;;
	call:disable_wan_logging) exec /usr/bin/ucode -S -- /tmp/fw1505-rpc/installed-fixture.uc $fixture disable ok ;;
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
fetch() { uclient-fetch -T 5 -q -O - --header='Content-Type: application/json' --post-file="$work/request" http://127.0.0.1/ubus; }
login() {
	prepare_request 00000000000000000000000000000000 session login "{\"username\":\"fw1505-fixture-$1\",\"password\":\"$password\"}"
	fetch
}
call() { prepare_request "$1" fwlive "$2" '{}'; fetch; }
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
assert_write enable_wan_logging
[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 1 ] || exit 1
assert_write disable_wan_logging
[ "$(private_mask)" = 2 ] && [ ! -e "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 2 ] || exit 1
assert_write enable_wan_logging
[ "$(private_mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ "$(cat "$fixture/generation")" = 3 ] || exit 1
echo 'PASS stock writer session enables, disables and enables private native fixture'
ucode -S -- ./installed-fixture.uc "$fixture" restore ok >"$work/restore"
[ ! -s "$work/restore" ] && [ "$(private_mask)" = 2 ] && [ ! -e "$fixture/baseline" ] || exit 1
[ "$(cat "$fixture/generation")" = 4 ] && [ "$(wc -l <"$fixture/reloads")" = 4 ] || exit 1
[ ! -s "$fixture/delta/firewall" ] && [ ! -s "$fixture/writer/firewall" ] || exit 1
echo 'PASS same fixture writer restores baseline for removal simulation'
