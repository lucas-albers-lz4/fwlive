#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
fixture=$1
uci() {
	"$FWLIVE_TEST_UCI_NATIVE" -c "$fixture/config" -C "$fixture/overrides" -t "$fixture/delta" "$@"
}
export FWLIVE_NF_LOG_IPV4_PATH="$fixture/ipv4" FWLIVE_NF_LOG_IPV6_PATH="$fixture/ipv6"
export FWLIVE_IPV6_AVAILABLE_PATH="$fixture/addresses"
export FWLIVE_WAN_LOG_LOCK_FILE="$fixture/lock" FWLIVE_WAN_LOG_BASELINE_FILE="$fixture/baseline"
export FWLIVE_WAN_LOG_GENERATION_FILE="$fixture/generation"
# shellcheck source=/dev/null
. "$2"
if [ "$3" = status ]; then
	if [ -f "${2%/*}/fwlive-logging-compat.sh" ]; then
		# shellcheck source=/dev/null
		. "${2%/*}/fwlive-logging-compat.sh"
	fi
	export FWLIVE_MEMINFO_PATH="$fixture/meminfo" FWLIVE_CPUINFO_PATH="$fixture/cpuinfo"
	export FWLIVE_IP_TABLES_NAMES_PATH="$fixture/ipv4Tables" FWLIVE_IP6_TABLES_NAMES_PATH="$fixture/ipv6Tables"
	build_logging_status_json
	exit 0
fi
if [ "$3" = readiness ]; then
	compute_nf_log_state
	printf '{"ipv4":%s,"ipv6":%s}\n' "$NF_LOG_IPV4_READY" "$NF_LOG_IPV6_READY"
	exit 0
fi
if wan_log_capture_toggle "$3"; then
	if [ -n "$_toggle_capture_error" ]; then
		jq -cn --arg error "$_toggle_capture_error" '{defer:$error}'
	else
		jq -cn --arg zone "${zone:?missing captured selector}" --arg id "$WAN_LOG_OPERATION_WRITE_ID" \
			--arg name "$WAN_LOG_OPERATION_NAME" --arg network "$WAN_LOG_OPERATION_NETWORK" \
			--arg device "$WAN_LOG_OPERATION_DEVICE" --arg section "${WAN_LOG_OPERATION_SECTION:--}" \
			'{zone:$zone,expected:{id:$id,name:$name,network:$network,device:$device,section:$section}}'
	fi
fi
