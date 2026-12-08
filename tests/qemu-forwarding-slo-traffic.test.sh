#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright 2026 Lucas Albers <lucas.b.albers@gmail.com>
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/fwlive-slo-traffic-test.XXXXXX")"
chmod 700 "$WORK"
fixture_pid=''
cleanup() {
	local status=$?
	trap - EXIT
	trap '' HUP INT TERM
	if [[ -n "$fixture_pid" ]]; then
		# The detached helper owns its timeout children. Fall back to its
		# PID if setsid has not established a group yet.
		kill -TERM -- "-$fixture_pid" 2>/dev/null || kill -TERM "$fixture_pid" 2>/dev/null || true
		wait "$fixture_pid" 2>/dev/null || true
	fi
	rm -rf "$WORK"
	exit "$status"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
BIN="$WORK/bin"
mkdir "$BIN"
# CI setup-node may install outside /usr/bin; retain the real parser in the isolated stub PATH.
ln -s "$(command -v node)" "$BIN/node"

cat >"$BIN/id" <<'STUB'
#!/bin/sh
[ "${1:-}" = -u ] && { echo 0; exit 0; }
exec /usr/bin/id "$@"
STUB
cat >"$BIN/ip" <<'STUB'
#!/bin/sh
if [ "${1:-}" = netns ] && [ "${2:-}" = list ]; then
	printf '%s\n' "${FWLIVE_SLO_LAN_NETNS:-fwlive-slo-lan}" "${FWLIVE_SLO_WAN_NETNS:-fwlive-slo-wan}"
	exit 0
fi
if [ "${1:-}" = netns ] && [ "${2:-}" = exec ]; then
	shift 3
	exec "$@"
fi
echo "unexpected ip invocation: $*" >&2
exit 2
STUB
cat >"$BIN/ping" <<'STUB'
#!/bin/sh
printf 'PING 198.51.100.2 (198.51.100.2): 56 data bytes\n'
if [ "${FWLIVE_SLO_TEST_PING_WAIT:-0}" = 1 ]; then
	sleep_pid=''
	stop_ping() {
		[ -z "$sleep_pid" ] || kill "$sleep_pid" 2>/dev/null || true
		[ -z "$sleep_pid" ] || wait "$sleep_pid" 2>/dev/null || true
		printf stopped >"$FWLIVE_SLO_TEST_PING_STOP_FILE"
		exit 0
	}
	trap stop_ping TERM
	printf ready >"$FWLIVE_SLO_TEST_PING_READY_FILE"
	while :; do /bin/sleep 30 & sleep_pid=$!; wait "$sleep_pid"; sleep_pid=''; done
fi
loss=${FWLIVE_SLO_TEST_PING_LOSS:-0}
received=4
[ "$loss" = 0 ] || received=3
printf '4 packets transmitted, %s received, %s%% packet loss, time 3ms\n' "$received" "$loss"
printf 'rtt min/avg/max/mdev = 0.1/0.2/0.3/0.05 ms\n'
STUB
cat >"$BIN/iperf3" <<'STUB'
#!/bin/sh
if [ "${1:-}" = --version ]; then
	echo 'iperf 3 test stub'
	exit 0
fi
if [ "${1:-}" = -s ]; then
	if [ "${FWLIVE_SLO_TEST_SERVER_WAIT:-0}" = 1 ]; then
		printf '{"server":"started"}\n'
		sleep_pid=''
		stop_server() {
			[ -z "$sleep_pid" ] || kill "$sleep_pid" 2>/dev/null || true
			[ -z "$sleep_pid" ] || wait "$sleep_pid" 2>/dev/null || true
			printf stopped >"$FWLIVE_SLO_TEST_SERVER_STOP_FILE"
			exit 0
		}
		trap stop_server TERM INT
		if [ -n "${FWLIVE_SLO_TEST_SERVER_READY_FILE:-}" ]; then
			printf ready >"$FWLIVE_SLO_TEST_SERVER_READY_FILE"
		fi
		while :; do /bin/sleep 30 & sleep_pid=$!; wait "$sleep_pid"; sleep_pid=''; done
	fi
	printf '{"end":{"sum_sent":{"retransmits":5}}}\n'
	exit 0
fi
printf '%s\n' "$*" >"$FWLIVE_SLO_TEST_ARGS_FILE"
if [ "${FWLIVE_SLO_TEST_CLIENT_WAIT:-0}" = 1 ]; then
	if [ "${FWLIVE_SLO_TEST_CLIENT_IGNORE_TERM:-0}" = 1 ]; then
		trap '' TERM
		printf '%s\n' "$$" >"$FWLIVE_SLO_TEST_CLIENT_PID_FILE"
		exec /bin/sleep 30
	fi
	sleep_pid=''
	stop_client() {
		[ -z "$sleep_pid" ] || kill "$sleep_pid" 2>/dev/null || true
		[ -z "$sleep_pid" ] || wait "$sleep_pid" 2>/dev/null || true
		printf stopped >"$FWLIVE_SLO_TEST_CLIENT_STOP_FILE"
		exit 143
	}
	trap stop_client TERM
	printf '%s\n' "$$" >"$FWLIVE_SLO_TEST_CLIENT_PID_FILE"
	while :; do /bin/sleep 30 & sleep_pid=$!; wait "$sleep_pid"; sleep_pid=''; done
fi
if [ "${FWLIVE_SLO_TEST_CLIENT_FAIL:-0}" = 1 ]; then
	echo 'iperf3 client stub: connection failed' >&2
	exit 1
fi
if [ "${FWLIVE_SLO_TEST_TIMED_CLIENT:-0}" = 1 ]; then
	/bin/sleep 0.1
fi
streams=1
rate=0
previous=
for arg in "$@"; do
	if [ "$previous" = -P ]; then streams=$arg; fi
	if [ "$previous" = -b ]; then rate=$arg; fi
	previous=$arg
done
connected_count=$streams
completed_count=$streams
[ "${FWLIVE_SLO_TEST_STREAM_MISMATCH:-0}" != 1 ] || connected_count=$((streams - 1))
make_rows() {
	count=$1
	rows=''
	i=0
	while [ "$i" -lt "$count" ]; do
		[ -z "$rows" ] || rows="$rows,"
		rows="${rows}{\"socket\":$((i + 3))}"
		i=$((i + 1))
	done
	printf '[%s]' "$rows"
}
if [ "${FWLIVE_SLO_TEST_UNKNOWN_STREAMS:-0}" = 1 ]; then
	printf '{"start":{"test_start":{"num_streams":%s}},"end":{"sum_received":{"bits_per_second":80000000000},"sum_sent":{"retransmits":7}}}\n' "$streams"
else
	connected=$(make_rows "$connected_count")
	completed=$(make_rows "$completed_count")
	printf '{"start":{"connected":%s,"test_start":{"num_streams":%s}},"end":{"streams":%s,"sum_received":{"bits_per_second":80000000000},"sum_sent":{"retransmits":7}}}\n' "$connected" "$streams" "$completed"
fi
STUB
cat >"$BIN/sleep" <<'STUB'
if [ "${FWLIVE_SLO_TEST_STARTUP_WAIT:-0}" = 1 ] && [ "${1:-}" = 1 ]; then
	printf started >"$FWLIVE_SLO_TEST_STARTUP_FILE"
	exec /bin/sleep 30
fi
exit 0
STUB
chmod +x "$BIN"/*

# A DEBUG trap gives the fixture control just before the parent registers the
# client. The timed child itself uses the real Bash builtins.
cat >"$WORK/capture-control" <<'STUB'
case "${0##*/}" in
	qemu-forwarding-slo-traffic.sh)
		observe_capture() {
			local command=$1 attempt
			[[ "$command" = 'CLIENT_PID=$!' ]] || return 0
			for ((attempt=0; attempt<250; attempt++)); do
				case "$FWLIVE_SLO_TEST_CAPTURE" in
					delay)
						if ! kill -0 "$!" 2>/dev/null; then
							printf completed >"$FWLIVE_SLO_TEST_CAPTURE_FILE"
							return 0
						fi
						;;
					cancel)
					if [[ -s "$FWLIVE_SLO_TEST_CLIENT_PID_FILE" &&
						-s "$FWLIVE_SLO_TEST_SERVER_READY_FILE" &&
						-s "$FWLIVE_SLO_TEST_PING_READY_FILE" ]]; then
							printf cancelling >"$FWLIVE_SLO_TEST_CAPTURE_FILE"
							kill -TERM "$BASHPID"
							return 0
						fi
						;;
				esac
				/bin/sleep 0.02
			done
		}
		trap 'observe_capture "$BASH_COMMAND"' DEBUG
		;;
esac
STUB

common_env=(
	"PATH=$BIN:/usr/bin:/bin"
	"TMPDIR=$WORK"
	"FWLIVE_SLO_IPERF3=$BIN/iperf3"
	"FWLIVE_SLO_LAN_NETNS=fwlive-slo-lan"
	"FWLIVE_SLO_WAN_NETNS=fwlive-slo-wan"
	"FWLIVE_SLO_TEST_ARGS_FILE=$WORK/iperf-args"
)
capture_invalid_sample() {
	output_file=$1
	shift
	if "$@" >"$output_file" 2>"$output_file.stderr"; then
		echo 'traffic helper unexpectedly accepted an invalid sample' >&2
		exit 1
	fi
}
output="$(env "${common_env[@]}" FWLIVE_SLO_TEST_TIMED_CLIENT=1 "$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label stream-test --bitrate 80G --streams 4 --duration 1 --ping-count 4)"
grep -q 'aggregate_bitrate_bps=80000000000 per_stream_bitrate_bps=20000000000 streams=4 requested_streams=4 observed_streams=4 connected_streams=4 completed_streams=4 stream_evidence_mismatch=0 effective_aggregate_bitrate_bps=80000000000' <<<"$output" || {
	echo "aggregate bitrate/stream output is incorrect: $output" >&2
	exit 1
}
grep -q 'retransmits=7 ping_loss_pct=0' <<<"$output" || {
	echo "retransmit/ping-loss output is missing: $output" >&2
	exit 1
}
grep -q -- '-P 4 -b 20000000000' "$WORK/iperf-args" || {
	echo 'iperf3 did not receive the divided per-stream bitrate' >&2
	exit 1
}
grep -q '^SLO_ARTIFACT name=iperf-client.json data_b64=' <<<"$output" || {
	echo 'raw iperf client output was not retained' >&2
	exit 1
}
grep -Eq 'generator_cpu_pct=[0-9]+([.][0-9]+)?' <<<"$output" || {
	echo 'client timing did not produce a numeric generator CPU metric' >&2
	exit 1
}
timing_b64=$(sed -n 's/^SLO_ARTIFACT name=iperf-time.txt data_b64=//p' <<<"$output")
timing_text=$(printf '%s' "$timing_b64" | base64 -d)
grep -Eq '^SLO_TIME user_s=[0-9.]+ sys_s=[0-9.]+ real_s=[0-9.]+' <<<"$timing_text" || {
	echo 'client timing did not retain the SLO_TIME artifact' >&2
	exit 1
}

delayed_output="$(env "${common_env[@]}" BASH_ENV="$WORK/capture-control" \
	FWLIVE_SLO_TEST_CAPTURE=delay FWLIVE_SLO_TEST_CAPTURE_FILE="$WORK/timed-before-capture" \
	FWLIVE_SLO_TEST_TIMED_CLIENT=1 "$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label delayed-wait --duration 1 --ping-count 4)"
[[ -s "$WORK/timed-before-capture" ]] || {
	echo 'timing fixture did not complete the client before capture' >&2
	exit 1
}
timing_b64=$(sed -n 's/^SLO_ARTIFACT name=iperf-time.txt data_b64=//p' <<<"$delayed_output")
timing_text=$(printf '%s' "$timing_b64" | base64 -d)
awk '/^SLO_TIME / { split($4, real, "="); measured = real[2] }
	END { exit !(measured >= 0.09) }' <<<"$timing_text" || {
	echo "client timing lost lifetime before the parent waited: $timing_text" >&2
	exit 1
}
grep -Eq 'generator_cpu_pct=[0-9]+([.][0-9]+)?' <<<"$delayed_output" || {
	echo 'completed client did not retain a numeric CPU metric' >&2
	exit 1
}

rounded_output="$(env "${common_env[@]}" "$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label rounding-test --bitrate 100M --streams 3 --duration 1 --ping-count 4)"
grep -q 'aggregate_bitrate_bps=100000000 per_stream_bitrate_bps=33333333 streams=3 requested_streams=3 observed_streams=3 connected_streams=3 completed_streams=3 stream_evidence_mismatch=0 effective_aggregate_bitrate_bps=99999999' <<<"$rounded_output" || {
	echo 'non-divisible aggregate rate was not accurately reported' >&2
	exit 1
}

if env "${common_env[@]}" "$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label invalid-stream --streams 65 >/dev/null 2>&1; then
	echo 'stream count over the supported bound was accepted' >&2
	exit 1
fi

capture_invalid_sample "$WORK/mismatch-output" env "${common_env[@]}" FWLIVE_SLO_TEST_STREAM_MISMATCH=1 \
	"$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label stream-mismatch --streams 4 --duration 1 --ping-count 4
mismatch_output="$(cat "$WORK/mismatch-output")"
grep -q 'SLO_SAMPLE status=invalid .*reason=iperf_observed_stream_count_unknown,iperf_stream_evidence_mismatch' <<<"$mismatch_output" || {
	echo 'observed stream disagreement did not invalidate the sample' >&2
	exit 1
}

capture_invalid_sample "$WORK/unknown-streams-output" env "${common_env[@]}" FWLIVE_SLO_TEST_UNKNOWN_STREAMS=1 \
	"$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label unknown-streams --streams 4 --duration 1 --ping-count 4
unknown_streams_output="$(cat "$WORK/unknown-streams-output")"
grep -q 'SLO_SAMPLE status=invalid .*reason=iperf_observed_stream_count_unknown' <<<"$unknown_streams_output" || {
	echo 'unknown actual stream count did not invalidate the sample' >&2
	exit 1
}

capture_invalid_sample "$WORK/invalid-output" env "${common_env[@]}" FWLIVE_SLO_TEST_PING_LOSS=25 \
	"$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label invalid-traffic --bitrate 100M --streams 2 --duration 1 --ping-count 4
invalid_output="$(cat "$WORK/invalid-output")"
grep -q 'SLO_SAMPLE status=invalid reason=ping_packet_loss' <<<"$invalid_output" || {
	echo 'ping loss did not invalidate the traffic sample' >&2
	exit 1
}
grep -q '^SLO_ARTIFACT name=ping.txt data_b64=' <<<"$invalid_output" || {
	echo 'raw ping output was not retained for an invalid sample' >&2
	exit 1
}

server_stopped="$WORK/server-stopped"
fail_started="$(date +%s%N)"
capture_invalid_sample "$WORK/failed-client-output" timeout 8s env "${common_env[@]}" \
	FWLIVE_SLO_TEST_SERVER_WAIT=1 FWLIVE_SLO_TEST_CLIENT_FAIL=1 \
	FWLIVE_SLO_TEST_SERVER_STOP_FILE="$server_stopped" \
	"$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label failed-client --duration 1 --ping-count 4
failed_client_output="$(cat "$WORK/failed-client-output")"
fail_elapsed_ms=$(( ($(date +%s%N) - fail_started) / 1000000 ))
grep -q 'SLO_SAMPLE status=invalid .*iperf_client_failed' <<<"$failed_client_output" || {
	echo 'failed client did not produce an invalid sample' >&2
	exit 1
}
grep -q '^SLO_ARTIFACT name=iperf-server.json data_b64=' <<<"$failed_client_output" || {
	echo 'failed client sample did not retain server raw output' >&2
	exit 1
}
grep -q '^SLO_ARTIFACT name=iperf-client.stderr data_b64=' <<<"$failed_client_output" || {
	echo 'failed client sample did not retain client error output' >&2
	exit 1
}
grep -q '^SLO_ARTIFACT name=ping.txt data_b64=' <<<"$failed_client_output" || {
	echo 'failed client sample did not retain ping raw output' >&2
	exit 1
}
[[ -s "$server_stopped" ]] || {
	echo 'failed client did not terminate its waiting iperf server' >&2
	exit 1
}
(( fail_elapsed_ms <= 3000 )) || {
	echo "failed client cleanup was not prompt (${fail_elapsed_ms}ms)" >&2
	exit 1
}

if env "${common_env[@]}" FWLIVE_SLO_TEST_PING_LOSS=25 \
	"$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label direct-invalid-status --duration 1 --ping-count 4 >/dev/null 2>&1; then
	echo 'standalone traffic helper returned success for an invalid sample' >&2
	exit 1
fi

run_cancellation() {
	local mode=$1 prefix="$WORK/cancel-$1" cancel_tmp cancel_start cancel_stop
	local cancel_client_stopped cancel_server_stopped cancel_ping_stopped cancel_client_pid
	local cancel_output cancel_stderr cancel_status cancel_started_ns cancel_elapsed_ms
	local server_ready="$prefix-server-ready" ping_ready="$prefix-ping-ready" ignore_client_term=0
	local client_pid client_stat stopped
	local required_stops=()
	local capture_env=()
	cancel_tmp="$prefix-tmp"
	mkdir -m 700 "$cancel_tmp"
	cancel_start="$prefix-start"
	cancel_stop="$prefix-stop"
	cancel_client_stopped="$prefix-client-stopped"
	cancel_server_stopped="$prefix-server-stopped"
	cancel_ping_stopped="$prefix-ping-stopped"
	cancel_client_pid="$prefix-client-pid"
	cancel_output="$prefix-output"
	cancel_stderr="$prefix-stderr"
	if [[ "$mode" = before-capture ]]; then
		capture_env=("BASH_ENV=$WORK/capture-control" FWLIVE_SLO_TEST_CAPTURE=cancel
			"FWLIVE_SLO_TEST_CAPTURE_FILE=$prefix-capture")
	fi
	if [[ "$mode" = slow-client ]]; then
		ignore_client_term=1
	fi
	setsid env "${common_env[@]}" "${capture_env[@]}" TMPDIR="$cancel_tmp" \
		FWLIVE_SLO_TEST_SERVER_WAIT=1 FWLIVE_SLO_TEST_SERVER_STOP_FILE="$cancel_server_stopped" \
		FWLIVE_SLO_TEST_SERVER_READY_FILE="$server_ready" \
		FWLIVE_SLO_TEST_PING_WAIT=1 FWLIVE_SLO_TEST_PING_STOP_FILE="$cancel_ping_stopped" \
		FWLIVE_SLO_TEST_PING_READY_FILE="$ping_ready" \
		FWLIVE_SLO_TEST_CLIENT_WAIT=1 FWLIVE_SLO_TEST_CLIENT_PID_FILE="$cancel_client_pid" \
		FWLIVE_SLO_TEST_CLIENT_IGNORE_TERM="$ignore_client_term" \
		FWLIVE_SLO_TEST_CLIENT_STOP_FILE="$cancel_client_stopped" \
		FWLIVE_SLO_TRAFFIC_START_FILE="$cancel_start" FWLIVE_SLO_TRAFFIC_STOP_FILE="$cancel_stop" \
		"$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
		--label cancelled --duration 10 --ping-count 4 >"$cancel_output" 2>"$cancel_stderr" &
	fixture_pid=$!
	for _ in $(seq 1 100); do
		[[ -s "$cancel_client_pid" && -s "$server_ready" && -s "$ping_ready" ]] && break
		sleep 0.05
	done
	[[ -s "$cancel_client_pid" && -s "$server_ready" && -s "$ping_ready" ]] || {
		cat "$cancel_stderr" >&2
		echo "$mode cancellation fixture did not reach client, server, and ping readiness" >&2
		return 1
	}
	cancel_started_ns=$(date +%s%N)
	case "$mode" in
		process-group) kill -TERM -- "-$fixture_pid" ;;
		helper-pid|slow-client) kill -TERM "$fixture_pid" ;;
		before-capture)
			for _ in $(seq 1 100); do
				[[ -s "$prefix-capture" ]] && break
				sleep 0.05
			done
			[[ -s "$prefix-capture" ]] || {
				echo 'cancellation fixture missed the PID capture window' >&2
				return 1
			}
			;;
	esac
	cancel_status=0
	wait "$fixture_pid" || cancel_status=$?
	fixture_pid=''
	cancel_elapsed_ms=$(( ($(date +%s%N) - cancel_started_ns) / 1000000 ))
	if [[ "$mode" = slow-client ]]; then
		client_pid=$(cat "$cancel_client_pid")
		if { IFS= read -r client_stat <"/proc/$client_pid/stat"; } 2>/dev/null &&
			[[ "${client_stat##*) }" != Z\ * ]]; then
			kill -KILL "$client_pid" 2>/dev/null || true
			echo "$mode cancellation returned while the client was still running" >&2
			return 1
		fi
	else
		required_stops+=("$cancel_client_stopped")
	fi
	[[ "$cancel_status" = 143 ]] || {
		cat "$cancel_stderr" >&2
		echo "$mode cancellation status=$cancel_status want 143" >&2
		return 1
	}
	(( cancel_elapsed_ms <= 3000 )) || {
		echo "$mode cancellation was not prompt (${cancel_elapsed_ms}ms)" >&2
		return 1
	}
	[[ -e "$cancel_start" && -e "$cancel_stop" ]] || {
		echo "$mode cancellation did not complete the start/stop marker handshake" >&2
		return 1
	}
	for stopped in "${required_stops[@]}" "$cancel_server_stopped" "$cancel_ping_stopped"; do
		[[ -s "$stopped" ]] || {
			echo "$mode cancellation left an owned process running: $stopped" >&2
			return 1
		}
	done
	if grep -Eq '^(SLO_SAMPLE|SLO_ARTIFACT) ' "$cancel_output"; then
		echo "$mode cancellation emitted a partial sample or artifact" >&2
		return 1
	fi
	if grep -Eq 'wait:|No such file|unbound variable' "$cancel_stderr"; then
		cat "$cancel_stderr" >&2
		echo "$mode cancellation continued into sample processing after cleanup" >&2
		return 1
	fi
	leftover_cancel_work=$(find "$cancel_tmp" -mindepth 1 -maxdepth 1 -type d -name 'fwlive-slo-traffic.*' -print -quit)
	[[ -z "$leftover_cancel_work" ]] || {
		echo "$mode cancellation left temporary work behind: $leftover_cancel_work" >&2
		return 1
	}
}
run_cancellation process-group
run_cancellation helper-pid
run_cancellation before-capture
run_cancellation slow-client

pre_tmp="$WORK/cancel-prestart-tmp"
mkdir -m 700 "$pre_tmp"
pre_start="$WORK/cancel-prestart-start"
pre_stop="$WORK/cancel-prestart-stop"
pre_started="$WORK/cancel-prestart-waiting"
pre_server_stopped="$WORK/cancel-prestart-server-stopped"
pre_server_ready="$WORK/cancel-prestart-server-ready"
pre_output="$WORK/cancel-prestart-output"
pre_stderr="$WORK/cancel-prestart-stderr"
setsid env "${common_env[@]}" TMPDIR="$pre_tmp" \
	FWLIVE_SLO_TEST_STARTUP_WAIT=1 FWLIVE_SLO_TEST_STARTUP_FILE="$pre_started" \
	FWLIVE_SLO_TEST_SERVER_WAIT=1 FWLIVE_SLO_TEST_SERVER_STOP_FILE="$pre_server_stopped" \
	FWLIVE_SLO_TEST_SERVER_READY_FILE="$pre_server_ready" \
	FWLIVE_SLO_TRAFFIC_START_FILE="$pre_start" FWLIVE_SLO_TRAFFIC_STOP_FILE="$pre_stop" \
	"$ROOT/scripts/qemu-forwarding-slo-traffic.sh" \
	--label prestart-cancelled --duration 10 --ping-count 4 >"$pre_output" 2>"$pre_stderr" &
fixture_pid=$!
for _ in $(seq 1 100); do
	[[ -s "$pre_started" && -s "$pre_server_ready" ]] && break
	sleep 0.05
done
[[ -s "$pre_started" && -s "$pre_server_ready" ]] || {
	cat "$pre_stderr" >&2
	echo 'pre-start cancellation fixture did not reach startup wait and server readiness' >&2
	exit 1
}
kill -TERM -- "-$fixture_pid"
pre_status=0
wait "$fixture_pid" || pre_status=$?
fixture_pid=''
[[ "$pre_status" = 143 ]] || {
	cat "$pre_stderr" >&2
	echo "pre-start cancellation status=$pre_status want 143" >&2
	exit 1
}
[[ ! -e "$pre_start" && ! -e "$pre_stop" ]] || {
	echo 'pre-start cancellation created a sample marker before the sample started' >&2
	exit 1
}
[[ -s "$pre_server_stopped" ]] || {
	echo 'pre-start cancellation left the owned server running' >&2
	exit 1
}
if grep -Eq '^(SLO_SAMPLE|SLO_ARTIFACT) ' "$pre_output"; then
	echo 'pre-start cancellation emitted a sample or artifact' >&2
	exit 1
fi
leftover_pre_work=$(find "$pre_tmp" -mindepth 1 -maxdepth 1 -type d -name 'fwlive-slo-traffic.*' -print -quit)
[[ -z "$leftover_pre_work" ]] || {
	echo "pre-start cancellation left temporary work behind: $leftover_pre_work" >&2
	exit 1
}

echo 'qemu forwarding SLO traffic tests passed'
