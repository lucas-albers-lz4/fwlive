# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=sh
# Sourced by test-lifecycle.sh. Hold one client at its unlocked reload.
set -eu
: "${dir:?run test-lifecycle.sh}"
overlap() (
	scenario=$1
	reset_fixture 2
	selector=wide
	case "$scenario" in
		earlier-match|restore-earlier-match)
			native reorder firewall.local=0
			native commit firewall ;;
		anon-*|restore-anon-*)
			sed 's/^config zone .*/config zone/' "$dir/original" >"$dir/config/firewall"
			selector='@zone[0]' ;;
	esac
	rm -f "$dir/resume" "$dir/older"
	first=enable
	mode=hold-fail
	case "$scenario" in
		disable-*|restore-*)
			run true enable
			first=${scenario%%-*}
			: >"$dir/reloads"
			;;
	esac
	case "$scenario" in
		disable-enable|disable-shell-success|restore-*) mode=hold-ok ;;
	esac
	invoke "$first" "$mode" >"$dir/older" &
	older=$!
	trap ': >"$dir/resume"; wait "$older" || :' EXIT
	attempt=0
	while [ ! -s "$dir/reloads" ]; do
		[ "$attempt" -lt 400 ] || fail 'no reload'
		sleep 0.01
		attempt=$((attempt + 1))
	done
	# The callback runs only after the initial mask is committed and
	# the lock is free. A second writer must be able to take the same lock.
	if [ "$first" = enable ]; then initial=3; else initial=2; fi
	[ "$(native get "firewall.$selector.log")" = "$initial" ] || fail 'wrong initial commit'
	exec 7>>"$dir/lock"
	flock -n 7 || fail 'reload holds the lock'
	if [ "$scenario" != busy ]; then flock -u 7; fi
	older_reply='.error == "firewall_reload_failed" and .rolledBack == false'
	case "$scenario" in
		earlier-match|restore-earlier-match)
			# Change selection without touching the original WAN at all.
			# Give the earlier zone the same mask as the committed target.
			native set firewall.local.network=wan6
			native set "firewall.local.log=$initial"
			native commit firewall
			if [ "$first" = restore ]; then older_reply='.error == "restore_raced"'; fi ;;
		named-reorder)
			native reorder firewall.local=0
			native commit firewall
			[ "$(native get 'firewall.@zone[1].name')" = wan ] || fail 'named WAN did not move' ;;
		anon-reorder|restore-anon-reorder)
			native reorder 'firewall.@zone[1]=0'
			native commit firewall
			[ "$(native get 'firewall.@zone[1].log')" = "$initial" ] || fail 'WAN did not move'
			if [ "$first" = restore ]; then older_reply='.error == "restore_raced"'; fi ;;
		anon-edit)
			native set 'firewall.@zone[0].input=REJECT'
			native commit firewall ;;
		enable-aba) run true disable; run true enable ;;
		disable-aba) run true enable; run true disable ;;
		disable-restore) run false restore ;;
		disable-shell-restore) shell_action restore ;;
		disable-shell-success)
			shell_action restore
			older_reply='.changed == true and .retained == false and (has("error") | not)' ;;
		disable-replaced)
			sed '6s/^2$/4/' "$dir/baseline" >"$dir/other"
			mv "$dir/other" "$dir/baseline" ;;
		repeated-enable) run false enable ;;
		shell-enable)
			shell_action enable >"$dir/later"
			jq -e '.ok == true and .changed == false' "$dir/later" >/dev/null
			[ "$(cat "$dir/generation")" = 2 ] || fail 'missing later shell intent' ;;
		disable-enable) run true enable; older_reply='.changed == true and .retained == true' ;;
		restore-enable) run true enable; older_reply='.error == "restore_raced"' ;;
		restore-replaced)
			sed '6s/^2$/4/' "$dir/baseline" >"$dir/other"
			mv "$dir/other" "$dir/baseline"
			older_reply='.error == "restore_raced"' ;;
		pending) native set firewall.local.input=REJECT ;;
		spelling) native set firewall.wide.log=003; native commit firewall ;;
		mask) native set firewall.wide.log=6; native commit firewall ;;
		identity) native set firewall.wide.device=eth8; native commit firewall ;;
		busy) ;; # Hold fd 7 until after the rollback attempt.
		*) fail 'unexpected overlap scenario' ;;
	esac
	cp "$dir/config/firewall" "$dir/committed"
	cp "$dir/generation" "$dir/latest"
	case "$scenario" in
		disable-aba|disable-restore|disable-shell-restore|disable-shell-success) retired=yes ;;
		*) retired=no; cp "$dir/baseline" "$dir/saved" ;;
	esac
	native changes firewall >"$dir/changes"
	: >"$dir/resume"
	wait "$older" || fail 'old client failed'
	trap - EXIT
	exec 7>&-
	jq -es "length == 1 and (.[0] | $older_reply)" "$dir/older" >/dev/null || fail "unexpected older reply: $(cat "$dir/older")"
	cmp "$dir/committed" "$dir/config/firewall"
	cmp "$dir/latest" "$dir/generation"
	if [ "$retired" = yes ]; then
		[ ! -e "$dir/baseline" ] || fail 'retired baseline reappeared'
	else
		cmp "$dir/saved" "$dir/baseline"
	fi
	native changes firewall >"$dir/after"
	cmp "$dir/changes" "$dir/after"
	[ ! -s "$dir/writer/firewall" ] || fail 'left scratch staging'
	echo "PASS direct overlap $scenario"
)
for event in enable-aba disable-aba repeated-enable shell-enable disable-enable restore-enable \
	disable-restore disable-shell-restore disable-shell-success disable-replaced restore-replaced pending mask spelling identity busy \
	named-reorder anon-reorder restore-anon-reorder anon-edit earlier-match restore-earlier-match; do
	overlap "$event"
done
