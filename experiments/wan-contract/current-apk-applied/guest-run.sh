#!/bin/sh
set -eu
[ "$#" = 4 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw1505-hook-lab ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
ucode -S -e 'import { lstat } from "fs"; const d=lstat(ARGV[0]); assert(d?.type == "directory" && d.uid == 0 && d.mode == 0700); for (let n in ["hook", "installed-fixture.uc", "installed-map.uc", "direct.uc", "wan-policy.uc", "lifecycle.uc", "state.uc", "lock.uc", "test-lifecycle.uc", "guest-run.sh", "worker.sh", "applied-reader", "applied-ns"]) { let f=lstat(ARGV[0]+"/"+n); assert(f?.type == "file" && f.uid == 0 && f.nlink == 1 && !(f.mode & 0022)); }' "$PWD"
for digest in "$2" "$3" "$4"; do case "$digest" in *[!0-9a-f]*|'') exit 2;; esac; [ "${#digest}" = 64 ]; done
printf '%s  %s\n' "$2" luci-app-fwlive-0.1.61-r2.apk "$3" luci-app-fwlive-0.1.61-r1505.apk "$4" luci-app-fwlive-0.1.61-r1506.apk | sha256sum -c -
package=luci-app-fwlive
fixture=/tmp/fw1505.LAB00001
[ ! -e "$fixture" ] && [ ! -L "$fixture" ] || exit 1
for path in /tmp/fw1505-rpc /tmp/fw1505-rpc-owner; do [ ! -e "$path" ] && [ ! -L "$path" ] || exit 1; done
printf '%s  %s\n' d1c6213c72a54e3150ffe081c3e7b0c8ad6aaa2b054f0b50ea02b366a4379ccc applied-reader eda0adbfbce6f0e170e330010bb06808b5f45f92d166953fa7203eddc4c6da9c applied-ns | sha256sum -c -
nft -s list ruleset > /tmp/fw1505-hook-lab/nft.before
for p in /tmp/.uci/firewall /var/run/uci/firewall; do [ ! -e "$p" ] && [ ! -L "$p" ] || exit 1; done
pending=$(uci changes firewall) || exit 1
rpcd_pending=$(uci changes rpcd) || exit 1
[ -z "$pending" ] && [ -z "$rpcd_pending" ] || exit 1
installed() { apk --no-network --repositories-file /dev/null list --installed "$package" | grep -q "^$package-0[.]1[.]61-r$1 "; }
signatures() { ubus -v list fwlive | sed -n '/^[[:space:]]/p'; }
real_state() { for p in /etc/fwlive/wan-log-baseline-v2 /etc/fwlive/wan-log-baseline /var/run/fwlive/wan-log-generation; do [ ! -L "$p" ] || return 1; if [ -e "$p" ]; then sha256sum "$p"; else echo "absent $p"; fi; done; }
installed 2
original=$(sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/system /etc/config/network /usr/libexec/rpcd/fwlive /usr/libexec/fwlive-logging.sh /usr/share/rpcd/acl.d/luci-app-fwlive.json /etc/apk/world)
original_real=$(real_state); original_signatures=$(signatures); [ "$(printf '%s\n' "$original_signatures" | wc -l)" = 6 ]
original_status=$(ubus call fwlive logging_status)
original_acl=$(sha256sum /usr/share/rpcd/acl.d/luci-app-fwlive.json)
umask 077
mkdir -m 700 "$fixture"
ns_worker=''; ns_start=''
cleanup() { result=$?; trap - EXIT; if [ -n "$ns_worker" ]; then if [ "$(readlink "/proc/$ns_worker/exe" 2>/dev/null || :)" = /tmp/fw1505-rpc/applied-reader ] && [ "$(awk '{print $22}' "/proc/$ns_worker/stat" 2>/dev/null || :)" = "$ns_start" ]; then kill "$ns_worker" 2>/dev/null || :; fi; wait "$ns_worker" 2>/dev/null || :; fi; nft -s list ruleset > /tmp/fw1505-hook-lab/nft.after || result=1; cmp -s /tmp/fw1505-hook-lab/nft.before /tmp/fw1505-hook-lab/nft.after || result=1; if [ "$result" = 0 ]; then installed 2 || result=1; [ "$original" = "$(sha256sum /etc/config/firewall /etc/config/rpcd /etc/config/system /etc/config/network /usr/libexec/rpcd/fwlive /usr/libexec/fwlive-logging.sh /usr/share/rpcd/acl.d/luci-app-fwlive.json /etc/apk/world)" ] || result=1; [ "$original_real" = "$(real_state)" ] || result=1; [ "$original_signatures" = "$(signatures)" ] || result=1; [ "$original_status" = "$(ubus call fwlive logging_status)" ] || result=1; pending=$(uci changes firewall) || result=1; rpcd_pending=$(uci changes rpcd) || result=1; [ -z "$pending" ] && [ -z "$rpcd_pending" ] || result=1; fi; if [ "$result" = 0 ]; then rm -rf "$fixture" /tmp/fw1505-rpc /tmp/fw1505-rpc-owner; echo 'PASS r2 hashes, status, grants, signatures, configs and real markers restored'; else echo 'FAIL preserve evidence and discard guest' >&2; fi; exit "$result"; }
trap cleanup EXIT
mkdir "$fixture/config" "$fixture/overrides" "$fixture/delta" "$fixture/writer"
: >"$fixture/lock"; printf 'applied\n' >"$fixture/mode"
cat >"$fixture/config/firewall" <<'CONFIG'
config zone
 option name 'lan'
 list network 'lan'
config zone
 option name 'wan'
 list network 'wan'
 list network 'wan6'
 option log '2'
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
CONFIG
mkdir -m 700 /tmp/fw1505-rpc /tmp/fw1505-rpc-owner
cp worker.sh /tmp/fw1505-rpc/guest-applied-worker.sh
cp applied-reader applied-ns /tmp/fw1505-rpc/
chmod 700 /tmp/fw1505-rpc/applied-reader /tmp/fw1505-rpc/applied-ns
printf '%s\n' "$fixture" > /tmp/fw1505-rpc-owner/fixture.path
/tmp/fw1505-rpc/applied-reader > "$fixture/ns.stdout" 2> "$fixture/ns.stderr" &
ns_worker=$!
for _ in 1 2 3 4 5; do if [ "$(readlink "/proc/$ns_worker/exe" 2>/dev/null || :)" = /tmp/fw1505-rpc/applied-reader ]; then ns_start=$(awk '{print $22}' "/proc/$ns_worker/stat"); break; fi; sleep 1; done
[ -n "$ns_start" ] || exit 1
ready=0
for _ in 1 2 3 4 5 6 7 8 9 10; do if [ -f "$fixture/applied.ready" ]; then ready=1; break; fi; kill -0 "$ns_worker" 2>/dev/null || break; sleep 1; done
[ "$ready" = 1 ] || { cat "$fixture/ns.stderr" >&2; exit 1; }
snapshot() {
 printf 'snapshot\n' > "$fixture/applied.control.new"; mv "$fixture/applied.control.new" "$fixture/applied.control"
 ready=0; for _ in 1 2 3 4 5; do if [ -f "$fixture/applied.control.response" ]; then ready=1; break; fi; sleep 1; done
 [ "$ready" = 1 ] && [ "$(cat "$fixture/applied.control.response")" = snapshot ] || return 1
 rm "$fixture/applied.control.response"
 grep -F 'tcp dport 65000' "$fixture/applied.snapshot.lan" | grep -Fq 'comment "!fw4: fwlive_applied_canary"' || return 1
 awk -v n="$1" 'index($0, "log prefix \"reject wan forward: \"") { count++ } END { exit (count+0 != n) }' "$fixture/applied.snapshot.wan" || return 1
 printf 'SNAPSHOT expected-log-count=%s\n' "$1"
 cat "$fixture/applied.snapshot.lan" "$fixture/applied.snapshot.wan"
}
snapshot 0
mask() { uci -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" -q get 'firewall.@zone[1].log'; }
add() { apk --no-network --repositories-file /dev/null add --allow-untrusted --force-reinstall "$PWD/luci-app-fwlive-0.1.61-r$1.apk" >"$fixture/apk.log" 2>&1 || { cat "$fixture/apk.log"; return 1; }; cat "$fixture/apk.log"; installed "$1"; }
remove() { apk --no-network --repositories-file /dev/null del "$package" >"$fixture/apk.log" 2>&1 || { cat "$fixture/apk.log"; return 1; }; cat "$fixture/apk.log"; grep -Fq "Executing $package-0.1.61-r$1.pre-deinstall" "$fixture/apk.log"; }
add 1505
[ "$original_acl" = "$(sha256sum /usr/share/rpcd/acl.d/luci-app-fwlive.json)" ]
# Terminate the private writer after its UCI commit and before asking fw4
# to apply the changed state. The installed adapter must replay the reload.
ucode -S -- ./test-lifecycle.uc "$fixture" enable hold-ok >"$fixture/interrupted.result" &
interrupted=$!
attempt=0
while [ ! -s "$fixture/reloads" ] && [ "$attempt" -lt 50 ]; do
	kill -0 "$interrupted"
	ucode -e 'sleep(100)'
	attempt=$((attempt + 1))
done
[ -s "$fixture/reloads" ]
kill "$interrupted"
status=0
wait "$interrupted" || status=$?
[ "$status" = 143 ] && [ ! -s "$fixture/interrupted.result" ] || exit 1
[ "$(mask)" = 3 ] && [ -s "$fixture/baseline" ] && [ -s "$fixture/reload-intent" ] || exit 1
snapshot 0
committed=$(sha256sum "$fixture/config/firewall" "$fixture/baseline")
ucode -S -- ./installed-fixture.uc "$fixture" enable applied >"$fixture/enable.result"
ucode -S -e 'import { readfile } from "fs"; const r=json(readfile(ARGV[0])); assert(r?.ok === true && r.changed === false);' "$fixture/enable.result"
[ "$committed" = "$(sha256sum "$fixture/config/firewall" "$fixture/baseline")" ]
[ ! -e "$fixture/reload-intent" ]
snapshot 1
echo 'PASS installed adapter applied an interrupted Enable without rewriting the committed mask'
saved=$(sha256sum "$fixture/config/firewall" "$fixture/baseline" "$fixture/generation" "$fixture/reloads")
add 1506
[ "$original_acl" = "$(sha256sum /usr/share/rpcd/acl.d/luci-app-fwlive.json)" ]
grep -Fq 'Upgrading luci-app-fwlive' "$fixture/apk.log"
[ "$saved" = "$(sha256sum "$fixture/config/firewall" "$fixture/baseline" "$fixture/generation" "$fixture/reloads")" ] && [ ! -e "$fixture/hook.calls" ] || exit 1
add 1505
grep -Fq 'Downgrading luci-app-fwlive' "$fixture/apk.log"
[ "$saved" = "$(sha256sum "$fixture/config/firewall" "$fixture/baseline" "$fixture/generation" "$fixture/reloads")" ] && [ ! -e "$fixture/hook.calls" ] || exit 1
snapshot 1
echo 'PASS APK transitions preserve marker; applied on sampled after downgrade'
remove 1505
[ "$(mask)" = 2 ] && [ ! -e "$fixture/baseline" ] && [ ! -e "$fixture/reload-intent" ] && [ "$(cat "$fixture/generation")" = 3 ] && [ "$(wc -l <"$fixture/hook.calls")" = 1 ] && [ "$(cat "$fixture/hook.calls")" = restore ] && [ "$(wc -l <"$fixture/reloads")" = 3 ] || exit 1
snapshot 0
echo 'PASS actual fwlive APK removal invoked one private native restore and applied off state'
add 1505
ucode -S -- ./installed-fixture.uc "$fixture" enable applied >"$fixture/enable.result"
ucode -S -e 'import { readfile } from "fs"; const r=json(readfile(ARGV[0])); assert(r?.ok === true && r.changed === true);' "$fixture/enable.result"
snapshot 1
printf 'fail\n' >"$fixture/mode"
remove 1505
[ "$(mask)" = 2 ] && [ -s "$fixture/baseline" ] && [ -s "$fixture/reload-intent" ] && [ "$(cat "$fixture/generation")" = 5 ] && [ "$(wc -l <"$fixture/hook.calls")" = 2 ] || exit 1
snapshot 1
echo 'PASS controlled reload failure retained marker and observed applied on state'
add 1505
printf 'applied\n' >"$fixture/mode"
remove 1505
[ "$(mask)" = 2 ] && [ ! -e "$fixture/baseline" ] && [ ! -e "$fixture/reload-intent" ] && [ "$(cat "$fixture/generation")" = 6 ] && [ "$(wc -l <"$fixture/hook.calls")" = 3 ] && [ "$(wc -l <"$fixture/reloads")" = 6 ] || exit 1
snapshot 0
echo 'PASS subsequent package removal retried private restore and applied off state'
: >"$fixture/applied.stop"
ns_status=0; wait "$ns_worker" || ns_status=$?; ns_worker=''
[ "$ns_status" = 0 ] || exit 1
add 2
/etc/init.d/rpcd restart
ready=0
# shellcheck disable=SC2034 # Bounded readiness retries.
for attempt in 1 2 3 4 5; do
 if [ "$(signatures 2>/dev/null)" = "$original_signatures" ] && [ "$(ubus call fwlive logging_status 2>/dev/null)" = "$original_status" ]; then ready=1; break; fi
 sleep 1
done
[ "$ready" = 1 ]
