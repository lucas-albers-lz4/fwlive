#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Offline fixture media, disposable networkless Q35 guest only.
set -eu
stop_mode=0
case "$#:${1:-}:${2:-}" in
	1:--disposable-qemu:) ;;
	2:--disposable-qemu:--stop) stop_mode=1 ;;
	*) exit 2 ;;
esac
[ "$(id -u)" = 0 ] || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ] || exit 2
[ "$(uname -m)" = x86_64 ] || exit 2
awk '$2 == "/mnt/fixture" && $4 ~ /(^|,)ro(,|$)/ { ok=1 } END { exit !ok }' /proc/mounts || exit 2
release=$(sed -n "s/^DISTRIB_RELEASE='\(.*\)'$/\1/p" /etc/openwrt_release)
case "$release" in
	23.05.5)
		version=0.1.61
		stop_sha=fdaac379cdd2af1baecfae0357c52f85c24a3721da131811f9b0de9d97d50c35
		baseline_owner=d7b5ed2bf478524bacf3b879626e514285988d2a4fcffd9d7f60aa7d6ba51023
		baseline=e143ca3bc3b532e5386d122cbff82163b9c2f1712c4885dea3f679de56787f87
		candidate=401474828103972cd8d38ae61f3da84350a59391070193f1f7210b144e487ae4
		index=e70ee73a8fa703ef0e47c8224b4275db2f951249b883a9f9e30d4ac8e9a676eb
		resolver=d89557362d9954c962430f33445d8f0064705c46a3c2374501fd9a95e468f273
		package=ucode-mod-resolv_2024-07-11-1a8a0bcf-3_x86_64.ipk ;;
	24.10.8)
		version=0.1.61-r1
		stop_sha=97eb7538b65412edf7e2d24f4e7b317c9b76631225c31795679f25c3f063833c
		baseline_owner=0d300f46f6b197affac2bb65bdca984135dc8dd2e52a0927624b1623e85370f3
		baseline=81c85c0ef39b036a6c644b48a0d2b7d0fdcdd037a6df613a4b8582b6b5dbe3d9
		candidate=267923bcc356de2104c95ef1f977b5f6e7adcd5309c3fd23a9e1890cdb1aceeb
		index=06c954a1218b317cc73c870915ff689a47c47d15d4ae2f639f79af9585a4f43f
		resolver=4025e003d3acd20c15811b5d02afa05e078563a527b33d578236bbfc9b28b996
		package=ucode-mod-resolv_2025.07.18~3f64c808-r2_x86_64.ipk ;;
	*) exit 2 ;;
esac
[ "$(opkg status luci-app-fwlive | sed -n 's/^Version: //p')" = "$version" ] || exit 1
[ -f /usr/libexec/rpcd/fwlive ] && [ ! -L /usr/libexec/rpcd/fwlive ] || exit 1
[ -f /usr/share/rpcd/acl.d/luci-app-fwlive.json ] && [ ! -L /usr/share/rpcd/acl.d/luci-app-fwlive.json ] || exit 1
printf '%s  %s\n' "$baseline_owner" /usr/libexec/rpcd/fwlive 6bfcb9ae2a9927969a11cd7fcf59e24ed92c44615d043cc61843402a7fd23d49 /usr/share/rpcd/acl.d/luci-app-fwlive.json | sha256sum -c -
[ ! -e /usr/libexec/fwlive-poll-lab ] || exit 1
[ ! -L /usr/libexec/fwlive-poll-lab ] || exit 1
[ ! -e /tmp/fw1504 ] || exit 1
[ ! -L /tmp/fw1504 ] || exit 1
for config in firewall rpcd; do pending=$(uci changes "$config"); [ -z "$pending" ] || exit 1; done
cd /mnt/fixture
printf '%s  %s\n' "$baseline" baseline.ipk "$candidate" candidate.ipk "$index" Packages "$resolver" "$package" \
	b260de1f03ef4764f48f9fb0cf6cdb1e43b0d763b2ee16f66891b84ab88d53c4 peer/reader-rules \
	8dbd4017b4faa87f8c4af167b1a3eb8db666a5470c298a7e1188ab3f89a2b21b peer/reader-resolve \
	7c2e86ea84366dece800d28c00f399d5e0ee5727fcf1c2031c0335ef8a89fb00 peer/fixture \
	7610abec643a0a270af76d170ff2c8cc9f54e3d0f05ea69d90c21227ce0e45f1 peer/rules.uc \
	89c49ce2926a3a7c477a2cb0b4363b0ab666ec6fda328a18fd4b9a870fc639c7 peer/resolve-stdin.uc \
	b22bebe5421ca18c9e2d7ebcc712839ed61bd79e9da982523db3d61239655521 peer/resolve.uc \
	c09749ecf304fe1407269acd15c3d5281c98d337b97acfa77631a59c2d7ba3ae peer/worker | sha256sum -c -
if [ "$stop_mode" = 1 ]; then
	printf '%s  %s\n' "$stop_sha" peer/stop-guard | sha256sum -c -
fi
if [ "$release" = 23.05.5 ]; then
	printf '%s  %s\n' e02689352711b38a97cb0544d4f68e13dc78836742165b98a46aeb405e3b092c peer/loopback-http | sha256sum -c -
fi
usign -V -m Packages -P /etc/opkg/keys -x Packages.sig
before=$(sha256sum /usr/libexec/rpcd/fwlive /usr/share/rpcd/acl.d/luci-app-fwlive.json /etc/config/rpcd /etc/config/firewall)
opkg install "/mnt/fixture/$package"
opkg install /mnt/fixture/candidate.ipk
/etc/init.d/rpcd restart
sleep 2
mkdir -m 700 /tmp/fw1504
cp /mnt/fixture/peer/* /tmp/fw1504/
chmod 700 /tmp/fw1504/fixture /tmp/fw1504/reader-rules /tmp/fw1504/reader-resolve /tmp/fw1504/rules.uc /tmp/fw1504/worker
if [ "$stop_mode" = 1 ]; then chmod 700 /tmp/fw1504/stop-guard; fi
if [ "$release" = 23.05.5 ]; then chmod 700 /tmp/fw1504/loopback-http; fi
cd /tmp/fw1504
if [ "$stop_mode" = 1 ]; then
	sh ./guest-check.sh --disposable-qemu --stop
else
	sh ./guest-check.sh --disposable-qemu
fi
/etc/init.d/rpcd stop
opkg --force-downgrade --force-reinstall install /mnt/fixture/baseline.ipk
/etc/init.d/rpcd start
sleep 3
after=$(sha256sum /usr/libexec/rpcd/fwlive /usr/share/rpcd/acl.d/luci-app-fwlive.json /etc/config/rpcd /etc/config/firewall)
[ "$before" = "$after" ] || exit 1
if [ -d /usr/libexec/fwlive-poll-lab ] && [ ! -L /usr/libexec/fwlive-poll-lab ]; then rmdir /usr/libexec/fwlive-poll-lab; fi
[ ! -e /usr/libexec/fwlive-poll-lab ] || exit 1
[ ! -L /usr/libexec/fwlive-poll-lab ] || exit 1
echo 'PASS legacy baseline package and stock paths restored'
