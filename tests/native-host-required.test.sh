#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=scripts/lib/native-contracts.sh
source scripts/lib/native-contracts.sh
for report in 'SKIP: missing cc' 'ok 1 - resolver # SKIP unavailable' 'ℹ skipped 1' 'OK (skipped=1)'; do
	if native_assert_no_skips /dev/stdin <<<"$report" >/dev/null; then
		echo "Accepted skip: $report" >&2
		exit 1
	fi
done
native_assert_no_skips /dev/stdin <<<'# skipped 0'

modules=$(mktemp -d)
trap 'rm -rf "$modules"' EXIT
touch "$modules"/{fs,uci,resolv}.so

# Stub only for the runner test. Check failures in a fresh errexit shell
# because calling the function in an if condition suppresses Bash errexit.
probe() {
	bash -euo pipefail -c '
		source scripts/lib/native-contracts.sh
		NODE=node
		FWLIVE_TEST_UCI_NATIVE=/bin/true
		FWLIVE_NATIVE_UCI=/bin/true
		UCODE_BIN=/bin/true
		UCODE_MODULE_DIR=$2
		native_poll() { echo poll; }
		native_rules() { echo rules; }
		native_wan() { echo wan; }
		native_status() { echo status; }
		native_request() { echo request; }
		case "$1" in
			missing) FWLIVE_TEST_UCI_NATIVE=/does/not/exist ;;
			missing-module) UCODE_MODULE_DIR=/missing ;;
			module) UCODE_BIN=/bin/false ;;
			failed) native_rules() { false; echo unexpected; } ;;
			skipped) native_poll() { echo "SKIP: missing helper"; } ;;
		esac
		native_run_required "$2/contracts.log"
	' bash "$1" "$modules"
}
pass=$(probe pass)
[[ "$(sed '/^== native /d' <<<"$pass")" == $'poll\nrules\nwan\nstatus\nrequest' ]]
for scenario in missing missing-module module failed skipped; do
	if probe "$scenario" >/dev/null 2>&1; then
		echo "Ignored $scenario failure" >&2
		exit 1
	fi
done
echo 'PASS: native host prerequisites, five contract groups, failures and skip reports'
