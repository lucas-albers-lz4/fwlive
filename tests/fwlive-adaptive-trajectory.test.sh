#!/usr/bin/env bash
# Cadence-independent adaptive-cap trajectories (#1241).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADAPTIVE_SH="$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh"

die() { echo "fwlive-adaptive-trajectory test FAIL: $*" >&2; exit 1; }
ok() { echo "fwlive-adaptive-trajectory test OK: $*"; }

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
export POLL_LINES_MAX=2000
unset FWLIVE_ADAPTIVE

# Run a scripted duration sequence at a fixed clock cadence. Prints the
# plan-limit sequence (effective_limit per poll). Clock is only the
# completed_cs prior-decision marker; the decision must not use elapsed time.
run_plans() {
	local interval_cs=$1
	shift
	local durations="$*"
	(
		FWLIVE_ADAPTIVE_STATE_FILE="$WORKDIR/traj-$$-$interval_cs.json"
		FWLIVE_ADAPTIVE_OFF_FILE="$WORKDIR/traj-$$-$interval_cs.off"
		export FWLIVE_ADAPTIVE_STATE_FILE FWLIVE_ADAPTIVE_OFF_FILE POLL_LINES_MAX
		# shellcheck disable=SC1090
		. "$ADAPTIVE_SH"
		_clock=$interval_cs
		fwlive_adaptive_clock_cs() { printf '%s\n' "$_clock"; }
		rm -f "$FWLIVE_ADAPTIVE_STATE_FILE" "$FWLIVE_ADAPTIVE_OFF_FILE"
		_seq=
		for _ms in $durations; do
			_plan=$(fwlive_adaptive_plan 2000)
			_limit=${_plan%% *}
			_seq="${_seq:+$_seq }$_limit"
			fwlive_adaptive_record "$_ms" "$_limit"
			_clock=$((_clock + interval_cs))
		done
		printf '%s\n' "$_seq"
	)
}

# Cost-based workload: duration_ms = served * us_per_line / 1000.
run_cost_plans() {
	local interval_cs=$1 us_per_line=$2 n=$3
	shift 3
	local requests=("$@")
	[ "${#requests[@]}" -gt 0 ] || requests=(2000)
	(
		FWLIVE_ADAPTIVE_STATE_FILE="$WORKDIR/cost-$$-$interval_cs.json"
		FWLIVE_ADAPTIVE_OFF_FILE="$WORKDIR/cost-$$-$interval_cs.off"
		export FWLIVE_ADAPTIVE_STATE_FILE FWLIVE_ADAPTIVE_OFF_FILE POLL_LINES_MAX
		# shellcheck disable=SC1090
		. "$ADAPTIVE_SH"
		_clock=$interval_cs
		fwlive_adaptive_clock_cs() { printf '%s\n' "$_clock"; }
		rm -f "$FWLIVE_ADAPTIVE_STATE_FILE" "$FWLIVE_ADAPTIVE_OFF_FILE"
		_seq=
		_i=0
		while [ "$_i" -lt "$n" ]; do
			_request=${requests[_i % ${#requests[@]}]}
			_plan=$(fwlive_adaptive_plan "$_request")
			_limit=${_plan%% *}
			_seq="${_seq:+$_seq }$_limit"
			_ms=$((_limit * us_per_line / 1000))
			fwlive_adaptive_record "$_ms" "$_limit"
			_clock=$((_clock + interval_cs))
			_i=$((_i + 1))
		done
		printf '%s\n' "$_seq"
	)
}

# Overload-then-recovery: first hot_n polls are 900 ms, then cost-based.
run_recovery_plans() {
	local interval_cs=$1 us_per_line=$2 hot_n=$3 n=$4
	(
		FWLIVE_ADAPTIVE_STATE_FILE="$WORKDIR/rec-$$-$interval_cs.json"
		FWLIVE_ADAPTIVE_OFF_FILE="$WORKDIR/rec-$$-$interval_cs.off"
		export FWLIVE_ADAPTIVE_STATE_FILE FWLIVE_ADAPTIVE_OFF_FILE POLL_LINES_MAX
		# shellcheck disable=SC1090
		. "$ADAPTIVE_SH"
		_clock=$interval_cs
		fwlive_adaptive_clock_cs() { printf '%s\n' "$_clock"; }
		rm -f "$FWLIVE_ADAPTIVE_STATE_FILE" "$FWLIVE_ADAPTIVE_OFF_FILE"
		_seq=
		_i=0
		while [ "$_i" -lt "$n" ]; do
			_plan=$(fwlive_adaptive_plan 2000)
			_limit=${_plan%% *}
			_seq="${_seq:+$_seq }$_limit"
			if [ "$_i" -lt "$hot_n" ]; then
				_ms=900
			else
				_ms=$((_limit * us_per_line / 1000))
			fi
			fwlive_adaptive_record "$_ms" "$_limit"
			_clock=$((_clock + interval_cs))
			_i=$((_i + 1))
		done
		printf '%s\n' "$_seq"
	)
}

# T1 — for every scenario, the limit sequence at 100 cs equals 500 cs.
t1_eq() {
	local name=$1 short=$2 long=$3
	[ "$short" = "$long" ] || die "T1 $name: 100cs [$short] != 500cs [$long]"
	ok "T1 $name cadence-equal"
}

_steady75_100=$(run_cost_plans 100 75 12)
_steady75_500=$(run_cost_plans 500 75 12)
t1_eq "steady-cool-75us" "$_steady75_100" "$_steady75_500"

_steady200_100=$(run_cost_plans 100 200 12)
_steady200_500=$(run_cost_plans 500 200 12)
t1_eq "steady-warm-200us" "$_steady200_100" "$_steady200_500"

_rec_100=$(run_recovery_plans 100 75 4 16)
_rec_500=$(run_recovery_plans 500 75 4 16)
t1_eq "overload-then-recovery" "$_rec_100" "$_rec_500"

_scripted_100=$(run_plans 100 150 40 40 40 150 150 150)
_scripted_500=$(run_plans 500 150 40 40 40 150 150 150)
t1_eq "scripted-cool-cold" "$_scripted_100" "$_scripted_500"

# T2 — a steady scenario reaches a value within N polls and never leaves it.
t2_stable() {
	local name=$1 seq=$2 n=$3
	# shellcheck disable=SC2086
	set -- $seq
	[ "$#" -ge "$n" ] || die "T2 $name: too few polls ($# < $n)"
	local i=0 stable=${seq##* }
	for _l in "$@"; do
		i=$((i + 1))
		[ "$i" -lt "$n" ] || [ "$_l" = "$stable" ] || \
			die "T2 $name: unstable at or after poll $n: $seq"
	done
	ok "T2 $name reaches $stable and stays"
}

t2_stable "steady-cool-75us-100cs" "$_steady75_100" 8
t2_stable "steady-cool-75us-500cs" "$_steady75_500" 8
t2_stable "steady-warm-200us-100cs" "$_steady200_100" 8
t2_stable "steady-warm-200us-500cs" "$_steady200_500" 8

# At 900us per line, a 1000-line probe goes hot. The next probes should
# settle near the 500ms recovery threshold without crossing 800ms again.
_mid_band=$(run_cost_plans 100 900 14 1000)
t2_stable "mid-band-900us-1000-lines" "$_mid_band" 8
# shellcheck disable=SC2086
set -- $_mid_band
[ "$1" = 1000 ] || die "mid-band initial request was not served"
shift
for _limit in "$@"; do
	[ "$((_limit * 900 / 1000))" -le 500 ] || die "mid-band probe exceeded 500ms: $_mid_band"
done

# Two requesters share one cap. A 250-line result at 500ms is healthy enough
# to exit hot shedding but does not justify a larger request at this cost.
_mixed=$(run_cost_plans 100 2000 14 1000 400)
t2_stable "mixed-2000us-1000-and-400-lines" "$_mixed" 3
# shellcheck disable=SC2086
set -- $_mixed
[ "$1" = 1000 ] || die "mixed initial request was not served"
shift
for _limit in "$@"; do
	[ "$_limit" = 250 ] || die "mixed clients should hold the shared floor: $_mixed"
done

# The first healthy warm sample after a cool probe should keep the recovery
# going. At 500us per line, 250 and 500 must not alternate indefinitely.
_rec_mid_band=$(run_recovery_plans 100 500 1 12)
t2_stable "post-hot-500us" "$_rec_mid_band" 6
[ "${_rec_mid_band##* }" = 1000 ] || die "post-hot recovery should settle at 1000: $_rec_mid_band"

# A later healthy warm completion must not halve an older plan's limit.
(
	FWLIVE_ADAPTIVE_STATE_FILE="$WORKDIR/overlap.json"
	# shellcheck disable=SC1090
	. "$ADAPTIVE_SH"
	fwlive_adaptive_record 900 2000
	_first=$(fwlive_adaptive_plan 500)
	_second=$(fwlive_adaptive_plan 2000)
	[ "${_first%% *} ${_second%% *}" = '250 250' ] || die 'overlap plans should share the old cap'
	fwlive_adaptive_record 150 "${_first%% *}"
	fwlive_adaptive_record 240 "${_second%% *}"
	_plan=$(fwlive_adaptive_plan 2000)
	[ "${_plan%% *}" -eq 500 ] || die "late healthy completion lowered the cap: $_plan"
	ok 'overlapping healthy polls retain the raised cap'
)

# A cheap sample must account for the recent, more expensive poll. The
# 500 ms sample uses the full budget at 250 lines, so it does not earn growth.
(
	FWLIVE_ADAPTIVE_STATE_FILE="$WORKDIR/mixed-cost.json"
	# shellcheck disable=SC1090
	. "$ADAPTIVE_SH"
	fwlive_adaptive_record 150 500
	for _i in {1..5}; do
		_plan=$(fwlive_adaptive_plan 2000)
		[ "${_plan%% *}" -eq 250 ] || die "expensive request exceeded its healthy budget: $_plan"
		fwlive_adaptive_record 500 "${_plan%% *}"
		_plan=$(fwlive_adaptive_plan 500)
		[ "${_plan%% *}" -eq 250 ] || die "cheap request exceeded the shared cap: $_plan"
		fwlive_adaptive_record 150 "${_plan%% *}"
		if fwlive_adaptive_is_hot; then die 'mixed healthy requests entered hot shedding'; fi
	done
	fwlive_adaptive_record 150 250
	_plan=$(fwlive_adaptive_plan 2000)
	[ "${_plan%% *}" -eq 500 ] || die "cap did not recover after both requests got cheaper: $_plan"
	ok 'mixed-cost polls settle and recover when both get faster'
)

# Exercise plan/record overlap with the real POSIX shells used by the helper.
for _shell in dash 'busybox ash'; do
	command -v "${_shell%% *}" >/dev/null || continue
	# shellcheck disable=SC2086
	$_shell "$ROOT/tests/fixtures/adaptive-overlap.sh" "$ADAPTIVE_SH" "$WORKDIR"
	ok "overlap and short-request feedback ($_shell)"
done

# T3 — a faster sample never yields a smaller cap than a slower one at the
# same retained limit.
(
	FWLIVE_ADAPTIVE_STATE_FILE="$WORKDIR/t3-state.json"
	FWLIVE_ADAPTIVE_OFF_FILE="$WORKDIR/t3-off"
	export FWLIVE_ADAPTIVE_STATE_FILE FWLIVE_ADAPTIVE_OFF_FILE POLL_LINES_MAX
	# shellcheck disable=SC1090
	. "$ADAPTIVE_SH"
	_prev_l=2000
	_prev_b=cool
	_prev_w=0
	_prev_c=1
	_faster_ms="40 75 150 200 400 500 600 900"
	_i=0
	_prev_ms=
	_prev_cap=
	for _ms in $_faster_ms; do
		_cap=$(fwlive_adaptive_compute_limit 2000 "$_ms" "$_prev_l" "$_prev_b" "$_prev_w" "$_prev_c" 0)
		if [ -n "$_prev_ms" ]; then
			[ "$_prev_cap" -ge "$_cap" ] || die \
				"T3 faster ${_prev_ms}ms cap=$_prev_cap < slower ${_ms}ms cap=$_cap at limit=$_prev_l"
		fi
		_prev_ms=$_ms
		_prev_cap=$_cap
		_i=$((_i + 1))
	done
	# Same check from a prior hot floor, and from a prior warm half.
	for _state in "250 hot 0" "1000 warm 1"; do
		# shellcheck disable=SC2086
		set -- $_state
		_prev_l=$1
		_prev_b=$2
		_prev_w=$3
		_prev_ms=
		_prev_cap=
		for _ms in $_faster_ms; do
			_cap=$(fwlive_adaptive_compute_limit "$_prev_l" "$_ms" "$_prev_l" "$_prev_b" "$_prev_w" "$_prev_c" 0)
			if [ -n "$_prev_ms" ]; then
				[ "$_prev_cap" -ge "$_cap" ] || die \
					"T3 faster ${_prev_ms}ms cap=$_prev_cap < slower ${_ms}ms cap=$_cap at $_prev_l/$_prev_b"
			fi
			_prev_ms=$_ms
			_prev_cap=$_cap
		done
	done
)
ok "T3 faster sample never yields a smaller cap"

echo "fwlive-adaptive-trajectory tests passed"
