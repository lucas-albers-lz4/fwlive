#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Private V3 restore adapter only. Source after the prepared shell helper.
# shellcheck disable=SC2154,SC2034
verify_typed_marker() {
	set -- -S -- "$fixture/check/recovery-check.uc" "$fixture" "$1" "$2"
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then set -- -L "$UCODE_MODULE_DIR" "$@"; fi
	"${UCODE_BIN:-ucode}" "$@"
}

wan_log_baseline_read() {
	[ "$1" = "$fixture_marker" ] || return 1
	find_wan_zone_section_state selection_only
	[ -n "$WAN_ZONE_FOUND" ] || return 1
	wan_log_zone_identity_capture "$WAN_ZONE_FOUND" || return 1
	_checked_id=$(uci_canonical_firewall_section "$WAN_ZONE_FOUND") || return 1
	_checked_bytes=$(verify_typed_marker "$_checked_id" read) || return 1
	case "$_checked_bytes" in
		mask=*'
'*) ;;
		*) return 1 ;;
	esac
	[ "${_pinned_bytes-$_checked_bytes}" = "$_checked_bytes" ] || return 1
	_mask_line=${_checked_bytes%%'
'*}
	WAN_LOG_BASELINE_VALUE=${_mask_line#mask=}
	case "$WAN_LOG_BASELINE_VALUE" in *[!0-9]*|*[13579]) return 1 ;; esac
	[ "${#WAN_LOG_BASELINE_VALUE}" -le 10 ] || return 1
	_pinned_bytes=$_checked_bytes
	WAN_LOG_BASELINE_NAME=$WAN_LOG_ZONE_IDENTITY_NAME
	WAN_LOG_BASELINE_NETWORK=$WAN_LOG_ZONE_IDENTITY_NETWORK
	WAN_LOG_BASELINE_DEVICE=$WAN_LOG_ZONE_IDENTITY_DEVICE
	WAN_LOG_BASELINE_SECTION=$WAN_LOG_ZONE_IDENTITY_SECTION
}

wan_log_resolve_baseline_restore_zone() {
	original_resolve_baseline_restore_zone || return 1
	_checked_bytes=$(verify_typed_marker "$WAN_LOG_BASELINE_RESTORE_WRITE_ID" resolve) || return 1
	[ "$_checked_bytes" = "$_pinned_bytes" ]
}
