#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Shared preflight and postflight for the disposable guest entry points.
guest_preflight() {
	[ "${1:-}" = --disposable-qemu ] || return 2
	[ "$(id -u)" = 0 ] || return 1
	[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ] || return 1
	grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release || return 1
	[ "$PWD" = /tmp/fw1507 ] || return 1
	[ ! -s /tmp/.uci/firewall ] && [ ! -L /tmp/.uci/firewall ] || return 1
	[ ! -e /tmp/.uci/firewall ] || [ -f /tmp/.uci/firewall ] || return 1
	[ ! -e /var/run/uci/firewall ] && [ ! -L /var/run/uci/firewall ] || return 1
}
guest_snapshot() {
	guest_before=$(sha256sum /etc/config/firewall /etc/config/network)
}
guest_verify() {
	guest_after=$(sha256sum /etc/config/firewall /etc/config/network) || return 1
	[ "$guest_before" = "$guest_after" ] && [ ! -s /tmp/.uci/firewall ] &&
		[ ! -L /tmp/.uci/firewall ] && { [ ! -e /tmp/.uci/firewall ] || [ -f /tmp/.uci/firewall ]; } &&
		[ ! -e /var/run/uci/firewall ] && [ ! -L /var/run/uci/firewall ]
}
