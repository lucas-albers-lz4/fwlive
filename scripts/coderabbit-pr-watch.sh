#!/usr/bin/env bash
# shellcheck shell=bash
# CodeRabbit PR watch — spend at most one review slot per hour across configured
# repos, trigger @coderabbitai review (or full review when needed), optional Ready.
#
# Policy alignment: matches docs/developer/coderabbit.md and .cursor/rules
# (COMMENTED on current head is the completion gate; do not merge on CI alone).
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
# pr_complete is true only when pulls/<n>/reviews has state=COMMENTED,
# user=coderabbitai[bot], commit_id=current headRefOid. We deliberately do NOT
# treat CodeRabbit check pass/skipping or bot "skip review" comments as done.
# Production saw many pass checks with zero COMMENTED on head after fix pushes.
#
# --- Queue shape ---
# pending_prs: ready (never triggered on this head) then deferred (triggered but
# no COMMENTED). Deferred sorts by oldest triggered_at; PRs with rate_limit_streak
# >= CODERABBIT_RATE_LIMIT_ROTATE_AFTER (default 2) sink to the back (rot=1).
#
# --- Edge cases found in production (keep in mind when changing this script) ---
#
# 1. Priority vs rotation
#    CODERABBIT_WATCH_PRIORITY_PRS reorders the pending list. If applied blindly,
#    it undoes rotation and hammers one PR forever (e.g. #1513 with 9+ rate
#    limits while #1512–1521 never triggered). priority_applies_to_pr skips
#    priority for rotated PRs (streak >= threshold).
#
# 2. pick_queue_pr vs pending list order
#    process_queue probes/triggers the first *non-rotated* PR in the pending list,
#    not merely head -1. Otherwise deferred sort + priority fight each other.
#
# 3. Probe says "available" then instant rate limit
#    Common on Free tier: quota comment is optimistic; @coderabbitai review on
#    the same PR immediately gets a rate-limit reply. We sleep and count streak;
#    do not assume probe success means review landed.
#
# 4. Probe timeout loops
#    probe_quota waits PROBE_WAIT_SECS for a bot reply; on timeout it falls back
#    to effective_minutes_remaining (cached rate-limit comments + local cadence).
#    If probe_pr stays on a sticky PR, cycles can sleep ~1hr without triggering
#    anyone else — mitigated by pick_queue_pr + rotated PR bypass in process_queue.
#
# 5. False "all PRs processed"
#    pending_prs must not abort under set -e on gh failures; any_repo_has_pending
#    treats open PRs + empty pending as WARN/retry (transient gh/API errors).
#
# 6. Do not bootstrap triggered state from old @coderabbitai comments
#    Wrong head was marked triggered; drafts starved. State is explicit per head.
#
# 7. Head moves reset work
#    New headRefOid → new state keys → PR re-enters ready. Use full review when
#    bot says "already reviewed the last commit" but COMMENTED is missing on head.
#
# 8. Multi-repo shared quota
#    triggered_at across repos feeds cadence_minutes_remaining; rate-limit scan
#    walks all WATCH_REPOS PRs (newest_rate_limit_row).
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
LAST_WATCH_SIG=""
ONCE=0

while [[ $# -gt 0 ]]; do
	case "$1" in
	--once) ONCE=1; shift ;;
	-h|--help)
		sed -n '1,20p' "$0" | tail -n +2
		exit 0
		;;
	*) echo "Unknown arg: $1" >&2; exit 2 ;;
	esac
done

mkdir -p "$STATE_DIR"
touch "$STATE_FILE"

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
	n="$(state_get "$(state_key_rate_streak "$1" "$2")")"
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
	n="$(rate_limit_streak "$pr" "$head")"
	n=$((n + 1))
	state_set "$(state_key_rate_streak "$pr" "$head")" "$n"
	echo "$n"
}

state_get() {
	local key="$1"
	grep -F "${key}=" "$STATE_FILE" 2>/dev/null | tail -1 | cut -d= -f2- || true
}

state_set() {
	local key="$1" val="$2"
	grep -Fv "${key}=" "$STATE_FILE" >"${STATE_FILE}.tmp" 2>/dev/null || true
	printf '%s=%s\n' "$key" "$val" >>"${STATE_FILE}.tmp"
	mv "${STATE_FILE}.tmp" "$STATE_FILE"
}

discover_open_prs() {
	gh pr list --repo "$REPO" --state open --limit 250 --json number \
		--jq 'map(.number) | sort | .[]' 2>/dev/null
}

refresh_watch_prs() {
	local n min="$CODERABBIT_WATCH_MIN" merged=()
	if [[ "$CODERABBIT_WATCH_AUTO" == "1" ]]; then
		while IFS= read -r n; do
			[[ -z "$n" ]] && continue
			if [[ -n "$min" && "$n" -lt "$min" ]]; then
				continue
			fi
			merged+=("$n")
		done < <(discover_open_prs)
	fi
	if [[ "$REPO" == "$(watch_primary_repo)" ]]; then
		for n in $CODERABBIT_WATCH_EXTRA; do
			[[ -z "$n" ]] && continue
			merged+=("$n")
		done
	fi
	if [[ ${#merged[@]} -eq 0 ]]; then
		PRS=""
		return 0
	fi
	PRS="$(printf '%s\n' "${merged[@]}" | awk 'NF' | sort -un | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
}

# Returns 1 on gh failure (closed PR still in state, network blip). Callers in
# pending_prs must tolerate empty head — uncaught failure emptied the queue.
pr_head() {
	local pr="$1" oid=""
	oid="$(gh pr view "$pr" --repo "$REPO" --json headRefOid -q .headRefOid 2>/dev/null)" || true
	if [[ -z "$oid" || "$oid" == "null" ]]; then
		return 1
	fi
	echo "$oid"
}

pr_is_draft() {
	local pr="$1" d=""
	d="$(gh pr view "$pr" --repo "$REPO" --json isDraft -q .isDraft 2>/dev/null)" || true
	[[ "$d" == "true" ]]
}

# GitHub REST reviews, not check runs. Paginate — default page misses COMMENTED on head.
head_has_commented_review() {
	local pr="$1" head="$2" id=""
	# Paginate: --jq per page must not use length>0 (multi-line true/false breaks == "true").
	id="$(gh api --paginate "repos/${REPO}/pulls/${pr}/reviews" 2>/dev/null \
		--jq ".[] | select(.user.login==\"${BOT}\" and .state==\"COMMENTED\" and .commit_id==\"${head}\") | .id" \
		| head -1)" || true
	if [[ -n "$id" ]]; then
		echo "true"
	else
		echo "false"
	fi
}

iso_to_epoch() {
	local val="$1" at
	at="$(date -d "$val" +%s 2>/dev/null || date -j -f '%Y-%m-%dT%H:%M:%SZ' "$val" +%s 2>/dev/null || echo 0)"
	echo "$at"
}

bot_marker_from_body() {
	local body="$1"
	if [[ -z "$body" || "$body" == "null" ]]; then
		echo "none"
	elif grep -qiE 'rate limit|review rate limited' <<<"$body"; then
		echo "rate_limit"
	elif grep -qi "skip review" <<<"$body"; then
		echo "skip"
	elif grep -qi "review command invocation" <<<"$body"; then
		echo "invocation"
	elif grep -qi "already reviewed the last commit" <<<"$body"; then
		echo "already_reviewed"
	else
		echo "other"
	fi
}

# Latest bot issue comment at or after $since (ISO UTC). Empty $since = any time.
latest_bot_comment_since() {
	local pr="$1" since="${2:-}" line at best_at="" best_body=""
	while IFS=$'\t' read -r at line; do
		[[ -z "$line" ]] && continue
		if [[ -n "$since" && "$at" < "$since" ]]; then
			continue
		fi
		if [[ -z "$best_at" || "$at" > "$best_at" ]]; then
			best_at="$at"
			best_body="$line"
		fi
	done < <(gh api "repos/${REPO}/issues/${pr}/comments" --paginate \
		--jq '.[] | select(.user.login=="'"${BOT}"'") | [.created_at,.body] | @tsv' 2>/dev/null \
		| sort || true)
	printf '%s' "$best_body"
}

latest_bot_body() {
	latest_bot_comment_since "$1" ""
}

latest_bot_marker() {
	bot_marker_from_body "$(latest_bot_body "$1")"
}

latest_bot_marker_since() {
	local pr="$1" since="$2"
	bot_marker_from_body "$(latest_bot_comment_since "$pr" "$since")"
}

already_triggered_for_head() {
	local pr="$1" head="$2"
	[[ "$(state_get "$(state_key_triggered "$pr" "$head")")" == "1" ]]
}

mark_triggered() {
	local pr="$1" head="$2"
	state_set "$(state_key_triggered "$pr" "$head")" "1"
	state_set "$(state_key_triggered_at "$pr" "$head")" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}

# Only COMMENTED on head (see header). Check pass / skip are not sufficient.
pr_complete() {
	local pr="$1" head="$2"
	if [[ "$(head_has_commented_review "$pr" "$head")" == "true" ]]; then
		clear_rate_streak "$pr" "$head"
		return 0
	fi
	return 1
}

# First pending PR whose rate_limit_streak is below rotation threshold; else the
# last line of pending (all rotated — still retry eventually).
pick_queue_pr() {
	local pending="$1" pr head
	while IFS= read -r pr; do
		[[ -z "$pr" ]] && continue
		head="$(pr_head "$pr" 2>/dev/null || true)"
		[[ -z "$head" ]] && continue
		if [[ "$(rate_limit_streak "$pr" "$head")" -lt "$RATE_LIMIT_ROTATE_AFTER" ]]; then
			echo "$pr"
			return 0
		fi
	done <<<"$pending"
	echo "$pending" | head -1
}

# Short-term CODERABBIT_WATCH_PRIORITY_PRS must not override rotation (edge #1).
priority_applies_to_pr() {
	local pr="$1" head
	[[ -z "$CODERABBIT_WATCH_PRIORITY_PRS" ]] && return 1
	head="$(pr_head "$pr" 2>/dev/null || true)"
	[[ -z "$head" ]] && return 1
	[[ "$(rate_limit_streak "$pr" "$head")" -ge "$RATE_LIMIT_ROTATE_AFTER" ]] && return 1
	return 0
}

# Prints one PR number per line (stdout). quiet=1 for any_repo_has_pending scans.
pending_prs() {
	local quiet="${1:-0}"
	local pr head marker first=1
	local -a ready=() deferred=()
	# gh calls inside loops must not abort the whole queue under set -e (edge #5).
	set +e
	for pr in $PRS; do
		head="$(pr_head "$pr" 2>/dev/null || true)"
		if [[ -z "$head" ]]; then
			log "WARN: ${REPO} PR #${pr}: cannot read head; skipping this cycle"
			continue
		fi
		if pr_complete "$pr" "$head"; then
			if [[ "$quiet" != "1" ]]; then
				log "${REPO} PR #${pr} (${head:0:8}) — COMMENTED review on head"
			fi
			continue
		fi
		if already_triggered_for_head "$pr" "$head" \
			&& [[ "$(head_has_commented_review "$pr" "$head")" != "true" ]]; then
			deferred+=("$pr")
		else
			ready+=("$pr")
		fi
	done
	# Deferred: oldest trigger first; PRs with consecutive rate limits (no COMMENTED)
	# sink to the back so one sticky PR does not hog every hourly slot.
	if [[ ${#deferred[@]} -gt 0 ]]; then
		mapfile -t deferred < <(
			for pr in "${deferred[@]}"; do
				head="$(pr_head "$pr" 2>/dev/null || true)"
				[[ -z "$head" ]] && continue
				ts="$(state_get "$(state_key_triggered_at "$pr" "$head")")"
				[[ -z "$ts" ]] && ts="1970-01-01T00:00:00Z"
				rot=0
				if [[ "$(rate_limit_streak "$pr" "$head")" -ge "$RATE_LIMIT_ROTATE_AFTER" ]]; then
					rot=1
				fi
				printf '%s\t%s\t%s\n' "$rot" "$ts" "$pr"
			done | sort -t$'\t' -k1,1n -k2,2 | cut -f3-
		)
	fi
	local -a ordered=() out=() pr p skip
	for pr in "${ready[@]}" "${deferred[@]}"; do
		[[ -z "$pr" ]] && continue
		ordered+=("$pr")
	done
	# Optional boost: listed PRs first, then remainder (including rotated priority PRs).
	if [[ -n "$CODERABBIT_WATCH_PRIORITY_PRS" && ${#ordered[@]} -gt 0 ]]; then
		local -a boosted=() b
		for pr in $CODERABBIT_WATCH_PRIORITY_PRS; do
			priority_applies_to_pr "$pr" || continue
			for p in "${ordered[@]}"; do
				if [[ "$p" == "$pr" ]]; then
					out+=("$p")
					boosted+=("$p")
				fi
			done
		done
		for p in "${ordered[@]}"; do
			skip=0
			for b in "${boosted[@]}"; do
				[[ "$p" == "$b" ]] && skip=1
			done
			[[ $skip -eq 0 ]] && out+=("$p")
		done
		ordered=("${out[@]}")
	fi
	for pr in "${ordered[@]}"; do
		if [[ $first -eq 1 ]]; then
			printf '%s' "$pr"
			first=0
		else
			printf '\n%s' "$pr"
		fi
	done
	set -e
}

parse_quota_minutes() {
	local body="$1" n line
	line="$(grep -oiE '(next included review available in|more reviews will be available in) [0-9]+ minute' <<<"$body" | head -1 || true)"
	if [[ -n "$line" ]]; then
		grep -oE '[0-9]+' <<<"$line" | head -1
		return 0
	fi
	line="$(grep -oiE '(next included review available in|more reviews will be available in) [0-9]+ hour' <<<"$body" | head -1 || true)"
	if [[ -n "$line" ]]; then
		n="$(grep -oE '[0-9]+' <<<"$line" | head -1)"
		echo $((n * 60))
		return 0
	fi
	if grep -qiE 'review limit reached|review rate limited|rate limits' <<<"$body"; then
		echo "$REVIEW_PERIOD_MINS"
		return 0
	fi
	echo "0"
}

body_indicates_limited() {
	local body="$1"
	grep -qiE 'review limit reached|review rate limited|more reviews will be available|next included review available' <<<"$body"
}

last_review_slot_epoch() {
	local key val epoch at
	epoch=0
	while IFS= read -r line; do
		[[ "$line" =~ ^triggered_at: ]] || continue
		val="${line#*=}"
		at="$(date -d "$val" +%s 2>/dev/null || date -j -f '%Y-%m-%dT%H:%M:%SZ' "$val" +%s 2>/dev/null || echo 0)"
		[[ "$at" -gt "$epoch" ]] && epoch="$at"
	done <"$STATE_FILE"
	echo "$epoch"
}

cadence_minutes_remaining() {
	local last now wait
	last="$(last_review_slot_epoch)"
	[[ "$last" -le 0 ]] && echo "0" && return 0
	now="$(date -u +%s)"
	wait=$((last + REVIEW_PERIOD_MINS * 60 - now))
	if [[ "$wait" -le 0 ]]; then
		echo "0"
		return 0
	fi
	echo $(((wait + 59) / 60))
}

# Max of bot rate-limit text (any watched PR) and local time since last trigger.
effective_minutes_remaining() {
	local from_bot from_cadence
	from_bot="$(quota_minutes_remaining)"
	from_cadence="$(cadence_minutes_remaining)"
	if [[ "$from_bot" -gt "$from_cadence" ]]; then
		echo "$from_bot"
	else
		echo "$from_cadence"
	fi
}

newest_rate_limit_row() {
	local pr repo_save="$REPO" prs_save="$PRS" best="" best_at="" body at
	local cached_at now cache_at
	cached_at="$(state_get "quota_scan_at")"
	now="$(date -u +%s)"
	if [[ -n "$cached_at" ]]; then
		cache_at="$(iso_to_epoch "$cached_at")"
		if [[ "$cache_at" -gt 0 && $((now - cache_at)) -lt "$QUOTA_SCAN_CACHE_SECS" ]]; then
			best_at="$(state_get "quota_scan_comment_at")"
			best="$(state_get "quota_scan_body_b64" | base64 -d 2>/dev/null || true)"
			if [[ -n "$best_at" && -n "$best" ]]; then
				printf '%s\t%s\n' "$best_at" "$best"
				return 0
			fi
		fi
	fi
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs
		for pr in $PRS; do
			while IFS=$'\t' read -r body at; do
				[[ -z "$body" ]] && continue
				if [[ -z "$best_at" || "$at" > "$best_at" ]]; then
					best="$body"
					best_at="$at"
				fi
			done < <(gh api "repos/${REPO}/issues/${pr}/comments" --paginate \
				--jq '.[] | select(.user.login=="'"${BOT}"'" and (.body|test("rate limit|review rate limited";"i"))) | [.body,.created_at] | @tsv' 2>/dev/null || true)
		done
	done
	REPO="$repo_save"
	PRS="$prs_save"
	if [[ -n "$best" ]]; then
		state_set "quota_scan_at" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
		state_set "quota_scan_comment_at" "$best_at"
		state_set "quota_scan_body_b64" "$(printf '%s' "$best" | base64 -w0 2>/dev/null || printf '%s' "$best" | base64)"
		printf '%s\t%s\n' "$best_at" "$best"
	fi
}

newest_rate_limit_body() {
	newest_rate_limit_row | cut -f2-
}

quota_minutes_remaining() {
	local row at body mins comment_at ready_epoch now_epoch wait_secs
	row="$(newest_rate_limit_row)"
	if [[ -z "$row" ]]; then
		echo "0"
		return 0
	fi
	at="$(printf '%s\n' "$row" | cut -f1)"
	body="$(printf '%s\n' "$row" | cut -f2-)"
	mins="$(parse_quota_minutes "$body")"
	if [[ ! "$mins" =~ ^[0-9]+$ ]] || [[ "$mins" -le 0 ]]; then
		echo "0"
		return 0
	fi
	comment_at="$(date -d "$at" +%s 2>/dev/null || date -j -f '%Y-%m-%dT%H:%M:%SZ' "$at" +%s 2>/dev/null)"
	now_epoch="$(date -u +%s)"
	ready_epoch=$((comment_at + mins * 60))
	wait_secs=$((ready_epoch - now_epoch))
	if [[ "$wait_secs" -le 0 ]]; then
		echo "0"
		return 0
	fi
	echo $(((wait_secs + 59) / 60))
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

# Posts @coderabbitai rate limit on probe_pr; returns minutes to wait (0 = try review).
# Timeout falls back to effective_minutes_remaining (edge #4).
probe_quota() {
	local pr="${1:-$(echo "$PRS" | awk '{print $1}')}"
	local ts body mins cadence
	ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
	log "Probing quota on PR #${pr} (@coderabbitai rate limit)"
	gh pr comment "$pr" --repo "$REPO" --body '@coderabbitai rate limit' >/dev/null

	local i=0
	while [[ $i -lt $PROBE_WAIT_SECS ]]; do
		sleep 5
		i=$((i + 5))
		body="$(latest_bot_comment_since "$pr" "$ts")"
		if [[ -n "$body" ]]; then
			if body_indicates_limited "$body"; then
				mins="$(parse_quota_minutes "$body")"
				log "Quota probe (@coderabbitai rate limit): limited (${mins} min hint)"
				echo "$mins"
				return 0
			fi
			cadence="$(cadence_minutes_remaining)"
			if [[ "$cadence" -gt 0 ]]; then
				log "Quota probe: bot OK but local slot cadence ${cadence} min"
				echo "$cadence"
				return 0
			fi
			log "Quota probe: reviews available"
			echo "0"
			return 0
		fi
	done
	log "Quota probe: timed out; using cached bot comments and slot cadence"
	effective_minutes_remaining
}

# Poll up to ROUND_WAIT_SECS after spending a review slot. Rate limit → streak + sleep.
# Skip marker does not complete the PR (still need COMMENTED on head).
wait_for_round_or_rate_limit() {
	local pr="$1" head="$2" since mins streak marker
	since="$(state_get "$(state_key_triggered_at "$pr" "$head")")"
	[[ -z "$since" ]] && since="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
	local deadline=$((SECONDS + ROUND_WAIT_SECS))
	log "Waiting up to ${ROUND_WAIT_SECS}s for PR #${pr} round (head ${head:0:8})"
	while [[ $SECONDS -lt $deadline ]]; do
		if [[ "$(head_has_commented_review "$pr" "$head")" == "true" ]]; then
			clear_rate_streak "$pr" "$head"
			log "PR #${pr}: COMMENTED review on head"
			return 0
		fi
		marker="$(latest_bot_marker_since "$pr" "$since")"
		if [[ "$marker" == "rate_limit" ]]; then
			streak="$(bump_rate_limit_streak "$pr" "$head")"
			log "PR #${pr}: rate limited on current head (streak ${streak}/${RATE_LIMIT_ROTATE_AFTER})"
			if [[ "$streak" -ge "$RATE_LIMIT_ROTATE_AFTER" ]]; then
				log "PR #${pr}: rotating to back of queue (no COMMENTED after ${streak} consecutive rate limits)"
			fi
			mins="$(effective_minutes_remaining)"
			sleep_for_quota "$mins"
			return 0
		fi
		if [[ "$marker" == "skip" ]]; then
			log "PR #${pr}: bot skip marker after trigger (still need COMMENTED on head ${head:0:8})"
		fi
		sleep 30
	done
	log "PR #${pr}: round wait ended without COMMENTED (head ${head:0:8}); leaving streak unchanged"
}

# One review command per call (consumes quota). Retries choose review vs full review.
trigger_one_pr() {
	local pr="$1"
	local head draft since
	set +e
	head="$(pr_head "$pr" 2>/dev/null || true)"
	set -e
	[[ -z "$head" ]] && {
		log "PR #${pr}: cannot read head; skip trigger"
		return 0
	}
	draft="$(pr_is_draft "$pr" && echo true || echo false)"

	if already_triggered_for_head "$pr" "$head"; then
		local marker body cmd
		since="$(state_get "$(state_key_triggered_at "$pr" "$head")")"
		marker="$(latest_bot_marker_since "$pr" "$since")"
		body="$(latest_bot_comment_since "$pr" "$since")"
		if [[ "$marker" == "rate_limit" ]]; then
			cmd='@coderabbitai review'
			log "PR #${pr}: retry ${cmd} after rate limit"
		elif grep -qi 'already reviewed the last commit' <<<"$body"; then
			cmd='@coderabbitai full review'
			log "PR #${pr}: no COMMENTED on head — posting ${cmd}"
		elif [[ "$marker" == "none" || "$marker" == "invocation" ]]; then
			log "PR #${pr}: awaiting bot after prior trigger (head ${head:0:8}); not re-posting yet"
			return 0
		elif [[ "$(head_has_commented_review "$pr" "$head")" != "true" ]]; then
			cmd='@coderabbitai review'
			log "PR #${pr}: re-trigger ${cmd} (no COMMENTED on head ${head:0:8})"
		else
			clear_rate_streak "$pr" "$head"
			log "PR #${pr}: already has COMMENTED on head ${head:0:8}"
			return 0
		fi
		gh pr comment "$pr" --repo "$REPO" --body "$cmd" >/dev/null
		mark_triggered "$pr" "$head"
		wait_for_round_or_rate_limit "$pr" "$head"
		return 0
	fi

	if [[ "$draft" == "true" ]]; then
		log "PR #${pr}: marking Ready (no manual @coderabbitai review on same head — wait for auto-review)"
		gh pr ready "$pr" --repo "$REPO"
		mark_triggered "$pr" "$head"
		wait_for_round_or_rate_limit "$pr" "$head"
		return 0
	fi

	log "PR #${pr}: posting @coderabbitai review"
	gh pr comment "$pr" --repo "$REPO" --body '@coderabbitai review' >/dev/null
	mark_triggered "$pr" "$head"
	wait_for_round_or_rate_limit "$pr" "$head"
}

# At most one trigger per invocation, first repo in WATCH_REPOS with pending work.
process_queue() {
	local mins pending pr probe_pr repo_save="$REPO"
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs
		[[ -z "$PRS" ]] && continue
		pending="$(pending_prs)"
		[[ -z "$pending" ]] && continue

		mins="$(effective_minutes_remaining)"
		if [[ "$mins" -gt 0 ]]; then
			sleep_for_quota "$mins"
		fi

		# First pending line is used for quota probe; trigger prefers non-rotated PR.
		probe_pr="$(echo "$pending" | head -1)"
		pr="$(pick_queue_pr "$pending")"
		mins="$(probe_quota "$probe_pr")"
		if [[ "$mins" -gt 0 ]]; then
			local cadence
			cadence="$(cadence_minutes_remaining)"
			# Stale rate-limit thread on rotated PR must not block others (edge #4).
			if [[ "$cadence" -le 0 && "$probe_pr" != "$pr" ]]; then
				log "Quota hint from PR #${probe_pr} but trying PR #${pr} (rotated head)"
			else
				sleep_for_quota "$mins"
				REPO="$repo_save"
				return 0
			fi
		fi

		pr="$(pick_queue_pr "$pending")"
		log "Triggering next PR #${pr} (${REPO})"
		trigger_one_pr "$pr"
		REPO="$repo_save"
		return 0
	done
	REPO="$repo_save"
	log "All watched PRs have a CodeRabbit round for their current head"
	return 0
}

watch_signature() {
	local sig="" repo_save="$REPO"
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs
		sig+="${REPO}:${PRS};"
	done
	REPO="$repo_save"
	printf '%s' "$sig"
}

any_repo_has_open_prs() {
	local repo_save="$REPO"
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs
		if [[ -n "$PRS" ]]; then
			REPO="$repo_save"
			return 0
		fi
	done
	REPO="$repo_save"
	return 1
}

repo_pending_status() {
	# 0 = work remains, 1 = all complete on current heads, 2 = gh/read errors (retry)
	local pr head incomplete=0 head_err=0
	set +e
	for pr in $PRS; do
		head="$(pr_head "$pr" 2>/dev/null || true)"
		if [[ -z "$head" ]]; then
			head_err=1
			continue
		fi
		if ! pr_complete "$pr" "$head"; then
			incomplete=1
		fi
	done
	set -e
	if [[ "$incomplete" -eq 1 ]]; then
		return 0
	fi
	if [[ "$head_err" -eq 1 ]]; then
		return 2
	fi
	return 1
}

any_repo_has_pending() {
	local repo_save="$REPO" p st
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs
		[[ -z "$PRS" ]] && continue
		repo_pending_status
		st=$?
		if [[ "$st" -eq 0 ]]; then
			REPO="$repo_save"
			return 0
		fi
		if [[ "$st" -eq 2 ]]; then
			log "WARN: ${REPO} has open PRs (${PRS}) but could not read all heads — retrying"
			REPO="$repo_save"
			return 0
		fi
	done
	REPO="$repo_save"
	return 1
}

acquire_watch_lock() {
	exec 9>"$LOCK_FILE"
	if ! flock -n 9; then
		log "Another coderabbit-pr-watch instance holds ${LOCK_FILE}"
		exit 1
	fi
}

main() {
	mkdir -p "$STATE_DIR"
	acquire_watch_lock
	if ! any_repo_has_open_prs; then
		log "No open PRs to watch (repos: ${WATCH_REPOS})"
		if [[ "$CODERABBIT_WATCH_FOREVER" != "1" ]]; then
			exit 0
		fi
	fi
	log "Watching repos (in order): ${WATCH_REPOS} (poll ${POLL_SECS}s, round_wait ${ROUND_WAIT_SECS}s, auto=${CODERABBIT_WATCH_AUTO}, forever=${CODERABBIT_WATCH_FOREVER})"
	if [[ -n "$CODERABBIT_WATCH_PRIORITY_PRS" ]]; then
		log "PR priority (pending queue): ${CODERABBIT_WATCH_PRIORITY_PRS}"
	fi
	local sig repo_save="$REPO"
	for REPO in $WATCH_REPOS; do
		refresh_watch_prs
		log "  ${REPO}: ${PRS:-<none>}"
	done
	REPO="$repo_save"
	LAST_WATCH_SIG="$(watch_signature)"
	while true; do
		sig="$(watch_signature)"
		if [[ "$sig" != "$LAST_WATCH_SIG" ]]; then
			log "PR watch lists: ${sig//;/  }"
			LAST_WATCH_SIG="$sig"
		fi
		if ! any_repo_has_open_prs; then
			log "No open PRs across watched repos; rescanning in ${POLL_SECS}s"
			sleep "$POLL_SECS"
			continue
		fi
		if ! any_repo_has_pending; then
			if [[ "$CODERABBIT_WATCH_FOREVER" == "1" ]]; then
				log "All open PRs processed for current heads (all repos); rescanning in ${POLL_SECS}s"
				sleep "$POLL_SECS"
				continue
			fi
			log "Done — all PRs processed"
			exit 0
		fi
		# process_queue can sleep up to ~1hr; errors must not kill forever mode.
		process_queue || true
		if [[ "$ONCE" -eq 1 ]]; then
			exit 0
		fi
		log "Sleeping ${POLL_SECS}s before next cycle"
		sleep "$POLL_SECS"
	done
}

main "$@"