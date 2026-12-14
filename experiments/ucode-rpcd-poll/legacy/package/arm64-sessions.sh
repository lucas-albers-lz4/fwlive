#!/bin/sh
# shellcheck shell=dash
# SPDX-License-Identifier: Apache-2.0
# Sourced only by the networkless ARM64 installed lifetime fixture.
create() {
	local sid
	ubus call session create '{"timeout":90}' >"$work/new" || return 1
	sid=$(jsonfilter -i "$work/new" -e '@.ubus_rpc_session') || return 1
	case "$sid" in ''|*[!0-9a-f]*|00000000000000000000000000000000) return 1 ;; esac
	[ "${#sid}" -eq 32 ] || return 1
	printf '%s\n' "$sid"
}
grant() {
	ubus call session grant "{\"ubus_rpc_session\":\"$1\",\"scope\":\"$2\",\"objects\":$3}" >/dev/null
}

trusted_login() {
	sid=$(create) || return 1
	grant "$sid" ubus '[["fwlive","poll"]]' || return 1
	# Check the relevant stock role grants before delegating those exact scopes.
	ucode -S -e '
	import { readfile } from "fs";
	const grants = json(readfile(ARGV[0]))["luci-mod-status-logs"].read;
	assert(index(grants["cgi-io"], "exec") >= 0);
	if (ARGV[1] == "23.05.5") {
		assert(index(grants.ubus.file, "stat") >= 0);
		for (let path in ["/sbin/logread", "/usr/sbin/logread"]) {
			assert(index(grants.file[path], "stat") >= 0);
			assert(index(grants.file[path + " -e ^"], "exec") >= 0);
		}
	} else {
		assert(index(grants.file["/usr/libexec/syslog-wrapper"], "exec") >= 0);
	}
' "$system_acl" "$release" || return 1
	grant "$sid" cgi-io '[["exec","read"]]' || return 1
	case "$release" in
	24.10.8)
		grant "$sid" file '[["/usr/libexec/syslog-wrapper","exec"]]' || return 1
		;;
	23.05.5)
		grant "$sid" ubus '[["file","stat"]]' || return 1
		grant "$sid" file '[["/sbin/logread","stat"],["/sbin/logread -e ^","exec"],["/usr/sbin/logread","stat"],["/usr/sbin/logread -e ^","exec"]]' || return 1
		;;
	*) exit 2 ;;
	esac
	ubus call session access "{\"ubus_rpc_session\":\"$sid\",\"scope\":\"ubus\",\"object\":\"log\",\"function\":\"read\"}" >"$work/access" || return 1
	[ "$(jsonfilter -i "$work/access" -e '@.access')" = false ]
}
