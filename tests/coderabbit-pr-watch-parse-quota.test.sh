#!/usr/bin/env bash
# Regression tests for quota parsing helpers in coderabbit-pr-watch.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/coderabbit-pr-watch.sh"

# shellcheck source=/dev/null
source <(sed -n '/^parse_quota_minutes/,/^}/p; /^body_indicates_limited/,/^}/p' "$SCRIPT")

fail=0
assert_eq() {
	local got="$1" want="$2" label="$3"
	if [[ "$got" != "$want" ]]; then
		echo "FAIL: $label got='$got' want='$want'" >&2
		fail=1
	fi
}

body='Review limit reached. Next included review available in 43 minutes.'
assert_eq "$(parse_quota_minutes "$body")" "43" "minute hint"
assert_eq "$(body_indicates_limited "$body" && echo yes || echo no)" "yes" "limited body"

body2='You have reviews available.'
assert_eq "$(parse_quota_minutes "$body2")" "0" "available body"
assert_eq "$(body_indicates_limited "$body2" && echo yes || echo no)" "no" "non-limited"

if [[ "$fail" -ne 0 ]]; then
	exit 1
fi
echo "coderabbit-pr-watch parse-quota OK"