# SPDX-License-Identifier: Apache-2.0
# Sourced by the private staged package after its stock logging helper.
native_wan_lab_ready() {
	[ "$(cat /tmp/sysinfo/board_name 2>/dev/null)" = qemu-standard-pc-q35-ich9-2009 ] || return 1
	grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release || return 1
	for interface in /sys/class/net/*; do
		[ ! -e "$interface/device" ] || return 1
	done
	ucode -S -e '
		import { lstat } from "fs";
		const d = lstat("/tmp/fw1505-installed");
		exit(d?.type === "directory" && d.uid === 0 && d.mode === 0700 ? 0 : 1);
	'
}

native_wan_stock_toggle() {
	case "$1" in
		enable) enable_wan_logging ;;
		disable) disable_wan_logging ;;
	esac
}

native_wan_toggle() {
	if ! native_wan_lab_ready; then
		native_wan_stock_toggle "$1"
		return
	fi
	wan_log_capture_toggle "$1" || return 0
	# Report capture failure with the stock lock and pending-change precedence.
	if [ -n "$_toggle_capture_error" ]; then
		if wan_log_lock_toggle; then
			release_wan_log_lock
			wan_log_error_json "$zone_json" baseline_snapshot_failed
		fi
		return 0
	fi
	if native_reply=$(ucode -S /usr/libexec/fwlive-wan-native/installed-entry.uc \
		"$1" "$zone" "$WAN_LOG_OPERATION_WRITE_ID" "$WAN_LOG_OPERATION_NAME" \
		"$WAN_LOG_OPERATION_NETWORK" "$WAN_LOG_OPERATION_DEVICE" "${WAN_LOG_OPERATION_SECTION:--}"); then
		printf '%s' "$native_reply"
	else
		wan_log_tracking_failed_json "$zone_json"
	fi
}

native_wan_restore() {
	if native_wan_lab_ready; then
		ucode -S /usr/libexec/fwlive-wan-native/installed-entry.uc restore
	else
		restore_wan_log_baseline
	fi
}
