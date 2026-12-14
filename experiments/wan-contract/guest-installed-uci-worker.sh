#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Invoked by the fixed applied-ns worker inside private namespaces.
set -eu
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
[ "$(readlink /proc/self/ns/net)" != "$(readlink /proc/1/ns/net)" ]
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
umask 077
work=/tmp/fw1505-rpc
mkdir "$work/config" "$work/etc" "$work/run" "$work/delta"
cp /etc/config/network "$work/config/network"
cat > "$work/config/firewall" <<'CONFIG'
config defaults
	option input ACCEPT
	option output ACCEPT
	option forward REJECT

config zone
	option name 'lan'
	list network 'lan'

config zone
	option name 'wan'
	list network 'wan'
	list network 'wan6'
	option log '002'

config forwarding
	option src lan
	option dest wan

config rule
	option name fwlive_layout_canary
	option src lan
	option dest wan
	option proto tcp
	option dest_port 65000
	option target ACCEPT
CONFIG
mount -o bind "$work/config" /etc/config
mount -o bind "$work/etc" /etc/fwlive
mount -o bind "$work/run" /var/run
mount -o bind "$work/delta" /tmp/.uci
nft -s list ruleset > "$work/initial"
[ ! -s "$work/initial" ]
fw4 check >&2
fw4 start >&2

verify_rules() {
	nft list chain inet fw4 forward_lan > "$work/lan"
	nft list chain inet fw4 forward_wan > "$work/wan"
	grep -F 'tcp dport 65000' "$work/lan" | grep -Fq 'comment "!fw4: fwlive_layout_canary"'
	awk -v count="$1" 'index($0, "log prefix \"reject wan forward: \"") { logs++ } END { exit logs+0 != count }' "$work/wan"
}
invoke() {
	ucode -S -e '
		import { open } from "fs";
		import { transactInstalled } from "./lifecycle.uc";
		const reply = transactInstalled(ARGV[0], () => {
			const fp = open("/tmp/fw1505-rpc/reloads", "a", 0600);
			assert(fp && fp.write("reload\n") === 7 && fp.close(), "cannot record reload");
			return system(["/bin/sh", "-ec", "/sbin/fw4 check >&2; exec /etc/init.d/firewall reload >&2"]) === 0;
		});
		printf("%J\n", reply);
	' "$1"
}
assert_reply() {
	ucode -S -e '
		const reply = json(ARGV[0]);
		if (ARGV[1] === "changed")
			assert(reply?.changed === true && !exists(reply, "error"));
		else
			assert(reply?.error === ARGV[1]);
	' "$1" "$2"
}
mask() { uci -q get 'firewall.@zone[1].log'; }

verify_rules 0
reply=$(invoke enable)
assert_reply "$reply" changed
[ "$(mask)" = 3 ]
[ -s /etc/fwlive/wan-log-baseline-v2 ]
[ ! -e /var/run/fwlive/wan-log-reload-intent ]
verify_rules 1
echo 'PASS installed paths enabled the native mask and applied the fw4 log rule'

uci set 'firewall.@zone[0].input=DROP'
pending=$(uci changes firewall)
[ -n "$pending" ]
original=$(sha256sum /etc/config/firewall /tmp/.uci/firewall)
reply=$(invoke restore)
assert_reply "$reply" firewall_changes_pending
[ "$original" = "$(sha256sum /etc/config/firewall /tmp/.uci/firewall)" ]
after_pending=$(uci changes firewall)
[ "$pending" = "$after_pending" ]
[ "$(wc -l <"$work/reloads")" -eq 1 ]
verify_rules 1
uci revert firewall
echo 'PASS native restore refused actual shared UCI staging without reloading'

uci set 'firewall.@zone[1].log=7'
uci commit firewall
original=$(sha256sum /etc/config/firewall /etc/fwlive/wan-log-baseline-v2)
reply=$(invoke restore)
assert_reply "$reply" baseline_value_mismatch
[ "$(mask)" = 7 ]
[ "$original" = "$(sha256sum /etc/config/firewall /etc/fwlive/wan-log-baseline-v2)" ]
[ "$(wc -l <"$work/reloads")" -eq 1 ]
verify_rules 1
uci set 'firewall.@zone[1].log=3'
uci commit firewall
echo 'PASS native restore preserved a later committed operator mask and the original marker'

cp /etc/config/firewall /var/run/uci/firewall
sed -i "s/option log '3'/option log '7'/" /var/run/uci/firewall
[ "$(mask)" = 7 ]
original=$(sha256sum /etc/config/firewall /var/run/uci/firewall /etc/fwlive/wan-log-baseline-v2)
reply=$(invoke restore)
assert_reply "$reply" state_failed
[ "$original" = "$(sha256sum /etc/config/firewall /var/run/uci/firewall /etc/fwlive/wan-log-baseline-v2)" ]
[ "$(wc -l <"$work/reloads")" -eq 1 ]
verify_rules 1
rm /var/run/uci/firewall
echo 'PASS native restore refused the configured firewall override without a reload or file change'

reply=$(invoke restore)
assert_reply "$reply" changed
[ "$(mask)" = 002 ]
[ ! -e /etc/fwlive/wan-log-baseline-v2 ]
[ ! -e /var/run/fwlive/wan-log-reload-intent ]
[ ! -s /var/run/fwlive/wan-writer/firewall ]
[ "$(wc -l <"$work/reloads")" -eq 2 ]
verify_rules 0
echo 'PASS installed paths restored the original mask and removed the fw4 log rule'
