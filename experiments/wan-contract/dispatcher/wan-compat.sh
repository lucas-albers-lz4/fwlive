#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=dash
# Private experiment. Resume after explicit preflight refusal, never re-enter it.
set -eu
# shellcheck disable=SC3040
(set -o pipefail) 2>/dev/null && set -o pipefail
case "${1:-}" in enable|disable) ;; *) exit 1 ;; esac
# shellcheck disable=SC1091
. /usr/libexec/fwlive-logging.sh
# shellcheck disable=SC1091
. /usr/libexec/fwlive-wan-native/toggle.sh

# Capture populates zone, zone_json and _firewall_show in the sourced helper.
# shellcheck disable=SC2154
compat_toggle() {
	local entry=/usr/libexec/fwlive-wan-native/installed-entry.uc selection firewall_reply reply
	wan_log_capture_toggle "$1" || return 0
	if [ -n "$_toggle_capture_error" ]; then
		native_wan_stock_toggle "$1"
		return $?
	fi
	set -- "$1" "$zone" "$WAN_LOG_OPERATION_WRITE_ID" "$WAN_LOG_OPERATION_NAME" \
		"$WAN_LOG_OPERATION_NETWORK" "$WAN_LOG_OPERATION_DEVICE" "${WAN_LOG_OPERATION_SECTION:--}"
	if ! selection=$(ucode -S /usr/libexec/fwlive-wan-native/compat-check.uc "$@") || [ -z "$selection" ]; then
		wan_log_error_json "$zone_json" wan_zone_identity_changed
		return 0
	fi
	if [ "$selection" = stock ]; then
		native_wan_stock_toggle "$1"
		return $?
	fi
	if ! firewall_reply=$(uci -q show firewall 2>/dev/null) || [ "$firewall_reply" != "$_firewall_show" ]; then
		wan_log_error_json "$zone_json" wan_zone_identity_changed
		return 0
	fi
	if reply=$(ucode -S "$entry" "$@" "$selection") &&
		[ -n "$reply" ] &&
		printf '%s' "$reply" | ucode -S -e '
			import { stdin } from "fs";
			// Accept only a complete, canonical installedReply for this zone.
			const raw = stdin.read("all");
			let r;
			try { r = json(raw); } catch (e) { exit(1); }
			if (type(r) !== "object" || type(r.ok) !== "bool" ||
			    r.wan_zone !== ARGV[0] ||
			    (type(r.changed) !== "bool" && !(r.ok === false &&
			     r.error === "firewall_reload_failed" && exists(r, "changed") && r.changed === null)) ||
			    length(keys(r)) !== (r.ok ? 3 : 4) ||
			    (!r.ok && (type(r.error) !== "string" || !length(r.error))) ||
			    sprintf("%J", r) !== raw)
				exit(1);
		' "$zone"
	then
		printf '%s' "$reply"
	else
		# The worker may have committed before losing its reply.
		printf '{"ok":false,"changed":null,"wan_zone":%s,"error":"wan_logging_outcome_unknown"}' "$zone_json"
	fi
}
compat_toggle "$1"
