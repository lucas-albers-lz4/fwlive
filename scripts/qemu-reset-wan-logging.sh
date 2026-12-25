#!/usr/bin/env bash
# Reset WAN logging state on a QEMU lab guest (avoids stale disk image state).
#
#   ./scripts/qemu-reset-wan-logging.sh
#   OPENWRT_SSH_PORT=2222 ./scripts/qemu-reset-wan-logging.sh
set -euo pipefail

HOST="${OPENWRT_HOST:-127.0.0.1}"
PORT="${OPENWRT_SSH_PORT:-2222}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=15 -p "$PORT")

die() { echo "qemu-reset-wan-logging FAIL: $*" >&2; exit 1; }
ok() { echo "qemu-reset-wan-logging OK: $*"; }

ssh_guest() {
	ssh "${SSH_OPTS[@]}" "root@${HOST}" "$@"
}

ssh_guest 'echo connected' >/dev/null 2>&1 \
	|| die "SSH unreachable — start QEMU first"

FWLIVE_INSTALLED=0
if ssh_guest 'test -x /usr/libexec/rpcd/fwlive'; then
	FWLIVE_INSTALLED=1
	body="$(ssh_guest 'ubus call fwlive disable_wan_logging' 2>/dev/null || true)"
	if [[ -z "$body" ]]; then
		die "disable_wan_logging failed — baseline preserved in /etc/fwlive"
	fi
	if ! printf '%s' "$body" | grep -Eq '"ok"[[:space:]]*:[[:space:]]*true'; then
		die "disable_wan_logging refused (${body}) — baseline preserved in /etc/fwlive"
	fi
	ok "disable_wan_logging (when fwlive installed)"
else
	ok "fwlive not installed — skip ubus disable"
fi

# Disable can succeed on a replacement WAN while preserving the old WAN's
# backup. Only the package can retire that backup on a matching binding.
ssh_guest 'test ! -f /etc/fwlive/wan-log-baseline-v2 && test ! -f /etc/fwlive/wan-log-baseline' \
	|| die "cannot confirm clean guest — baseline preserved in /etc/fwlive"
ok "no WAN log baseline markers remain"

if [ "$FWLIVE_INSTALLED" = 1 ]; then
	ZONE="$(ssh_guest 'ubus call fwlive logging_status 2>/dev/null | jsonfilter -e '\''$.wan_zone'\'' 2>/dev/null || true')"
	if [ -n "$ZONE" ]; then
		LOG="$(ssh_guest "uci -q get firewall.$ZONE.log 2>/dev/null || echo '<unset>'")"
		echo "firewall.$ZONE.log=$LOG"
	else
		echo 'no supported WAN zone resolved by fwlive'
	fi
	ST="$(ssh_guest 'ubus call fwlive logging_status' 2>/dev/null || true)"
	echo "logging_status: ${ST:-unavailable}"
else
	echo 'fwlive not installed — no WAN logging status to inspect'
fi
