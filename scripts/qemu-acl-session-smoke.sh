#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright 2026 Lucas Albers <lucas.b.albers@gmail.com>
#
# Prove the fwlive ACL at the installed LuCI/uhttpd session boundary.
#
# This is intentionally a lab/manual check. Root SSH ubus calls cannot prove
# that rpcd assigned the fwlive ACL to an authenticated session, or withheld
# it from a session without the grant.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST="${OPENWRT_HOST:-127.0.0.1}"
SSH_PORT="${OPENWRT_SSH_PORT:-2222}"
HTTP_PORT="${OWRT_HOSTFWD_HTTP:-8080}"
SOURCE_SHA="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || printf '%s' unknown)"
if git -C "$ROOT" diff --quiet && \
	git -C "$ROOT" diff --cached --quiet && \
	[[ -z "$(git -C "$ROOT" status --porcelain --untracked-files=all)" ]]; then
	SOURCE_STATE=clean
else
	SOURCE_STATE=dirty
fi
GRANT_USER="${FWLIVE_ACL_GRANT_USER:-fwlive-acl-grant}"
DENY_USER="${FWLIVE_ACL_DENY_USER:-fwlive-acl-deny}"
# This password exists only for the temporary lab logins and is never printed.
if [[ -n "${FWLIVE_ACL_TEST_PASSWORD:-}" ]]; then
	TEST_PASSWORD="$FWLIVE_ACL_TEST_PASSWORD"
else
	TEST_PASSWORD="FwliveAclSession-${RANDOM}${RANDOM}${RANDOM}"
fi

SSH_OPTS=(
	-o StrictHostKeyChecking=no
	-o UserKnownHostsFile=/dev/null
	-o ConnectTimeout=15
	-p "$SSH_PORT"
)
UBUS_URL="http://${HOST}:${HTTP_PORT}/ubus"
BACKUP=""
BACKUP_SHA256=""
ORIGINAL_WAN_LOG=""
TEST_LOG_ACL=/usr/share/rpcd/acl.d/fwlive-acl-test-log.json
TEST_LOG_ACL_CREATED=0
STOCK_ROLES="${FWLIVE_ACL_STOCK_ROLES:-0}"
STOCK_EXPECT="${FWLIVE_ACL_STOCK_EXPECT:-allow}"
SYSTEM_BACKUP=''
SYSTEM_BACKUP_SHA256=''
STOCK_LOG_FILE=''
WORK_CGI=''

die() {
	echo "acl-session smoke FAIL: $*" >&2
	exit 1
}

ok() {
	echo "acl-session smoke OK: $*"
}

case "$GRANT_USER" in
	''|*[!A-Za-z0-9_-]*) die "FWLIVE_ACL_GRANT_USER must contain only letters, digits, '_' or '-'" ;;
esac
case "$DENY_USER" in
	''|*[!A-Za-z0-9_-]*) die "FWLIVE_ACL_DENY_USER must contain only letters, digits, '_' or '-'" ;;
esac
case "$TEST_PASSWORD" in
	''|*[!A-Za-z0-9._-]*) die "FWLIVE_ACL_TEST_PASSWORD contains unsupported shell characters" ;;
esac
[[ "$GRANT_USER" != "$DENY_USER" ]] || die "grant and deny users must differ"

usage() {
	cat <<'EOF'
Usage: scripts/qemu-acl-session-smoke.sh

Proves fwlive method access through four temporary authenticated LuCI/uhttpd
`/ubus` sessions covering both read grants, either grant alone, and neither.
Cleanup runs `uci revert rpcd`, which discards any staged
rpcd edits on the guest, not only this helper's overlay.

Environment:
  OPENWRT_HOST       guest host (default: 127.0.0.1)
  OPENWRT_SSH_PORT   guest SSH port (default: 2222)
  OWRT_HOSTFWD_HTTP  guest LuCI HTTP port (default: 8080)
  FWLIVE_ACL_*       temporary usernames/password override (lab only)
  FWLIVE_ACL_STOCK_ROLES=1  also test the stock System Log role and CGI
  FWLIVE_ACL_STOCK_EXPECT=deny  reproduce the older pre-fix polling denial
EOF
}

if [[ "${1:-}" == --help ]]; then
	usage
	exit 0
fi

command -v curl >/dev/null 2>&1 || die "host curl is required"
command -v jq >/dev/null 2>&1 || die "host jq is required"
command -v ssh >/dev/null 2>&1 || die "host ssh is required"
echo "acl-session smoke source=${SOURCE_SHA} source_state=${SOURCE_STATE}"

ssh_guest() {
	# shellcheck disable=SC2029 # arguments intentionally form the remote command.
	ssh "${SSH_OPTS[@]}" "root@${HOST}" "$@"
}

guest_sha256() {
	local path="$1"
	local line
	line="$(ssh_guest "sha256sum '$path'")" || return 1
	printf '%s\n' "${line%% *}"
}

cleanup_guest() {
	local original_status=$?
	local cleanup_failed=0
	local restored_sha256=""
	set +e
	if [[ -n "$WORK_CGI" ]]; then
		rm -f "$WORK_CGI" || cleanup_failed=1
	fi
	if [[ -n "$SYSTEM_BACKUP" ]]; then
		ssh_guest 'uci revert system' >/dev/null 2>&1 || cleanup_failed=1
		if ! ssh_guest "cp '$SYSTEM_BACKUP' /etc/config/system" >/dev/null 2>&1; then
			cleanup_failed=1
		elif [[ "$(guest_sha256 /etc/config/system)" != "$SYSTEM_BACKUP_SHA256" ]]; then
			echo "acl-session smoke cleanup FAIL: restored system hash mismatch" >&2
			cleanup_failed=1
		fi
		if [[ "$cleanup_failed" -eq 0 ]]; then
			if [[ -n "$STOCK_LOG_FILE" ]]; then
				ssh_guest "rm -f '$STOCK_LOG_FILE' '$STOCK_LOG_FILE.old'" >/dev/null 2>&1 || cleanup_failed=1
			fi
			if [[ "$cleanup_failed" -eq 0 ]]; then
				ssh_guest "rm -f '$SYSTEM_BACKUP'" >/dev/null 2>&1 || cleanup_failed=1
			fi
			[[ "$cleanup_failed" -ne 0 ]] || ok 'guest system backup restored and hash verified'
		else
			echo "acl-session smoke cleanup FAIL: system backup retained at $SYSTEM_BACKUP" >&2
		fi
	fi
	if [[ "$TEST_LOG_ACL_CREATED" -eq 1 ]]; then
		ssh_guest "rm -f '$TEST_LOG_ACL'" >/dev/null 2>&1 || cleanup_failed=1
	fi
	if [[ -n "$BACKUP" ]]; then
		# Discard any uncommitted UCI overlay before restoring the file. This
		# matters if the script exits after uci add but before uci commit.
		ssh_guest 'uci revert rpcd' >/dev/null 2>&1 || cleanup_failed=1
		if [[ "$ORIGINAL_WAN_LOG" == true ]]; then
			ssh_guest 'ubus call fwlive enable_wan_logging >/dev/null 2>&1' || cleanup_failed=1
		elif [[ "$ORIGINAL_WAN_LOG" == false ]]; then
			ssh_guest 'ubus call fwlive disable_wan_logging >/dev/null 2>&1' || cleanup_failed=1
		else
			cleanup_failed=1
		fi
		if ! ssh_guest "cp '$BACKUP' /etc/config/rpcd && /etc/init.d/rpcd restart" \
			>/dev/null 2>&1; then
			cleanup_failed=1
		else
			restored_sha256="$(guest_sha256 /etc/config/rpcd)" || cleanup_failed=1
			if [[ "$restored_sha256" != "$BACKUP_SHA256" ]]; then
				echo "acl-session smoke cleanup FAIL: restored rpcd hash mismatch" >&2
				cleanup_failed=1
			fi
		fi
		if [[ "$cleanup_failed" -eq 0 ]]; then
			ssh_guest "rm -f '$BACKUP'" >/dev/null 2>&1 || cleanup_failed=1
		fi
		if [[ "$cleanup_failed" -eq 0 ]]; then
			ok "guest rpcd backup restored and hash verified"
		else
			echo "acl-session smoke cleanup FAIL: backup retained at $BACKUP" >&2
		fi
	fi
	if [[ "$cleanup_failed" -ne 0 ]] && [[ "$original_status" -eq 0 ]]; then
		exit 1
	fi
}

trap cleanup_guest EXIT

ssh_guest 'echo connected' >/dev/null 2>&1 \
	|| die "SSH unreachable — start QEMU and install fwlive first"
ssh_guest 'test -x /usr/libexec/rpcd/fwlive && test -x /usr/sbin/uhttpd' \
	|| die "guest needs installed fwlive and uhttpd"

BACKUP_CANDIDATE="$(ssh_guest 'mktemp /tmp/fwlive-acl-session.XXXXXX')"
[[ -n "$BACKUP_CANDIDATE" ]] || die "could not allocate guest rpcd backup"
if ssh_guest "cp /etc/config/rpcd '$BACKUP_CANDIDATE' && test -s '$BACKUP_CANDIDATE'"; then
	BACKUP_HASH_CANDIDATE="$(guest_sha256 "$BACKUP_CANDIDATE")" || {
		ssh_guest "rm -f '$BACKUP_CANDIDATE'" >/dev/null 2>&1 || true
		die "could not hash the guest rpcd backup"
	}
	if [[ ! "$BACKUP_HASH_CANDIDATE" =~ ^[[:xdigit:]]{64}$ ]]; then
		ssh_guest "rm -f '$BACKUP_CANDIDATE'" >/dev/null 2>&1 || true
		die "guest rpcd backup hash is invalid"
	fi
	# Do not arm the restore trap until the copy and its hash are known-good.
	BACKUP="$BACKUP_CANDIDATE"
	BACKUP_SHA256="$BACKUP_HASH_CANDIDATE"
else
	ssh_guest "rm -f '$BACKUP_CANDIDATE'" >/dev/null 2>&1 || true
	die "could not copy the guest rpcd config"
fi
ORIGINAL_WAN_LOG="$(ssh_guest 'ubus call fwlive logging_status 2>/dev/null | jsonfilter -e '\''$.wan_log'\'' 2>/dev/null || true')"
case "$ORIGINAL_WAN_LOG" in
	true|false) ;;
	*) die "could not determine the guest WAN logging state" ;;
esac

PASSWORD_HASH="$(ssh_guest "uhttpd -m '$TEST_PASSWORD'" | tr -d '\r\n')"
[[ "$PASSWORD_HASH" == \$* ]] || die "guest uhttpd did not return a password hash"

add_login() {
	local username="$1"
	local role="$2"
	local section
	section="$(ssh_guest 'uci add rpcd login' | tr -d '\r\n')"
	case "$section" in
		cfg*) ;;
		*) die "unexpected rpcd login section: $section" ;;
	esac
	ssh_guest "uci set rpcd.$section.username='$username'; uci set rpcd.$section.password='$PASSWORD_HASH'"
	if [[ "$role" == app || "$role" == both || "$role" == stock-both || "$role" == partial-file || "$role" == partial-cgi ]]; then
		ssh_guest "uci add_list rpcd.$section.read='luci-app-fwlive'"
	else
		# luci-base only: enough to prove the session is authenticated, while
		# omitting luci-app-fwlive. file.list is the positive control.
		ssh_guest "uci add_list rpcd.$section.read='luci-base'"
	fi
	if [[ "$role" == app ]]; then
		ssh_guest "uci add_list rpcd.$section.write='luci-app-fwlive'"
	fi
	if [[ "$role" == logs || "$role" == both ]]; then
		ssh_guest "uci add_list rpcd.$section.read='fwlive-acl-test-log'"
	fi
	if [[ "$role" == stock-both ]]; then
		ssh_guest "uci add_list rpcd.$section.read='luci-base'"
	fi
	if [[ "$role" == stock-logs || "$role" == stock-both ]]; then
		ssh_guest "uci add_list rpcd.$section.read='luci-mod-status-logs'"
	fi
	if [[ "$role" == partial-file || "$role" == partial-cgi ]]; then
		ssh_guest "uci add_list rpcd.$section.read='fwlive-acl-test-$role'"
	fi
}

ssh_guest "set -C; cat > '$TEST_LOG_ACL'" <<'JSON'
{"fwlive-acl-test-log":{"description":"Temporary fwlive smoke log grant","read":{"ubus":{"log":["read"]}}},"fwlive-acl-test-partial-file":{"description":"Temporary fwlive smoke command without CGI","read":{"file":{"/sbin/logread":["stat"],"/sbin/logread -e ^":["exec"],"/usr/sbin/logread":["stat"],"/usr/sbin/logread -e ^":["exec"],"/usr/libexec/syslog-wrapper":["exec"]},"ubus":{"file":["stat"]}}},"fwlive-acl-test-partial-cgi":{"description":"Temporary fwlive smoke CGI without command","read":{"cgi-io":["exec"]}}}
JSON
TEST_LOG_ACL_CREATED=1
add_login "$GRANT_USER" app
add_login "$DENY_USER" neither
add_login "${GRANT_USER}-both" both
add_login "${GRANT_USER}-logs" logs
if [[ "$STOCK_ROLES" == 1 ]]; then
	[[ "$STOCK_EXPECT" == allow || "$STOCK_EXPECT" == deny ]] || die "invalid FWLIVE_ACL_STOCK_EXPECT"
	ssh_guest 'test -r /usr/share/rpcd/acl.d/luci-mod-status.json && test -x /www/cgi-bin/cgi-exec' || die 'stock System Log ACL and CGI are required'
	add_login "${GRANT_USER}-stock" stock-both
	add_login "${GRANT_USER}-stock-logs" stock-logs
	add_login "${GRANT_USER}-partial-file" partial-file
	add_login "${GRANT_USER}-partial-cgi" partial-cgi
fi
ssh_guest 'uci commit rpcd && /etc/init.d/rpcd restart'

ubus_http_call() {
	local payload="$1"
	curl -fsS --connect-timeout 10 --max-time 30 \
		-H 'Content-Type: application/json' \
		--data "$payload" "$UBUS_URL"
}

login_session() {
	local username="$1"
	local payload response code
	payload="$(jq -cn --arg user "$username" --arg password "$TEST_PASSWORD" \
		'{jsonrpc:"2.0",id:1,method:"call",params:["00000000000000000000000000000000","session","login",{username:$user,password:$password}]}')"
	for _attempt in 1 2 3 4 5 6 7 8 9 10; do
		if response="$(ubus_http_call "$payload")"; then
			code="$(jq -r '.result[0] // 255' <<<"$response")"
			if [[ "$code" == 0 ]]; then
				jq -er '.result[1].ubus_rpc_session // empty' <<<"$response"
				return 0
			fi
		fi
		sleep 1
	done
	die "login failed for $username after rpcd readiness retries"
}

call_object() {
	local sid="$1"
	local object="$2"
	local method="$3"
	local args="{}"
	[[ $# -ge 4 ]] && args="$4"
	local payload
	payload="$(jq -cn --arg sid "$sid" --arg object "$object" --arg method "$method" --argjson args "$args" \
		'{jsonrpc:"2.0",id:2,method:"call",params:[$sid,$object,$method,$args]}')"
	ubus_http_call "$payload"
}

call_fwlive() {
	call_object "$1" fwlive "$2"
}

rpc_status_code() {
	jq -r '.result[0] // .error.code // 255' <<<"$1"
}

rpc_error_code() {
	jq -r '.error.code // 255' <<<"$1"
}

assert_allowed() {
	local label="$1"
	local response="$2"
	local code
	code="$(rpc_status_code "$response")"
	[[ "$code" == 0 ]] || die "$label should be allowed, got: $response"
	ok "$label allowed (JSON-RPC result=0)"
}

assert_denied() {
	local label="$1"
	local response="$2"
	local code
	code="$(rpc_error_code "$response")"
	[[ "$code" == -32002 ]] || die "$label should be denied with JSON-RPC Access denied (-32002), got: $response"
	ok "$label denied (JSON-RPC error=$code)"
}

# shellcheck disable=SC2016 # the release variable must expand in the guest shell.
RELEASE="$(ssh_guest '. /etc/openwrt_release 2>/dev/null; printf "%s" "${DISTRIB_RELEASE:-unknown}"')"
ARCH="$(ssh_guest 'uname -m')"
echo "acl-session smoke guest=${RELEASE} arch=${ARCH}"

GRANT_SID="$(login_session "$GRANT_USER")"
echo "acl-session smoke authenticated user=${GRANT_USER}"
assert_allowed "${GRANT_USER}: fwlive.logging_status" "$(call_fwlive "$GRANT_SID" logging_status)"
assert_allowed "${GRANT_USER}: fwlive.rules" "$(call_fwlive "$GRANT_SID" rules)"
POLL_DENIAL="$(call_fwlive "$GRANT_SID" poll)"
jq -e '.result[0] == 0 and .result[1] == {log:[],error:"poll_access_denied"}' \
	<<<"$POLL_DENIAL" >/dev/null || die "fwlive-only session must receive an empty poll denial"
ok "${GRANT_USER}: fwlive.poll denied by the app"
assert_allowed "${GRANT_USER}: fwlive.resolve" "$(call_fwlive "$GRANT_SID" resolve)"
assert_allowed "${GRANT_USER}: fwlive.enable_wan_logging" "$(call_fwlive "$GRANT_SID" enable_wan_logging)"
assert_allowed "${GRANT_USER}: fwlive.disable_wan_logging" "$(call_fwlive "$GRANT_SID" disable_wan_logging)"
assert_denied "${GRANT_USER}: log.read" "$(call_object "$GRANT_SID" log read)"

DENY_SID="$(login_session "$DENY_USER")"
echo "acl-session smoke authenticated user=${DENY_USER}"
assert_allowed "${DENY_USER}: file.list" "$(call_object "$DENY_SID" file list '{"path":"/etc/config"}')"
assert_denied "${DENY_USER}: fwlive.logging_status" "$(call_fwlive "$DENY_SID" logging_status)"
assert_denied "${DENY_USER}: fwlive.enable_wan_logging" "$(call_fwlive "$DENY_SID" enable_wan_logging)"
assert_denied "${DENY_USER}: fwlive.poll" "$(call_fwlive "$DENY_SID" poll)"
assert_denied "${DENY_USER}: log.read" "$(call_object "$DENY_SID" log read)"

BOTH_SID="$(login_session "${GRANT_USER}-both")"
POLL_SUCCESS="$(call_fwlive "$BOTH_SID" poll)"
jq -e '.result[0] == 0 and (.result[1].log | type) == "array" and (.result[1] | has("error") | not)' \
	<<<"$POLL_SUCCESS" >/dev/null || die "session with both grants must receive a log array"
ok "${GRANT_USER}-both: fwlive.poll allowed"
assert_allowed "${GRANT_USER}-both: log.read" "$(call_object "$BOTH_SID" log read '{"lines":1,"stream":false}')"
assert_denied "${GRANT_USER}-both: fwlive.enable_wan_logging" "$(call_fwlive "$BOTH_SID" enable_wan_logging)"

LOG_SID="$(login_session "${GRANT_USER}-logs")"
assert_allowed "${GRANT_USER}-logs: log.read" "$(call_object "$LOG_SID" log read '{"lines":1,"stream":false}')"
assert_denied "${GRANT_USER}-logs: fwlive.poll" "$(call_fwlive "$LOG_SID" poll)"

# These sessions use the stock LuCI roles, not the synthetic raw-log ACL.
# CGI is exercised as LuCI's fs.exec_direct does, including the session id and
# exact command string; a role name or session.access check alone is weaker.
if [[ "$STOCK_ROLES" == 1 ]]; then
	STOCK_SID="$(login_session "${GRANT_USER}-stock")"
	STOCK_LOG_SID="$(login_session "${GRANT_USER}-stock-logs")"
	PARTIAL_FILE_SID="$(login_session "${GRANT_USER}-partial-file")"
	PARTIAL_CGI_SID="$(login_session "${GRANT_USER}-partial-cgi")"
	for partial_sid in "$PARTIAL_FILE_SID" "$PARTIAL_CGI_SID"; do
		partial_poll="$(call_fwlive "$partial_sid" poll)"
		jq -e '.result[0] == 0 and .result[1] == {log:[],error:"poll_access_denied"}' <<<"$partial_poll" >/dev/null || die 'partial stock capability must not authorize polling'
	done
	assert_denied "stock logs only: fwlive.poll" "$(call_fwlive "$STOCK_LOG_SID" poll)"
	assert_denied "stock read roles: fwlive.enable_wan_logging" "$(call_fwlive "$STOCK_SID" enable_wan_logging)"
	case "$RELEASE" in
		23.05.*|24.10.*)
			assert_denied "stock System Log role: log.read" "$(call_object "$STOCK_SID" log read '{"lines":1,"stream":false}')"
			;;
		25.12.*)
			assert_allowed "stock System Log role: log.read" "$(call_object "$STOCK_SID" log read '{"lines":1,"stream":false}')"
			;;
	esac
	case "$RELEASE" in
		23.05.*)
			if ssh_guest 'test -f /sbin/logread'; then STOCK_COMMAND='/sbin/logread -e ^'; else STOCK_COMMAND='/usr/sbin/logread -e ^'; fi
			;;
		24.10.*|25.12.*) STOCK_COMMAND='/usr/libexec/syslog-wrapper' ;;
		*) die "stock System Log command is not specified for guest release $RELEASE" ;;
	esac
	cgi_log() {
		curl -sS --connect-timeout 10 --max-time 30 -o "$WORK_CGI" -w '%{http_code}' \
			--data-urlencode "sessionid=$1" --data-urlencode "command=$STOCK_COMMAND" \
			--data 'stderr=0' "http://${HOST}:${HTTP_PORT}/cgi-bin/cgi-exec"
	}
	WORK_CGI="$(mktemp)"
	LIVE_MARK="FWLIVE_ACL_LIVE_${RANDOM}${RANDOM}"
	FILE_MARK="FWLIVE_ACL_FILE_${RANDOM}${RANDOM}"
	ssh_guest "logger -t fwlive-acl-test '$LIVE_MARK: IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.10 PROTO=TCP'"
	check_stock_poll() {
		local expected="$1" excluded="${2:-}" result repeated first_identity next_identity
		result="$(call_fwlive "$STOCK_SID" poll)"
		if [[ "$STOCK_EXPECT" == deny ]]; then
			jq -e '.result[0] == 0 and .result[1] == {log:[],error:"poll_access_denied"}' <<<"$result" >/dev/null || die 'stock session should reproduce pre-fix poll denial'
		else
			jq -e --arg mark "$expected" '.result[0] == 0 and ([.result[1].log[]?.msg | select(contains($mark))] | length > 0)' <<<"$result" >/dev/null || die "stock poll did not return authorized marker $expected: $result"
			if [[ -n "$excluded" ]]; then
				jq -e --arg mark "$excluded" '([.result[1].log[]?.msg | select(contains($mark))] | length == 0)' <<<"$result" >/dev/null || die "stock poll returned unauthorized source marker $excluded"
			fi
			first_identity="$(jq -cer --arg mark "$expected" '[.result[1].log[] | select(.msg | contains($mark)) | {id,time}] | select(length == 1 and .[0].id != null and .[0].time != null) | .[0]' <<<"$result")" || die 'fixture event lacks one stable id/time pair'
			repeated="$(call_fwlive "$STOCK_SID" poll)"
			next_identity="$(jq -cer --arg mark "$expected" '[.result[1].log[] | select(.msg | contains($mark)) | {id,time}] | select(length == 1) | .[0]' <<<"$repeated")" || die 'fixture event missing on repeated poll'
			[[ "$first_identity" == "$next_identity" ]] || die 'fixture event identity or time changed across repeated polls'
		fi
	}
	# In 24.10, switch only a disposable guest's log_file and restore the
	# complete config with a verified backup even if a later assertion fails.
	if [[ "$RELEASE" == 24.10.* ]]; then
		SYSTEM_STAGED_CHANGES="$(ssh_guest 'uci -q changes system')" || die 'cannot check guest system staged changes'
		[[ -z "$SYSTEM_STAGED_CHANGES" ]] || die 'guest has staged system changes'
		SYSTEM_BACKUP_CANDIDATE="$(ssh_guest 'mktemp /tmp/fwlive-acl-system.XXXXXX')"
		ssh_guest "cp /etc/config/system '$SYSTEM_BACKUP_CANDIDATE' && test -s '$SYSTEM_BACKUP_CANDIDATE'" || die 'cannot back up guest system config'
		SYSTEM_BACKUP_SHA256="$(guest_sha256 "$SYSTEM_BACKUP_CANDIDATE")"
		[[ "$SYSTEM_BACKUP_SHA256" =~ ^[[:xdigit:]]{64}$ ]] || die 'invalid system backup hash'
		SYSTEM_BACKUP="$SYSTEM_BACKUP_CANDIDATE"
		STOCK_LOG_FILE="$(ssh_guest 'mktemp /tmp/fwlive-acl-log.XXXXXX')"
		ssh_guest "test ! -e '$STOCK_LOG_FILE.missing' && test ! -L '$STOCK_LOG_FILE.missing'" || die 'temporary missing-file path already exists'
		ssh_guest "uci set system.@system[0].log_file='$STOCK_LOG_FILE.missing'; uci commit system"
	fi
	[[ "$(cgi_log "$STOCK_SID")" == 200 ]] || die 'stock System Log CGI command failed'
	grep -Fq "$LIVE_MARK" "$WORK_CGI" || die 'stock System Log did not expose the live marker'
	[[ "$(cgi_log "$STOCK_LOG_SID")" == 200 ]] || die 'System Log-only session cannot run stock CGI'
	grep -Fq "$LIVE_MARK" "$WORK_CGI" || die 'System Log-only CGI did not expose the live marker'
	assert_cgi_denied() {
		local sid="$1" denial="$2" description="$3" status
		status="$(cgi_log "$sid")" || die "$description CGI request failed before an HTTP response"
		[[ "$status" == 403 ]] || die "$description CGI denial returned HTTP $status, expected 403"
		grep -Fq "$denial" "$WORK_CGI" || die "$description CGI denial did not report: $denial"
	}
	assert_cgi_denied "$GRANT_SID" 'Exec permission denied' 'app-only'
	assert_cgi_denied "$PARTIAL_FILE_SID" 'Exec permission denied' 'file-only'
	assert_cgi_denied "$PARTIAL_CGI_SID" 'Access to command denied by ACL' 'CGI-only'
	check_stock_poll "$LIVE_MARK"
	if [[ "$RELEASE" == 24.10.* ]]; then
		ssh_guest "printf '%s\n' 'Sat Dec  5 00:00:01 2026 kern.warning kernel: $FILE_MARK: IN=wan OUT= SRC=192.0.2.11 DST=198.51.100.11 PROTO=TCP' > '$STOCK_LOG_FILE'; uci set system.@system[0].log_file='$STOCK_LOG_FILE'; uci commit system"
		[[ "$(cgi_log "$STOCK_SID")" == 200 ]] || die 'stock System Log CGI failed with configured file'
		grep -Fq "$FILE_MARK" "$WORK_CGI" || die 'configured file marker missing from stock System Log'
		if grep -Fq "$LIVE_MARK" "$WORK_CGI"; then die 'stock System Log unexpectedly exposed live marker while file configured'; fi
		check_stock_poll "$FILE_MARK" "$LIVE_MARK"
		ssh_guest ": > '$STOCK_LOG_FILE'"
		[[ "$(cgi_log "$STOCK_SID")" == 200 && ! -s "$WORK_CGI" ]] || die 'stock CGI did not honor an empty configured file'
		EMPTY_POLL="$(call_fwlive "$STOCK_SID" poll)"
		if [[ "$STOCK_EXPECT" == deny ]]; then
			jq -e '.result[0] == 0 and .result[1] == {log:[],error:"poll_access_denied"}' <<<"$EMPTY_POLL" >/dev/null || die 'pre-fix empty-file poll should be denied'
		else
			jq -e '.result[0] == 0 and .result[1].log == [] and (.result[1] | has("error") | not)' <<<"$EMPTY_POLL" >/dev/null || die "empty configured file must yield an empty poll: $EMPTY_POLL"
		fi
		ROTATED_MARK="FWLIVE_ACL_ROTATED_${RANDOM}${RANDOM}"
		ssh_guest "mv '$STOCK_LOG_FILE' '$STOCK_LOG_FILE.old'; printf '%s\n' 'Sat Dec  5 00:00:02 2026 kern.warning kernel: $ROTATED_MARK: IN=wan OUT= SRC=192.0.2.12 DST=198.51.100.12 PROTO=TCP' > '$STOCK_LOG_FILE'"
		[[ "$(cgi_log "$STOCK_SID")" == 200 ]] || die 'stock CGI failed after log rotation'
		grep -Fq "$ROTATED_MARK" "$WORK_CGI" || die 'stock CGI did not read rotated file'
		check_stock_poll "$ROTATED_MARK" "$LIVE_MARK"
	fi
	ok 'stock System Log roles and source-specific polling verified'
fi

ok "authenticated session ACL boundary verified; cleanup will verify guest state"
