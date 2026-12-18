#!/usr/bin/env bash
# shellcheck shell=bash
# CodeRabbit PR watch — spend at most one review slot per hour across configured
# repos, trigger @coderabbitai review (or full review when needed), optional Ready.
#
# Policy alignment: matches docs/developer/coderabbit.md and .cursor/rules
# (require current-head review evidence, never CI alone).
#
# Quota: plan allowance is a shared rolling cap (~1/hr on Free). @coderabbitai
# rate limit does not consume a review; @coderabbitai review / full review do.
#
# Usage:
#   ./scripts/coderabbit-pr-watch.sh              # auto open PRs; rescan forever
#   ./scripts/coderabbit-pr-watch.sh --once       # single iteration
#   CODERABBIT_WATCH_REPOS="owner/a owner/b"      # default: fwlive then usrmanage
#   CODERABBIT_WATCH_PRIORITY_PRS="1513 1512"   # optional short-term boost (see below)
#   CODERABBIT_WATCH_AUTO=0 CODERABBIT_WATCH_PRS="1 2"  # fixed list on primary repo
#   CODERABBIT_WATCH_MIN=1393                     # skip older open PR numbers
#
# Repo order: each hourly slot goes to the first repo in WATCH_REPOS that still
# has PRs without a COMMENTED review on the current head.
#
# State: $XDG_CACHE_HOME/fwlive/coderabbit-pr-watch.state (keys namespaced per repo).
# Log:   stderr only (stdout is parsed as PR numbers by pending_prs callers).
#
# --- Completion gate (strict) ---
# Accept a formal COMMENTED review or the bot’s clean summary covering the
# full current SHA. A check result or skip message alone is insufficient.
#
# Owner: docs/developer/coderabbit.md (watch script subsection).

set -euo pipefail

export GH_NO_UPDATE_NOTIFIER=1
export GH_INTEGRATION_HINTS=false

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

WATCH_REPOS="${CODERABBIT_WATCH_REPOS:-lucas-albers-lz4/fwlive lucas-albers-lz4/usrmanage}"
REPO=""
BOT="coderabbitai[bot]"
CODERABBIT_WATCH_AUTO="${CODERABBIT_WATCH_AUTO:-1}"
CODERABBIT_WATCH_FOREVER="${CODERABBIT_WATCH_FOREVER:-1}"
CODERABBIT_WATCH_EXTRA="${CODERABBIT_WATCH_PRS:-}"
CODERABBIT_WATCH_MIN="${CODERABBIT_WATCH_MIN:-}"
CODERABBIT_WATCH_PRIORITY_PRS="${CODERABBIT_WATCH_PRIORITY_PRS:-}"
PRS=""
POLL_SECS="${CODERABBIT_WATCH_POLL_SECS:-300}"
ROUND_WAIT_SECS="${CODERABBIT_ROUND_WAIT_SECS:-600}"
PROBE_WAIT_SECS="${CODERABBIT_PROBE_WAIT_SECS:-120}"
QUOTA_SCAN_CACHE_SECS="${CODERABBIT_QUOTA_SCAN_CACHE_SECS:-300}"
# Rolling review allowance (~1/hr on this plan); used when bot text has no clock.
REVIEW_PERIOD_MINS="${CODERABBIT_REVIEW_PERIOD_MINS:-60}"
SLOT_GRACE_SECS="${CODERABBIT_SLOT_GRACE_SECS:-90}"
STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/fwlive"
STATE_FILE="${STATE_DIR}/coderabbit-pr-watch.state"
LOCK_FILE="${STATE_DIR}/coderabbit-pr-watch.lock"
ONCE=0


# All status to stderr so command substitutions (pending_prs) stay clean.
log() {
	printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2
}

repo_slug() {
	echo "${REPO//\//--}"
}

watch_primary_repo() {
	echo "$WATCH_REPOS" | awk '{print $1}'
}

state_key_triggered() {
	printf 'triggered:%s:%s:%s' "$(repo_slug)" "$1" "$2"
}

state_key_triggered_at() {
	printf 'triggered_at:%s:%s:%s' "$(repo_slug)" "$1" "$2"
}

state_key_rate_streak() {
	printf 'rate_streak:%s:%s:%s' "$(repo_slug)" "$1" "$2"
}

# Consecutive rate-limit bot replies without COMMENTED on this head → rot=1 in
# deferred sort and excluded from CODERABBIT_WATCH_PRIORITY_PRS boost.
RATE_LIMIT_ROTATE_AFTER="${CODERABBIT_RATE_LIMIT_ROTATE_AFTER:-2}"

rate_limit_streak() {
	local n
	n="$(state_get "$(state_key_rate_streak "$1" "$2")")" || return 2
	if [[ ! "$n" =~ ^[0-9]+$ ]]; then
		echo 0
		return 0
	fi
	echo "$n"
}

clear_rate_streak() {
	state_set "$(state_key_rate_streak "$1" "$2")" "0"
}

bump_rate_limit_streak() {
	local pr="$1" head="$2" n
	n="$(rate_limit_streak "$pr" "$head")" || return 2
	n=$((n + 1))
	state_set "$(state_key_rate_streak "$pr" "$head")" "$n" || return 2
	echo "$n"
}

# Bash uses dynamic scope here. Include time spent inside paginated gh
# requests in the caller's probe or review deadline.
gh() {
	local remaining
	if [[ -n ${WATCH_DEADLINE:-} ]]; then
		remaining=$((WATCH_DEADLINE - SECONDS))
		(( remaining > 0 )) || return 124
		command timeout -k 1 "${remaining}s" gh "$@"
	else
		command gh "$@"
	fi
}

state_get() {
	awk -v key="$1=" 'index($0,key)==1 {value=substr($0,length(key)+1)} END {print value}' "$STATE_FILE"
}

# Replace one or more key/value pairs in a single rename. Keep the old
# file intact on any failed read, write, permission change or rename.
state_set() (
	local tmp key value keys='' updates=''
	[[ -f "$STATE_FILE" && ! -L "$STATE_FILE" && $# -gt 0 && $(( $# % 2 )) == 0 ]] || return 2
	while (( $# )); do
		key=$1 value=$2
		shift 2
		[[ "$key" =~ ^[A-Za-z0-9._:-]+$ && "$value" != *$'\n'* ]] || return 2
		keys+="$key "
		updates+="$key=$value"$'\n'
	done
	tmp=$(mktemp "$STATE_FILE.XXXXXX") || return 2
	trap 'rm -f "$tmp"' EXIT
	awk -F= -v keys="$keys" '
		BEGIN { n=split(keys, list, " "); for(i=1; i<=n; i++) replace[list[i]]=1 }
		!($1 in replace)
	' "$STATE_FILE" >"$tmp" || return 2
	printf '%s' "$updates" >>"$tmp" || return 2
	chmod --reference="$STATE_FILE" "$tmp" || return 2
	mv -f "$tmp" "$STATE_FILE" || return 2
	trap - EXIT
)

discover_open_prs() {
	gh api --paginate "repos/${REPO}/pulls?state=open&per_page=100" --jq '.[].number'
}

refresh_watch_prs() {
	local n discovered min="$CODERABBIT_WATCH_MIN"
	local -a merged=()
	PRS=''
	if [[ "$CODERABBIT_WATCH_AUTO" == 1 ]]; then
		discovered=$(discover_open_prs) || return 2
		while IFS= read -r n; do
			[[ -n "$n" ]] || continue
			[[ "$n" =~ ^[1-9][0-9]*$ ]] || return 2
			[[ -z "$min" || "$n" -ge "$min" ]] || continue
			merged+=("$n")
		done <<<"$discovered"
	fi
	if [[ "$REPO" == "$(watch_primary_repo)" ]]; then
		for n in $CODERABBIT_WATCH_EXTRA; do
			[[ "$n" =~ ^[1-9][0-9]*$ ]] || return 2
			merged+=("$n")
		done
	fi
	if (( ${#merged[@]} )); then
		PRS=$(printf '%s\n' "${merged[@]}" | sort -nu | paste -sd ' ' -) || return 2
	fi
	return 0
}

pr_head() {
	local oid
	oid=$(gh pr view "$1" --repo "$REPO" --json headRefOid,state -q 'if .state=="OPEN" then .headRefOid elif .state=="CLOSED" or .state=="MERGED" then "closed" else "" end') || return 2
	[[ $oid == closed || "$oid" =~ ^[a-fA-F0-9]{40}$ ]] || return 2
	printf '%s\n' "$oid"
}

# Capture every page, including its exit status. An incomplete response is
# unknown, even if an earlier page contained a matching review.
head_has_commented_review() {
	local pr="$1" head="$2" ids
	ids=$(gh api --paginate "repos/${REPO}/pulls/${pr}/reviews" \
		--jq ".[] | select(.user.login==\"${BOT}\" and .state==\"COMMENTED\" and .commit_id==\"${head}\") | .id") || return 2
	if [[ -n "$ids" ]]; then
		echo true
	else
		echo false
	fi
}

# Clean rounds may update the walkthrough without submitting a formal review.
# Accept one complete bot envelope, never a badge, quoted text or a bare SHA.
head_has_clean_summary() {
	local pr=$1 head=$2 signals
	# shellcheck disable=SC2016 # $body, $lines and $coverage belong to jq.
	signals=$(gh api --paginate "repos/${REPO}/issues/${pr}/comments" --jq '
		.[] | select(.user.login == "'"$BOT"'" and .user.type == "Bot")
		| (.body // "" | gsub("\r\n"; "\n")) as $body
		| select($body | startswith("<!-- coderabbit-ai-generated:v1 -->\n\n<!-- This is an auto-generated comment: summarize by coderabbit.ai -->\n"))
		| ($body | split("\n") | map(select(length > 0))) as $lines
		| "<!-- final_review_risk_coverage:" as $prefix
		| ($lines | map(select(contains($prefix)))) as $markers
		| ($markers[0] // "") as $marker
		| (try ($marker | ltrimstr($prefix) | rtrimstr(" -->") | fromjson) catch null) as $coverage
		| (if $lines[2] == "<!-- review_stack_entry_start -->"
			then ($lines | index("<!-- review_stack_entry_end -->") // -1) + 1
			else 2 end) as $start
		| if $lines[$start:$start+3] == [
			"<!-- recent_review_status_start -->",
			"No actionable comments were generated in the recent review.",
			"<!-- recent_review_status_end -->"
		] and ($body | split("<!-- recent_review_status_") | length) == 3
		and ($markers | length) == 1 and ($marker | startswith($prefix) and endswith(" -->"))
		and ($body | split("<!-- final_review_risk_start -->") | length) == 2
		and ($body | split("<!-- final_review_risk_end -->") | length) == 2
		and ($lines | index("<!-- final_review_risk_start -->")) != null
		and ($lines | index("<!-- final_review_risk_start -->") < index($marker) and
			index($marker) < index("<!-- final_review_risk_end -->"))
		and ($coverage | type) == "object"
		and $coverage.kind == "reviewed"
		and $coverage.sourceCommitId == "'"$head"'"
		and $coverage.coveredCommitId == "'"$head"'"
		then "clean" else "unknown" end') || return 2
	[[ $signals == clean ]]
}

iso_to_epoch() {
	date -d "$1" +%s 2>/dev/null || date -ju -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null || echo 0
}

bot_marker_from_body() {
	local body="$1"
	if [[ -z "$body" || "$body" == null ]]; then
		echo none
	elif body_indicates_limited "$body"; then
		echo rate_limit
	elif grep -qi 'already reviewed the last commit' <<<"$body"; then
		echo already_reviewed
	elif grep -qiE 'skip review|review skipped' <<<"$body"; then
		echo skip
	elif grep -qiE 'review command invocation|review in progress' <<<"$body"; then
		echo invocation
	else
		echo other
	fi
}

# A summary can be edited in place. Compare UTC update times, not the
# creation order returned by GitHub. Retain TSV escaping for multiline text.
latest_bot_comment_since() {
	local pr="$1" since="${2:-}" mode="${3:-}" rows at body newest='' selected=''
	rows=$(gh api "repos/${REPO}/issues/${pr}/comments" --paginate \
		--jq '.[] | select(.user.login=="'"${BOT}"'") | [(.updated_at // .created_at),.body] | @tsv') || return 2
	while IFS=$'\t' read -r at body; do
		[[ -n "$body" && "$at" != "" ]] || continue
		[[ "$at" < "$since" || "$at" < "$newest" ]] && continue
		if [[ "$mode" == review ]]; then
			# Probe replies are independent of the preceding review command.
			if body_indicates_available "$body" || grep -qiE 'check your (CodeRabbit )?review quota|includes PR reviews subject to' <<<"$body"; then
				continue
			fi
			if ! body_indicates_limited "$body" && grep -qiE 'review quota|@coderabbitai rate limit' <<<"$body"; then
				continue
			fi
		fi
		newest=$at
		selected=$body
	done <<<"$rows"
	printf '%s' "$selected"
}

latest_bot_marker_since() {
	local body
	body=$(latest_bot_comment_since "$1" "$2" review) || return 2
	bot_marker_from_body "$body"
}

already_triggered_for_head() {
	local status
	status=$(state_get "$(state_key_triggered "$1" "$2")") || return 2
	[[ "$status" == 1 ]]
}

mark_triggered() {
	local pr="$1" head="$2" at="${3:-}"
	[[ -n "$at" ]] || at=$(date -u +%Y-%m-%dT%H:%M:%SZ) || return 2
	state_set "$(state_key_triggered "$pr" "$head")" 1 "$(state_key_triggered_at "$pr" "$head")" "$at" \
		"attempts:$(repo_slug):$pr:$head" "${4:-1}"
}

# Return 0 for complete, 1 for pending, 2 for an unreadable result.
pr_complete() {
	local reviewed streak
	reviewed=$(head_has_commented_review "$1" "$2") || return 2
	if [[ "$reviewed" != true ]]; then
		head_has_clean_summary "$1" "$2" || return $?
	fi
	streak=$(rate_limit_streak "$1" "$2") || return 2
	if (( streak )); then
		clear_rate_streak "$1" "$2" || return 2
	fi
	return 0
}

# Look up the summary only without a formal match. Sort priority, fresh, deferred,
# then rotated. For rotated PRs ignore priority and retry the oldest first.
pending_prs() {
	local quiet="${1:-0}" pr head rc streak at group rank p attempts errors=0
	local -a rows=()
	for pr in $PRS; do
		if ! head=$(pr_head "$pr"); then
			log "WARN: $REPO PR #$pr: cannot read head"
			errors=1
			continue
		fi
		[[ $head != closed ]] || continue
		if pr_complete "$pr" "$head"; then
			[[ "$quiet" == 1 ]] || log "$REPO PR #$pr (${head:0:8}) reviewed"
			continue
		else
			rc=$?
			if [[ "$rc" != 1 ]]; then
				log "WARN: $REPO PR #$pr: cannot verify review status"
				errors=1
				continue
			fi
		fi
		attempts=$(state_get "attempts:$(repo_slug):$pr:$head") || return 2
		if [[ $attempts == ready || $attempts == 3 ]]; then
			log "$REPO #$pr still pending after $attempts, operator review needed"
			errors=1
			continue
		fi
		streak=$(rate_limit_streak "$pr" "$head") || return 2
		group=1 rank=0 at=''
		if already_triggered_for_head "$pr" "$head"; then
			group=2
			at=$(state_get "$(state_key_triggered_at "$pr" "$head")") || return 2
		else
			rc=$?
			[[ "$rc" == 1 ]] || return 2
		fi
		if (( streak >= RATE_LIMIT_ROTATE_AFTER )); then
			group=3
		else
			for p in $CODERABBIT_WATCH_PRIORITY_PRS; do
				if [[ "$p" == "$pr" ]]; then
					group=0
					break
				fi
				rank=$((rank + 1))
			done
		fi
		[[ "$at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || at='1970-01-01T00:00:00Z'
		rows+=("$group $rank $at $pr")
	done
	if (( ${#rows[@]} )); then
		printf '%s\n' "${rows[@]}" | LC_ALL=C sort -k1,1n -k2,2n -k3,3 -k4,4n | cut -d' ' -f4 || return 2
	elif (( errors )); then
		return 2
	fi
	return 0
}

parse_quota_minutes() {
	local body="${1,,}" n
	local hint='(next included review available in|more reviews will be available in)[[:space:]]+([0-9]{1,6})[[:space:]]+(minute|hour)'
	if [[ "$body" =~ $hint ]]; then
		n=$((10#${BASH_REMATCH[2]}))
		if [[ "${BASH_REMATCH[3]}" == hour ]]; then n=$((n * 60)); fi
		# Even "0 minutes" is a refusal until a probe confirms availability.
		echo $((n > 0 ? n : 1))
	elif body_indicates_limited "$body"; then
		echo "$REVIEW_PERIOD_MINS"
	else
		echo 0
	fi
}

# Availability replies also link to "rate limits". Match actual refusals
# and wait hints, not the link or the echoed @coderabbitai command.
body_indicates_limited() {
	local body="${1,,}"
	local refusal='review limit reached|rate[- ]limit(ed| reached| exceeded)|no reviews (are )?available'
	[[ "$body" =~ $refusal || "$body" == *"more reviews will be available in"* ||
		"$body" == *"next included review available in"* ]]
}

body_indicates_available() {
	local body="${1,,}"
	local available='reviews are available now|you have ([1-9][0-9]* )?reviews? available'
	[[ "$body" =~ $available ]] && ! body_indicates_limited "$body"
}

last_review_slot_epoch() {
	local line val epoch=0 at
	[[ -r "$STATE_FILE" ]] || return 1
	while IFS= read -r line; do
		[[ "$line" =~ ^triggered_at: ]] || continue
		val="${line#*=}"
		at="$(iso_to_epoch "$val")" || return 1
		[[ "$at" =~ ^[1-9][0-9]*$ ]] || return 1
		if (( at > epoch )); then epoch=$at; fi
	done <"$STATE_FILE"
	echo "$epoch"
}

cadence_minutes_remaining() {
	local last now wait
	last="$(last_review_slot_epoch)" || return 1
	now="$(date -u +%s)" || return 1
	wait=$((last + REVIEW_PERIOD_MINS * 60 - now))
	echo $((wait > 0 ? (wait + 59) / 60 : 0))
}

# Max of bot rate-limit text (any watched PR) and local time since last trigger.
effective_minutes_remaining() {
	local from_bot from_cadence
	from_bot="$(quota_minutes_remaining)" || return 1
	from_cadence="$(cadence_minutes_remaining)" || return 1
	echo $((from_bot > from_cadence ? from_bot : from_cadence))
}

invalidate_quota_cache() {
	state_set quota_scan_v2 ""
}

newest_rate_limit_row() {
	local REPO PRS pr rows at body best_at="" best="" scope cache cached_scope cached_at now
	# One state entry stores either a complete row or a successful empty scan.
	# Include selection settings so a fixed PR list cannot inherit another scan.
	printf -v scope '%q ' "$WATCH_REPOS" "$CODERABBIT_WATCH_AUTO" "$CODERABBIT_WATCH_MIN" "$CODERABBIT_WATCH_EXTRA"
	cache="$(state_get quota_scan_v2)" || return 1
	now="$(date -u +%s)" || return 1
	IFS=$'\t' read -r cached_scope cached_at best_at best <<<"$cache"
	if [[ "$cached_scope" == "$scope" && "$cached_at" =~ ^[1-9][0-9]*$ ]] &&
		(( now >= cached_at && now - cached_at < QUOTA_SCAN_CACHE_SECS )); then
		if [[ -n "$best_at" ]]; then printf '%s\t%s\n' "$best_at" "$best"; fi
		return 0
	fi

	best_at=""
	best=""
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs || return 1
		for pr in $PRS; do
			rows="$(gh api "repos/${REPO}/issues/${pr}/comments" --paginate \
				--jq '.[] | select(.user.login=="'"${BOT}"'") | [(.updated_at // .created_at),.body] | @tsv')" || return 1
			while IFS=$'\t' read -r at body; do
				[[ -n "$at" && "$at" > "$best_at" ]] || continue
				body_indicates_limited "$body" || continue
				best="$body"
				best_at="$at"
			done <<<"$rows"
		done
	done
	# @tsv escapes tabs, line breaks and backslashes within a comment.
	state_set quota_scan_v2 "$scope"$'\t'"$now"$'\t'"$best_at"$'\t'"$best" || return 1
	if [[ -n "$best_at" ]]; then printf '%s\t%s\n' "$best_at" "$best"; fi
}

newest_rate_limit_body() {
	newest_rate_limit_row | cut -f2-
}

quota_minutes_remaining() {
	local row at body mins comment_at now wait
	row="$(newest_rate_limit_row)" || return 1
	if [[ -z "$row" ]]; then
		echo 0
		return 0
	fi
	IFS=$'\t' read -r at body <<<"$row"
	mins="$(parse_quota_minutes "$body")" || return 1
	comment_at="$(iso_to_epoch "$at")" || return 1
	[[ "$comment_at" =~ ^[1-9][0-9]*$ && "$mins" =~ ^[1-9][0-9]*$ ]] || return 1
	now="$(date -u +%s)" || return 1
	wait=$((comment_at + mins * 60 - now))
	echo $((wait > 0 ? (wait + 59) / 60 : 0))
}

sleep_for_quota() {
	local mins="$1"
	if [[ ! "$mins" =~ ^[0-9]+$ ]] || [[ "$mins" -le 0 ]]; then
		return 0
	fi
	local sleep_secs=$((mins * 60 + SLOT_GRACE_SECS))
	log "Quota wait: ~${mins} min (bot comment and/or ~${REVIEW_PERIOD_MINS} min/hr slot) — sleeping ${sleep_secs}s"
	sleep "$sleep_secs"
}

# A missing, ambiguous or late probe reply never authorizes a review.
probe_quota() {
	local pr="${1:-${PRS%% *}}" ts body mins cadence remaining
	local WATCH_DEADLINE=$((SECONDS + PROBE_WAIT_SECS))
	ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)" || return 1
	log "Probing quota on PR #${pr} (@coderabbitai rate limit)"
	gh pr comment "$pr" --repo "$REPO" --body '@coderabbitai rate limit' >/dev/null || return 1

	while (( SECONDS < WATCH_DEADLINE )); do
		body="$(latest_bot_comment_since "$pr" "$ts")" || return 1
		(( SECONDS < WATCH_DEADLINE )) || break
		if body_indicates_limited "$body"; then
			invalidate_quota_cache || return 1
			mins="$(parse_quota_minutes "$body")" || return 1
			log "Quota probe limited (${mins} min hint)"
			echo "$mins"
			return 0
		fi
		if body_indicates_available "$body"; then
			invalidate_quota_cache || return 1
			cadence="$(cadence_minutes_remaining)" || return 1
			log "Quota probe available, local cadence ${cadence} min"
			echo "$cadence"
			return 0
		fi
		remaining=$((WATCH_DEADLINE - SECONDS))
		(( remaining > 0 )) || break
		sleep "$((remaining < 5 ? remaining : 5))" || return 1
	done
	log "Quota probe timed out without a confirmed reply"
	return 1
}

# Poll up to ROUND_WAIT_SECS after spending a review slot. Record refusals for the next scan.
wait_for_round_or_rate_limit() {
	local pr=$1 head=$2 ts=$3 marker remaining rc
	local WATCH_DEADLINE=$((SECONDS + ROUND_WAIT_SECS))
	while (( SECONDS < WATCH_DEADLINE )); do
		if pr_complete "$pr" "$head"; then
			log "$REPO #$pr reviewed"
			return 0
		else
			rc=$?
			[[ $rc == 1 ]] || return 2
		fi
		marker=$(latest_bot_marker_since "$pr" "$ts") || return 2
		if [[ $marker == rate_limit ]]; then
			invalidate_quota_cache || return 2
			bump_rate_limit_streak "$pr" "$head" >/dev/null || return 2
			log "$REPO #$pr rate limited, will rescan before retry"
			return 0
		fi
		remaining=$((WATCH_DEADLINE - SECONDS))
		(( remaining > 0 )) || break
		sleep "$((remaining < 30 ? remaining : 30))" || return 2
	done
	log "$REPO #$pr still awaiting a current-head review"
}

trigger_one_pr() {
	local pr=$1 head=$2 request=$3 attempts=$4 snapshot current draft state rc ts
	snapshot=$(gh pr view "$pr" --repo "$REPO" --json headRefOid,isDraft,state \
		--jq '[.headRefOid,.isDraft,.state]|@tsv') || return 2
	IFS=$'\t' read -r current draft state <<<"$snapshot"
	[[ $draft == true || $draft == false ]] || return 2
	[[ $state == OPEN && $current == "$head" ]] || return 0
	if pr_complete "$pr" "$head"; then
		return 0
	else
		rc=$?
		[[ $rc == 1 ]] || return 2
	fi
	ts=$(date -u +%Y-%m-%dT%H:%M:%SZ) || return 2
	if [[ $draft == true ]]; then
		attempts=ready
		log "$REPO #$pr marking Ready"
		gh pr ready "$pr" --repo "$REPO" >/dev/null || return 2
	else
		log "$REPO #$pr requesting $request"
		gh pr comment "$pr" --repo "$REPO" --body "@coderabbitai $request" >/dev/null || return 2
	fi
	mark_triggered "$pr" "$head" "$ts" "$attempts" || return 2
	wait_for_round_or_rate_limit "$pr" "$head" "$ts"
}

# Return 0 after one candidate, 1 for idle, 2 for a failed scan or request.
process_queue() {
	local pending pr head mins at marker request=review now attempts blocked=0
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs || return 2
		[[ -n $PRS ]] || continue
		pending=$(pending_prs) || { blocked=1; continue; }
		[[ -n $pending ]] || continue
		pr=${pending%%$'\n'*}
		mins=$(effective_minutes_remaining) || return 2
		if (( mins > 0 )); then
			(( ONCE )) || sleep_for_quota "$mins" || return 2
			return 0
		fi
		head=$(pr_head "$pr") || return 2
		[[ $head != closed ]] || return 0
		attempts=$(state_get "attempts:$(repo_slug):$pr:$head") || return 2
		[[ -z $attempts || $attempts =~ ^[012]$ ]] || return 2
		at=$(state_get "$(state_key_triggered_at "$pr" "$head")") || return 2
		if [[ -n $at ]]; then
			now=$(date -u +%s) || return 2
			(( now >= $(iso_to_epoch "$at") + ROUND_WAIT_SECS )) || return 0
			marker=$(latest_bot_marker_since "$pr" "$at") || return 2
			if [[ $marker == already_reviewed ]]; then request='full review'; fi
		fi
		mins=$(probe_quota "$pr") || return 2
		if (( mins > 0 )); then
			(( ONCE )) || sleep_for_quota "$mins" || return 2
			return 0
		fi
		trigger_one_pr "$pr" "$head" "$request" "$((attempts + 1))" || return 2
		return 0
	done
	(( ! blocked )) || return 2
	return 1
}

main() {
	local rc
	while (( $# )); do
		case "$1" in
			--once) ONCE=1 ;;
			-h|--help) sed -n '3,20p' "$0"; return 0 ;;
			*) echo "Unknown arg: $1" >&2; return 2 ;;
		esac
		shift
	done
	umask 077
	mkdir -p "$STATE_DIR"
	exec 9>"$LOCK_FILE"
	flock -n 9 || { log 'Another watcher holds the lock'; return 1; }
	touch "$STATE_FILE"
	chmod 600 "$STATE_FILE"
	while :; do
		rc=0
		process_queue || rc=$?
		if (( rc == 2 )); then
			log 'Watcher pass failed'
			(( ! ONCE && CODERABBIT_WATCH_FOREVER )) || return 2
		elif (( ONCE || (rc == 1 && ! CODERABBIT_WATCH_FOREVER) )); then
			return 0
		fi
		sleep "$POLL_SECS"
	done
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	main "$@"
fi
