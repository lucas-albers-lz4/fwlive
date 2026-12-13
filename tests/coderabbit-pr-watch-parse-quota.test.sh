#!/usr/bin/env bash
# Regression tests for quota helpers. Source only functions, never start a watcher.
# shellcheck disable=SC2329
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/coderabbit-pr-watch.sh"
# shellcheck source=/dev/null
source <(sed -n '/^bot_marker_from_body()/,/^}/p; /^parse_quota_minutes()/,/^wait_for_round_or_rate_limit()/{ /^wait_for_round_or_rate_limit()/!p; }' "$SCRIPT")

assert_eq() {
	if [[ "$1" != "$2" ]]; then
		echo "FAIL: $3 got='$1' want='$2'" >&2
		exit 1
	fi
}

export REVIEW_PERIOD_MINS=37
limited='Review limit reached. Next included review available in 43 minutes.'
available='Your plan includes PR reviews subject to [rate limits](https://example.org/rate-limits). Reviews are available now.'
assert_eq "$(parse_quota_minutes "$limited")" 43 'minute hint'
assert_eq "$(bot_marker_from_body "$limited")" rate_limit 'round marker'
assert_eq "$(parse_quota_minutes 'More reviews will be available in 2 hours.')" 120 'hour conversion'
assert_eq "$(parse_quota_minutes 'Next included review available in 08 minutes.')" 8 'decimal minutes'
for msg in 'Review limit reached.' 'Review rate limited' 'Rate limit exceeded'; do
	assert_eq "$(parse_quota_minutes "$msg")" 37 'clockless refusal'
	assert_eq "$(bot_marker_from_body "$msg")" rate_limit 'clockless marker'
done
for msg in 'You have reviews available.' "$available"; do
	assert_eq "$(parse_quota_minutes "$msg")" 0 'available'
	assert_eq "$(bot_marker_from_body "$msg")" other 'availability is not a refusal'
	body_indicates_available "$msg"
done

# Fake API and in-memory cache. A newer link to the plan must not replace
# a real limit on another PR. A missing API response must never be cached.
export REPO=owner/a PRS=1 WATCH_REPOS='owner/a owner/b' BOT='coderabbitai[bot]'
export CODERABBIT_WATCH_AUTO=1 CODERABBIT_WATCH_MIN='' CODERABBIT_WATCH_EXTRA=''
export QUOTA_SCAN_CACHE_SECS=300 PROBE_WAIT_SECS=2
stored=''
broken=0
state_get() { printf '%s' "$stored"; }
state_set() { stored="$2"; }
refresh_watch_prs() { PRS=1; }
gh() {
	(( broken == 0 )) || return 1
	if [[ "$1" == api ]]; then
		if [[ "$REPO" == owner/a ]]; then
			printf '2026-12-13T01:00:00Z\t%s\n' "$limited"
		else
			printf '2026-12-13T02:00:00Z\t%s\n' "$available"
		fi
	fi
}
newest_rate_limit_row >/dev/null
broken=1
assert_eq "$(newest_rate_limit_body)" "$limited" 'positive cache'
WATCH_REPOS=owner/b
if newest_rate_limit_row >/dev/null; then echo 'FAIL reused cache across repos or ignored API failure'; exit 1; fi
broken=0
newest_rate_limit_row >/dev/null
broken=1
newest_rate_limit_row >/dev/null || { echo 'FAIL empty scan not cached'; exit 1; }
invalidate_quota_cache
if newest_rate_limit_row >/dev/null; then echo 'FAIL cache invalidation'; exit 1; fi

# Probe success requires an explicit affirmative before the wall-clock deadline.
log() { :; }
cadence_minutes_remaining() { echo 0; }
sleep() { SECONDS=$((SECONDS + $1)); }
latest_bot_comment_since() { printf '%s' "$reply"; }
broken=0
reply=$available
assert_eq "$(probe_quota 1)" 0 'fresh availability'
reply=$limited
assert_eq "$(probe_quota 1)" 43 'fresh refusal'
reply='No reviews are available now.'
assert_eq "$(probe_quota 1)" 37 'explicit refusal'
for reply in '' 'I will check your quota.'; do
	if probe_quota 1; then echo 'FAIL ambiguous probe'; exit 1; fi
done
broken=1
reply=$available
if probe_quota 1; then echo 'FAIL probe ignored comment failure'; exit 1; fi
broken=0
latest_bot_comment_since() { return 1; }
if probe_quota 1; then echo 'FAIL probe ignored lookup failure'; exit 1; fi
echo 'coderabbit-pr-watch parse-quota OK'
