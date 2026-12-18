#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Offline tests for persisted head state, queue order and bot reply selection.
# These variables and failure stubs are consumed by dynamically sourced helpers.
# shellcheck disable=SC2034,SC2329
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script="$root/scripts/coderabbit-pr-watch.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
STATE_FILE="$work/state"
WATCH_REPOS='test/one test/two'
REPO=test/one
BOT='coderabbitai[bot]'
CODERABBIT_RATE_LIMIT_ROTATE_AFTER=2
CODERABBIT_WATCH_AUTO=1
CODERABBIT_WATCH_MIN=2
CODERABBIT_WATCH_EXTRA='1 3'
CODERABBIT_WATCH_PRIORITY_PRS='3 2 3'
log() { :; }
# Source only definitions. No cache setup, lock acquisition, or polling loop.
# shellcheck source=/dev/null
source <(sed -n '/^repo_slug()/,/^parse_quota_minutes()/ { /^parse_quota_minutes()/!p; }
	/^body_indicates_limited()/,/^}/p; /^body_indicates_available()/,/^}/p' "$script")

fail() { echo "FAIL: $*" >&2; exit 1; }
check() { [[ "$1" == "$2" ]] || fail "expected '$2', got '$1'"; }
oid() { printf '%040d' "$1"; }
# Reject all unexpected commands, including any real GitHub mutation.
gh() {
	local endpoint='' query='' arg
	if [[ "$1 $2" == 'pr view' ]]; then
		[[ "$3" != 6 ]] || return 1
		oid "$3"
		return
	fi
	[[ "$1" == api && " $* " == *' --paginate '* ]] || return 1
	for arg in "$@"; do
		case "$arg" in
			repos/*) endpoint=$arg ;;
		esac
	done
	query=${!#}
	case "$endpoint" in
		*/pulls\?*)
			jq -r "$query" <<< '[{"number":3},{"number":2},{"number":1}]'
			[[ "$discovery" == ok ]] || return 1
			jq -r "$query" <<< '[{"number":5},{"number":4}]' ;;
		*/pulls/5/reviews)
			# A matching first page cannot hide a failed second page.
			printf '[{"id":5,"state":"COMMENTED","user":{"login":"%s"},"commit_id":"%s"}]' "$BOT" "$(oid 5)" | jq -r "$query"
			return 1 ;;
		*/pulls/*/reviews)
			# Wrong author, state and SHA all remain pending.
			jq -rn --arg head "$(oid 2)" --arg bot "$BOT" '[
				{id:1,state:"COMMENTED",user:{login:"other"},commit_id:$head},
				{id:2,state:"APPROVED",user:{login:$bot},commit_id:$head},
				{id:3,state:"COMMENTED",user:{login:$bot},commit_id:"old"}
			]' | jq -r "$query"
			printf '[{"id":4,"state":"COMMENTED","user":{"login":"%s"},"commit_id":"%s"}]' "$BOT" "$(oid 4)" | jq -r "$query" ;;
		*/issues/1/comments)
			jq -r "$query" <<< '[]'
			jq -r "$query" "$work/comments"
			[[ ${partial_comments:-0} == 0 ]] ;;
		*/issues/2/comments|*/issues/3/comments)
			[[ ${comments_unavailable:-0} == 0 ]] || return 1
			jq -r "$query" <<< '[]' ;;
		*) return 1 ;;
	esac
}

: >"$STATE_FILE"
chmod 600 "$STATE_FILE"
payload=$'scope\t100\t2026-01-01T00:00:00Z\tnote=one\\ntwo'
state_set other_key keep key first quota_scan_v2 "$payload"
state_set key second
check "$(state_get key)" second
check "$(state_get other_key)" keep
check "$(state_get quota_scan_v2)" "$payload"
check "$(stat -c %a "$STATE_FILE")" 600
cp "$STATE_FILE" "$work/before"
for stage in awk printf mv; do
	(
		case "$stage" in
			awk) awk() { return 2; } ;;
			printf) printf() { return 1; } ;;
			mv) mv() { return 1; } ;;
		esac
		if state_set key broken; then fail "ignored failed $stage"; fi
	)
	cmp "$STATE_FILE" "$work/before"
done

echo '[]' >"$work/comments"
discovery=failed
if refresh_watch_prs; then fail 'partial discovery'; fi
check "$PRS" ''
discovery=ok
refresh_watch_prs
check "$PRS" '1 2 3 4 5'
REPO=test/two
refresh_watch_prs
check "$PRS" '2 3 4 5'
REPO=test/one
mark_triggered 3 "$(oid 3)" 2026-01-01T01:00:00Z
mark_triggered 2 "$(oid 2)" 2026-01-01T02:00:00Z
state_set "$(state_key_rate_streak 3 "$(oid 3)")" 2
PRS='6 5 4 3 2 1'
check "$(pending_prs)" $'2\n1\n3'
state_set "$(state_key_rate_streak 2 "$(oid 2)")" 2
check "$(pending_prs)" $'1\n3\n2'
PRS='6 3 2'
check "$(pending_prs)" $'3\n2'
PRS='6 5 4'
rc=0
pending=$(pending_prs) || rc=$?
check "$rc" 2
check "$pending" ''
PRS=4
pending=$(pending_prs)
check "$pending" ''

cat >"$work/comments" <<'JSON'
[
 {"user":{"login":"coderabbitai[bot]"},"created_at":"2025-01-01T00:00:00Z","updated_at":"2026-01-01T01:00:00Z","body":"Already reviewed the last commit."},
 {"user":{"login":"coderabbitai[bot]"},"created_at":"2026-01-01T00:00:00Z","body":"Review limit reached. Next included review available in 43 minutes."},
 {"user":{"login":"coderabbitai[bot]"},"created_at":"2026-01-01T02:00:00Z","body":"Reviews are available now."},
 {"user":{"login":"other"},"created_at":"2026-01-01T03:00:00Z","body":"Review limit reached."}
]
JSON
check "$(latest_bot_marker_since 1 2026-01-01T00:00:00Z)" already_reviewed
check "$(latest_bot_marker_since 1 2026-01-01T01:00:01Z)" none
check "$(latest_bot_comment_since 1 2026-01-01T01:00:01Z)" 'Reviews are available now.'
check "$(bot_marker_from_body 'Review limit reached. Next included review available in 43 minutes.')" rate_limit
comments_unavailable=1
if latest_bot_marker_since 2 ''; then fail 'ignored comment read error'; fi
echo 'coderabbit-pr-watch queue OK'

# Condensed form of #1657. The two complete SHAs and the clean status must
# appear in the same trusted summary, even across a paginated response.
head=$(oid 1)
summary="<!-- coderabbit-ai-generated:v1 -->

<!-- This is an auto-generated comment: summarize by coderabbit.ai -->
<!-- recent_review_status_start -->

No actionable comments were generated in the recent review.

<!-- recent_review_status_end -->
<!-- final_review_risk_start -->
<!-- final_review_risk_coverage:{\"sourceCommitId\":\"$head\",\"coveredCommitId\":\"$head\",\"kind\":\"reviewed\"} -->
<!-- final_review_risk_end -->"
summary_fixture() {
	jq -n --arg body "$1" --arg login "${2:-$BOT}" --arg kind "${3:-Bot}" \
		'[{user:{login:$login,type:$kind},body:$body}]' >"$work/comments"
}
completion() {
	local rc=0
	pr_complete 1 "$head" || rc=$?
	check "$rc" "$1"
}
summary_fixture "$summary"
completion 0
summary_fixture "${summary//$'\n'/$'\r\n'}"
completion 0
stack=$'<!-- review_stack_entry_start -->\nlink\n<!-- review_stack_entry_end -->\n'
summary_fixture "${summary/<!-- recent_review_status_start/${stack}<!-- recent_review_status_start}"
completion 0
# The review of #1660 discussed the field names in prose below real markers.
summary_fixture "$summary"$'\nChecks the `final_review_risk_coverage` marker inside `final_review_risk_start` and `final_review_risk_end`. See recent_review_status_start.'
completion 0
summary_fixture "$summary"$'\n> <!-- final_review_risk_coverage:{} -->'
completion 1
summary_fixture "$summary" other
completion 1
summary_fixture "$summary" "$BOT" User
completion 1
for body in "quoted $summary" "${summary/No actionable/Review skipped. No actionable}" \
	"${summary/No actionable/Review limit reached. No actionable}" \
	"${summary/No actionable/Three actionable}" "${summary/reviewed/skipped}" \
	"${summary/$head/$(oid 9)}" "${summary//$head/short}" \
	"${summary/coveredCommitId/oldCommitId}" "${summary/coverage:\{/coverage:bad}" \
	"${summary/final_review_risk_end/unclosed}" "$summary"$'\n'"$summary"; do
	summary_fixture "$body"
	completion 1
done
summary_fixture "${summary/coveredCommitId\":\"$head/coveredCommitId\":\"$(oid 9)}"
completion 1
summary_fixture "$summary"
jq '. + .' "$work/comments" >"$work/duplicate"
mv "$work/duplicate" "$work/comments"
completion 1
summary_fixture "$summary"
partial_comments=1
completion 2
partial_comments=0
echo 'coderabbit-pr-watch clean summaries OK'
