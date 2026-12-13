# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=sh
# Sourced by test-lifecycle.sh. Use the native CLI after each worker exits.
set -eu
: "${dir:?run test-lifecycle.sh}" "${here:?run test-lifecycle.sh}"
lock_case() (
	action=$1
	mode=$2
	scenario="lock-$action-$mode${3:+-$3}"
	reset_fixture 2
	if [ "$action" != enable ]; then
		run true enable
		rm -f "$dir/reloads"
	fi
	cp "$dir/config/firewall" "$dir/before"
	reply=$(uc -S -- "$here/test-lock-retry.uc" "$dir" "$@") || fail 'retry worker failed'
	case "$mode" in
		timeout|replace)
			error=lock_failed
			if [ "$mode" = replace ]; then error=state_failed; fi
			printf '%s\n' "$reply" | jq -es --arg error "$error" 'length == 1 and .[0] == {result:{error:$error},reloads:0}' >/dev/null || fail "$reply"
			cmp "$dir/before" "$dir/config/firewall"
			if [ "$action" = enable ]; then check 2 absent 0; marker absent; else check 3 1 0; marker 2; fi
			;;
		cleanup-timeout)
			printf '%s\n' "$reply" | jq -es 'length == 1 and .[0] == {result:{error:"lock_failed"},reloads:1}' >/dev/null || fail "$reply"
			check 2 2 0
			marker 2
			run false restore
			check 2 3 1
			marker absent ;;
		rollback-timeout)
			printf '%s\n' "$reply" | jq -es 'length == 1 and .[0] == {result:{error:"firewall_reload_failed", rolledBack:false},reloads:1}' >/dev/null || fail "$reply"
			check 3 1 0
			marker 2
			run true restore
			check 2 2 1
			marker absent ;;
		superseded)
			printf '%s\n' "$reply" | jq -es 'length == 1 and .[0] == {result:{error:"firewall_reload_failed", rolledBack:false},reloads:1}' >/dev/null || fail "$reply"
			check 3 2 0
			marker 2 ;;
		rollback)
			printf '%s\n' "$reply" | jq -es 'length == 1 and .[0] == {result:{error:"firewall_reload_failed", rolledBack:true},reloads:1}' >/dev/null || fail "$reply"
			check 2 2 0
			marker 2 ;;
		handoff|cleanup)
			printf '%s\n' "$reply" | jq -es 'length == 1 and .[0] == {result:{changed:true},reloads:1}' >/dev/null || fail "$reply"
			if [ "$action" = enable ]; then check 3 1 0; marker 2; else check 2 2 0; marker absent; fi ;;
	esac
	if [ "$mode" = replace ]; then rm "$dir/lock.old"; fi
	[ ! -s "$dir/writer/firewall" ] || fail 'staged writer data'
	echo "PASS lifecycle $scenario"
)
for operation in enable disable restore; do
	lock_case "$operation" timeout
	lock_case "$operation" handoff
done
lock_case enable rollback-timeout
lock_case restore cleanup-timeout
lock_case enable rollback
lock_case enable superseded
lock_case restore cleanup
lock_case enable replace
# Full five-retry shell budget on initial acquisition and both late paths.
lock_case enable timeout 5
lock_case enable handoff 5
lock_case enable superseded 5
lock_case restore cleanup 5
