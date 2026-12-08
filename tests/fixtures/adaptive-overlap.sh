#!/bin/sh
set -eu
# shellcheck disable=SC1090
. "$1"
export POLL_LINES_MAX=2000
export FWLIVE_ADAPTIVE_OFF_FILE="$2/off"
export FWLIVE_ADAPTIVE_STATE_FILE="$2/state"
fail() { echo "adaptive overlap FAIL: $*" >&2; exit 1; }
reset() { rm -f "$FWLIVE_ADAPTIVE_STATE_FILE"; }
plan() {
	# shellcheck disable=SC2046
	set -- $(fwlive_adaptive_plan "$1" 1)
	planned_lines=$1
	planned_cap=$4
}
state() {
	# shellcheck disable=SC2046
	set -- $(fwlive_adaptive_read_state)
	cap=$2
	warm=$4
	shed=$5
	bound=$7
}

# Two 250-line polls were planned at the same cap; the first raises it.
reset
fwlive_adaptive_record 900 2000
plan 2000
old_cap=$planned_cap
fwlive_adaptive_record 150 250 "$old_cap"
fwlive_adaptive_record 600 250 "$old_cap"
state
[ "$cap" = 500 ] && [ "$warm" = 0 ] || fail "late warm shrank cap or changed phase: $(fwlive_adaptive_read_state)"

# A late cool sample cannot reset the current warm one-halve latch.
reset
fwlive_adaptive_record 900 2000
fwlive_adaptive_record 150 250
plan 2000
old_cap=$planned_cap
fwlive_adaptive_record 600 500 "$old_cap"
fwlive_adaptive_record 150 500 "$old_cap"
fwlive_adaptive_record 600 250 250
state
[ "$cap" = 250 ] && [ "$warm" = 1 ] || fail "late cool reset warm latch: $(fwlive_adaptive_read_state)"

# Late hot feedback sheds, but cannot relax a newer representative estimate.
reset
plan 2000
old_cap=$planned_cap
fwlive_adaptive_record 900 2000 "$old_cap"
fwlive_adaptive_record 500 250 250
state
[ "$bound" = 250 ] || fail "expected representative bound 250"
fwlive_adaptive_record 900 2000 "$old_cap"
state
[ "$bound" = 250 ] && [ "$shed" = 1 ] || fail "late hot inflated bound or failed to shed"
fwlive_adaptive_record 150 250 250
state
[ "$cap" = 250 ] || fail "late hot enabled excessive growth"
fwlive_adaptive_record 150 250 250
state
[ "$cap" = 500 ] || fail "recovery did not resume after representative feedback"

# A fresh short warm result is authoritative, as is a hot short request.
reset
fwlive_adaptive_record 40 2000
plan 400
fwlive_adaptive_record 800 "$planned_lines" "$planned_cap"
state
[ "$cap" = 200 ] && [ "$warm" = 1 ] || fail "fresh short warm ignored"
reset
fwlive_adaptive_record 40 2000
plan 100
fwlive_adaptive_record 900 "$planned_lines" "$planned_cap"
state
[ "$cap" = 100 ] && [ "$shed" = 1 ] || fail "short hot did not shed at a probeable cap"
plan 100
fwlive_adaptive_record 100 "$planned_lines" "$planned_cap"
state
[ "$shed" = 0 ] || fail "short requester could not clear hot state"
plan 100
fwlive_adaptive_record 100 "$planned_lines" "$planned_cap"
state
[ "$cap" -gt 100 ] || fail "short requester could not recover"
printf 'adaptive overlap fixture passed\n'
