# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=sh
# Sourced by native.sh. Keep the real retry loop, sleep and kernel lock.
check_wait() (
	scenario="$1-$2"
	reset_fixture
	if [ "$1" != enable ]; then
		setup_enabled
		cp "$FWLIVE_WAN_LOG_GENERATION_FILE" "$WORK/generation"
	fi
	cp "$WORK/config/firewall" "$WORK/committed"
	rm -f "$WORK/waited"
	exec 8>>"$FWLIVE_WAN_LOG_LOCK_FILE"
	flock -n 8 || fail 'could not hold fixture lock'
	# shellcheck disable=SC2034 # Read by the sourced logging helper.
	WAN_LOG_LOCK_WAIT_SEC=1
	check_held_state() {
		cmp -s "$WORK/committed" "$WORK/config/firewall" || fail 'committed file changed while busy'
		assert_clean_delta 'staged edit while busy'
		[ ! -e "$WORK/reloads" ] || fail 'reload while busy'
		case "$scenario" in
			enable-*)
				[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker created while busy'
				[ ! -e "$FWLIVE_WAN_LOG_GENERATION_FILE" ] || fail 'generation created while busy' ;;
			*)
				cmp -s "$WORK/marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'marker changed while busy'
				cmp -s "$WORK/generation" "$FWLIVE_WAN_LOG_GENERATION_FILE" || fail 'generation changed while busy' ;;
		esac
	}
	# The writer inherits fd 8 but takes its lock on a separate open of fd 9.
	# Release the holder exactly at the retry boundary, independent of CPU speed.
	# shellcheck disable=SC2329
	sleep() {
		[ "$*" = 1 ] && [ ! -e "$WORK/waited" ] || fail 'unexpected retry interval or count'
		check_held_state
		command sleep 1 || fail 'sleep failed'
		: >"$WORK/waited"
		case "$scenario" in *-release) flock -u 8 || fail 'unlock failed' ;; esac
	}
	case "$1" in
		enable) result=$(enable_wan_logging) ;;
		disable) result=$(disable_wan_logging) ;;
		restore)
			if restore_wan_log_baseline; then result=restored; else result=refused; fi ;;
	esac
	[ -f "$WORK/waited" ] || fail 'did not wait'
	if [ "$2" = timeout ]; then
		case "$1:$result" in
			restore:refused|enable:*'"error":"lock_failed"'*|disable:*'"error":"lock_failed"'*) ;;
			*) fail "unexpected timeout result: $result" ;;
		esac
		check_held_state
	else
		case "$1:$result" in
			restore:restored|enable:*'"ok":true,"changed":true'*|disable:*'"ok":true,"changed":true'*) ;;
			*) fail "unexpected retry result: $result" ;;
		esac
		expected=2
		if [ "$1" = enable ]; then expected=3; fi
		[ "$(native get firewall.wide.log)" = "$expected" ] || fail 'wrong mask'
		assert_clean_delta 'retry left staging'
		[ "$(wc -l <"$WORK/reloads")" -eq 1 ] || fail 'expected one reload'
		if [ "$1" = enable ]; then
			[ -s "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'missing baseline'
		else
			[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'baseline remained'
		fi
	fi
	exec 8>&-
	flock -n "$FWLIVE_WAN_LOG_LOCK_FILE" true || fail 'lock still held'
	echo "PASS $scenario"
)
for operation in enable disable restore; do
	check_wait "$operation" timeout
	check_wait "$operation" release
done
