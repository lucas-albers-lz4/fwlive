#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Explicitly authorized disposable 25.12.5 QEMU guest only. No fixture is installed.
set -eu
[ "${1:-}" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ ! -s /tmp/.uci/firewall ]
[ ! -L /tmp/.uci/firewall ]
[ ! -e /tmp/.uci/firewall ] || [ -f /tmp/.uci/firewall ]
[ ! -e /var/run/uci/firewall ]
[ ! -L /var/run/uci/firewall ]
cd /tmp/fw1507
before=$(sha256sum /etc/config/firewall /etc/config/network)
verify() {
	result=$?
	trap - EXIT
	after=$(sha256sum /etc/config/firewall /etc/config/network)
	if [ "$before" != "$after" ] || [ -s /tmp/.uci/firewall ] || [ -L /tmp/.uci/firewall ]; then
		echo 'FAIL guest firewall or network state changed' >&2
		exit 1
	fi
	echo 'PASS guest firewall/network config hashes and default delta unchanged' >&2
	exit "$result"
}
trap verify EXIT
trap 'exit 1' HUP INT TERM
samples=${FW1507_SAMPLES:-10}
case "$samples" in ''|*[!0-9]*) exit 2 ;; esac
[ "$samples" -ge 2 ] && [ "$samples" -le 30 ] || exit 2
printf 'sample revision fixture lock_cs enable_cs reload_cs locked_uci\n'
i=1
while [ "$i" -le "$samples" ]; do
	for revision in before after current; do
		for fixture in small quoted; do
			printf '%s %s %s ' "$i" "$revision" "$fixture"
			./guest-sample.sh "/tmp/fw1507/$revision.sh" "$fixture"
		done
	done
	i=$((i + 1))
done
