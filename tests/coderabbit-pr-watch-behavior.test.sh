#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Exercise the real --once queue with a private cache and no GitHub access.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
cat >"$work/bin/sleep" <<'SH'
#!/usr/bin/env bash
echo "$1" >>"$CASE/sleeps"
SH
cat >"$work/bin/gh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >>"$CASE/calls"
unknown() {
	echo "$*" >>"$CASE/unexpected"
	exit 99
}
# Apply the watcher's actual query to synthetic GitHub responses.
query=.
body=''
endpoint=''
for ((i=1; i<=$#; i++)); do
	case "${!i}" in
		--jq|-q) ((i+=1)); query=${!i} ;;
		--body) ((i+=1)); body=${!i} ;;
		repos/*) endpoint=${!i} ;;
	esac
done

case "$1 $2" in
	'pr ready')
		echo "ready $3" >>"$CASE/actions"
		[[ "$SCENARIO" != ready-failure ]] || exit 1
		exit 0 ;;
	'pr comment')
		case "$body" in
			'@coderabbitai rate limit')
				echo "probe $3" >>"$CASE/actions"
				date -u +%Y-%m-%dT%H:%M:%SZ >"$CASE/probe.$3" ;;
			'@coderabbitai review')
				echo "review $3" >>"$CASE/actions"
				[[ "$SCENARIO" != manual-failure ]] || exit 1 ;;
			*) unknown "$@" ;;
		esac
		exit 0 ;;
	'pr view')
		draft=false
		if [[ $SCENARIO == unknown && -f "$CASE/probe.1" ]]; then exit 1; fi
		if [[ $SCENARIO == moved && -f "$CASE/probe.1" ]]; then set -- pr view 2; fi
		if [[ "$SCENARIO" == ready-failure ]]; then draft=true; fi
		printf '{"headRefOid":"%040d","isDraft":%s,"state":"OPEN"}\n' "$3" "$draft" | jq -r "$query"
		exit 0 ;;
esac

[[ "$1" == api ]] || unknown "$@"
case "$endpoint" in
	repos/test/project/pulls\?*)
		case "$SCENARIO" in
			discovery-failure) echo '[{"number":1}]'; exit 1 ;; # Partial page must not trigger work.
			idle) echo '[]' ;;
			rotation|denied) echo '[{"number":1},{"number":2}]' ;;
			*) echo '[{"number":1}]' ;;
		esac ;;
	repos/test/project/pulls/*/reviews)
		[[ "$SCENARIO" != reviews-failure ]] || exit 1
		if [[ "$SCENARIO" == complete || ( "$SCENARIO" == completed-during-probe && -f "$CASE/probe.1" ) ]]; then
			printf '[{"id":17,"user":{"login":"coderabbitai[bot]"},"commit_id":"%040d","state":"COMMENTED"}]\n' 1
		else
			echo '[]'
		fi ;;
	repos/test/project/issues/*/comments)
		pr=${endpoint%/comments}
		pr=${pr##*/}
		if [[ "$SCENARIO" == clean-during-probe && -f "$CASE/probe.$pr" && "$query" == *final_review_risk_coverage* ]]; then
			jq -n --arg head "$(printf '%040d' "$pr")" '[
				{user:{login:"coderabbitai[bot]",type:"Bot"},body:([
					"<!-- coderabbit-ai-generated:v1 -->", "",
					"<!-- This is an auto-generated comment: summarize by coderabbit.ai -->",
					"<!-- recent_review_status_start -->",
					"No actionable comments were generated in the recent review.",
					"<!-- recent_review_status_end -->",
					"<!-- final_review_risk_start -->",
					("<!-- final_review_risk_coverage:" + ({kind:"reviewed",sourceCommitId:$head,coveredCommitId:$head}|tojson) + " -->"),
					"<!-- final_review_risk_end -->"
				]|join("\n"))}
			]'
		elif [[ -f "$CASE/probe.$pr" ]]; then
			reply='Reviews are available now.'
			if [[ "$SCENARIO" == denied ]]; then
				reply='Review limit reached. Next included review available in 43 minutes.'
			fi
			printf '[{"id":42,"user":{"login":"coderabbitai[bot]"},"created_at":"%s","body":"%s"}]\n' \
				"$(cat "$CASE/probe.$pr")" "$reply"
		else
			echo '[]'
		fi ;;
	*) unknown "$@" ;;
esac | jq -r "$query"
SH
chmod +x "$work/bin/gh" "$work/bin/sleep"

fail() {
	echo "FAIL $scenario: $*" >&2
	cat "$dir/log" "$dir/calls" >&2
	exit 1
}

run_case() {
	local scenario=$1 expected=$2 actions=$3 status=0
	local dir="$work/$scenario" state="$work/$scenario/fwlive/coderabbit-pr-watch.state"
	mkdir -p "$dir/fwlive"
	: >"$dir/actions"
	: >"$state"
	if [[ "$scenario" == rotation || "$scenario" == denied ]]; then
		# Priority must not pull a repeatedly rate-limited head back to the front.
		printf 'triggered:test--project:1:%040d=1\ntriggered_at:test--project:1:%040d=2020-01-01T00:00:00Z\nrate_streak:test--project:1:%040d=2\n' 1 1 1 >"$state"
	fi
	if [[ $scenario == prior-ready || $scenario == exhausted ]]; then
		value=ready
		if [[ $scenario == exhausted ]]; then value=3; fi
		printf "attempts:test--project:1:%040d=%s\n" 1 "$value" >>"$state"
	fi
	grep '^triggered' "$state" >"$dir/before" || :
	env -i PATH="$work/bin:$PATH" HOME="$dir" XDG_CACHE_HOME="$dir" CASE="$dir" SCENARIO="$scenario" \
		CODERABBIT_WATCH_REPOS=test/project CODERABBIT_WATCH_PRIORITY_PRS=1 \
		CODERABBIT_PROBE_WAIT_SECS=5 CODERABBIT_ROUND_WAIT_SECS=0 \
		timeout 15 bash "$root/scripts/coderabbit-pr-watch.sh" --once >"$dir/log" 2>&1 || status=$?
	[[ -s "$dir/calls" && ! -e "$dir/unexpected" ]] || fail 'unexpected gh interface'
	[[ "$status" -lt 124 ]] || fail "watcher timed out or crashed ($status)"
	case "$scenario" in
		idle|complete) [[ ! -s "$dir/sleeps" ]] || fail 'idle --once tried to sleep' ;;
		reviews-failure) grep -q '/pulls/1/reviews' "$dir/calls" || fail 'missing review lookup' ;;
	esac
	if [[ "$expected" == error ]]; then
		[[ "$status" != 0 ]] || fail 'gh failure reported success'
	else
		[[ "$status" == 0 ]] || fail "exit $status"
	fi
	[[ $(cat "$dir/actions") == "$actions" ]] || fail "unexpected commands: $(cat "$dir/actions")"
	if [[ "$scenario" == rotation ]]; then
		grep -Fxq "triggered:test--project:2:$(printf '%040d' 2)=1" "$state" || fail 'missing trigger'
		grep -q "^triggered_at:test--project:2:$(printf '%040d' 2)=" "$state" || fail 'missing trigger time'
	else
		grep '^triggered' "$state" >"$dir/after" || :
		cmp "$dir/before" "$dir/after" || fail 'unexpected trigger state change'
	fi
	echo "PASS watcher $scenario"
}
run_case idle ok ''
run_case complete ok ''
run_case discovery-failure error ''
run_case reviews-failure error ''
run_case ready-failure error $'probe 1\nready 1'
run_case manual-failure error $'probe 1\nreview 1'
run_case completed-during-probe ok 'probe 1'
run_case clean-during-probe ok 'probe 1'
run_case rotation ok $'probe 2\nreview 2'
run_case denied ok 'probe 2'
run_case moved ok 'probe 1'
run_case unknown error 'probe 1'
run_case prior-ready error ''
run_case exhausted error ''
