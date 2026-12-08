#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright 2026 Lucas Albers <lucas.b.albers@gmail.com>
#
# Source-contract / static wiring checks for the installed-session ACL smoke
# helper (syntax, ShellCheck, --help, grep pins on helper source). The guest
# HTTP/rpcd ACL run remains manual/lab evidence; this test must not be read
# as proof that rpcd enforced the ACL over HTTP.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/qemu-acl-session-smoke.sh"

[[ -x "$SCRIPT" ]] || { echo "ACL session helper is not executable" >&2; exit 1; }
bash -n "$SCRIPT"
shellcheck --severity=warning "$SCRIPT"
"$SCRIPT" --help >/dev/null

grep -Fq 'http://${HOST}:${HTTP_PORT}/ubus' "$SCRIPT" \
	|| { echo "helper must exercise the HTTP ubus endpoint" >&2; exit 1; }
grep -Fq 'luci-app-fwlive' "$SCRIPT" \
	|| { echo "helper must assign the shipped ACL group" >&2; exit 1; }
grep -Fq 'assert_denied' "$SCRIPT" \
	|| { echo "helper must assert the no-grant session" >&2; exit 1; }
for method in logging_status rules poll resolve enable_wan_logging disable_wan_logging; do
	grep -Fq "$method" "$SCRIPT" \
		|| { echo "helper must cover fwlive.$method" >&2; exit 1; }
done
grep -Fq 'call_object "$GRANT_SID" log read' "$SCRIPT" \
	|| { echo "helper must prove the granted session cannot call log.read" >&2; exit 1; }
grep -Fq 'luci-base' "$SCRIPT" \
	|| { echo "helper must grant luci-base on the deny session" >&2; exit 1; }
grep -Fq 'file list' "$SCRIPT" \
	|| { echo "helper must exercise the deny session luci-base grant" >&2; exit 1; }
grep -Fq -- '-32002' "$SCRIPT" \
	|| { echo "helper must pin the JSON-RPC Access denied code" >&2; exit 1; }
grep -Fq 'cleanup_guest' "$SCRIPT" \
	|| { echo "helper must restore the guest rpcd config" >&2; exit 1; }
for pin in \
	'SYSTEM_STAGED_CHANGES="$(ssh_guest' \
	'cannot check guest system staged changes' \
	'status="$(cgi_log "$sid")" || die' \
	'expected 403' \
	'grep -Fq "$denial" "$WORK_CGI"' \
	'assert_cgi_denied "$GRANT_SID"' \
	'assert_cgi_denied "$PARTIAL_FILE_SID"' \
	'assert_cgi_denied "$PARTIAL_CGI_SID"'; do
	grep -Fq "$pin" "$SCRIPT" || { echo "helper missing failure-specific CGI contract: $pin" >&2; exit 1; }
done

# Pin the stock-role matrix and the actual poll assertions. These are source
# contracts for the opt-in guest run, not evidence of HTTP enforcement.
for pin in \
	"uci add_list rpcd.\$section.read='luci-mod-status-logs'" \
	'add_login "${GRANT_USER}-stock" stock-both' \
	'add_login "${GRANT_USER}-stock-logs" stock-logs' \
	'add_login "${GRANT_USER}-partial-file" partial-file' \
	'add_login "${GRANT_USER}-partial-cgi" partial-cgi' \
	'POLL_DENIAL="$(call_fwlive "$GRANT_SID" poll)"' \
	"fwlive-only session must receive an empty poll denial" \
	'assert_denied "stock logs only: fwlive.poll" "$(call_fwlive "$STOCK_LOG_SID" poll)"' \
	'for partial_sid in "$PARTIAL_FILE_SID" "$PARTIAL_CGI_SID"; do' \
	'partial_poll="$(call_fwlive "$partial_sid" poll)"' \
	'partial stock capability must not authorize polling' \
	'error:"poll_access_denied"' \
	'result="$(call_fwlive "$STOCK_SID" poll)"' \
	'stock poll did not return authorized marker' \
	'stock poll returned unauthorized source marker' \
	'check_stock_poll "$LIVE_MARK"' \
	'check_stock_poll "$FILE_MARK" "$LIVE_MARK"'; do
	grep -Fq "$pin" "$SCRIPT" || { echo "helper missing stock-role contract: $pin" >&2; exit 1; }
done
for pin in \
	'SYSTEM_STAGED_CHANGES="$(ssh_guest '\''uci -q changes system'\'')" || die' \
	'assert_cgi_denied "$GRANT_SID" '\''Exec permission denied'\''' \
	'assert_cgi_denied "$PARTIAL_FILE_SID" '\''Exec permission denied'\''' \
	'assert_cgi_denied "$PARTIAL_CGI_SID" '\''Access to command denied by ACL'\''' \
	'expected 403'; do
	grep -Fq "$pin" "$SCRIPT" || { echo "helper missing fail-closed session contract: $pin" >&2; exit 1; }
done

echo "qemu ACL session helper source-contract checks passed"
