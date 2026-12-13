# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=sh
# Sourced by native.sh. Coordinate distinct clients at the unlocked reload.
: "${WORK:?run native.sh --concurrent}"
await_file() {
	attempt=0
	while [ ! -f "$1" ]; do
		[ -d "$WORK" ] || exit 1
		[ "$attempt" -lt 500 ] || fail "barrier timed out: $1"
		sleep 0.02
		attempt=$((attempt + 1))
	done
}
older_client() (
	# shellcheck disable=SC2329 # Called by the selected adapter.
	reload_firewall() {
		: >"$WORK/in-reload"
		await_file "$WORK/resume"
		case "$scenario" in *-aba) return 1 ;; esac
		return 0
	}
	case "$scenario" in
		enable-aba) enable_wan_logging ;;
		disable-*) disable_wan_logging ;;
		restore-enable)
			if restore_wan_log_baseline; then fail 'stale restore claimed success'; fi
			echo refused ;;
	esac
)
newer_client() {
	reply=$("${1}_wan_logging")
	case "$reply" in *'"ok":true,"changed":true'*) ;; *) fail "new $1: $reply" ;; esac
	assert_clean_delta 'pending edit after newer client'
}
for scenario in enable-aba disable-aba disable-enable restore-enable; do
	reset_fixture
	rm -f "$WORK/in-reload" "$WORK/resume"
	if [ "$scenario" != enable-aba ]; then setup_enabled; fi
	older_client >"$WORK/older" &
	older=$!
	# Release the client even if a newer operation fails an assertion.
	trap ': >"$WORK/resume"; wait "$older" || :; rm -rf "$WORK"' EXIT
	await_file "$WORK/in-reload"
	assert_clean_delta 'uncommitted edit at reload'
	initial=2
	if [ "$scenario" = enable-aba ]; then initial=3; fi
	[ "$(native get firewall.wide.log)" = "$initial" ] || fail 'unexpected first commit'
	cp "$FWLIVE_WAN_LOG_GENERATION_FILE" "$WORK/first-generation"
	case "$scenario" in
		enable-aba) newer_client disable; newer_client enable ;;
		disable-aba) newer_client enable; newer_client disable ;;
		*) newer_client enable ;;
	esac
	if cmp -s "$WORK/first-generation" "$FWLIVE_WAN_LOG_GENERATION_FILE"; then
		fail 'generation did not advance'
	fi
	cp "$FWLIVE_WAN_LOG_GENERATION_FILE" "$WORK/latest"
	cp "$WORK/config/firewall" "$WORK/committed"
	if [ "$scenario" != disable-aba ]; then cp "$FWLIVE_WAN_LOG_BASELINE_FILE" "$WORK/latest-marker"; fi
	: >"$WORK/resume"
	wait "$older" || fail 'older client failed'
	trap 'rm -rf "$WORK"' EXIT
	case "$scenario:$(cat "$WORK/older")" in
		*-aba:*'"error":"firewall_reload_failed"'*|disable-enable:*'"ok":true,"changed":true'*|restore-enable:refused) ;;
		*) fail "unexpected older reply: $(cat "$WORK/older")" ;;
	esac
	cmp -s "$WORK/committed" "$WORK/config/firewall" || fail 'older client changed later commit'
	cmp -s "$WORK/latest" "$FWLIVE_WAN_LOG_GENERATION_FILE" || fail 'older client changed generation'
	assert_clean_delta 'older client left pending edits'
	if [ "$scenario" = disable-aba ]; then
		[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker resurrected'
	else
		cmp -s "$WORK/latest-marker" "$FWLIVE_WAN_LOG_BASELINE_FILE" || fail 'newer marker changed'
		[ "$(native get firewall.wide.log)" = 3 ] || fail 'lost enabled mask'
		restore_wan_log_baseline || fail 'newer marker not restorable'
	fi
	[ "$(native get firewall.wide.log)" = 2 ] || fail 'wrong restored mask'
	[ ! -e "$FWLIVE_WAN_LOG_BASELINE_FILE" ] || fail 'marker not retired'
	echo "PASS $scenario"
done
