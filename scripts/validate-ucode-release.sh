#!/bin/sh
# SPDX-License-Identifier: Apache-2.0

set -eu

: "${UTEST_SOURCE:?Set UTEST_SOURCE to the absolute path to the pinned utest src directory}"
export UTEST_SOURCE
cd "$(dirname "$0")/.."

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM

printf 'print(ARGV[0]);\n' > "$scratch/argv.uc"
argv_first=$(ucode "$scratch/argv.uc" -- sentinel)
case "$argv_first" in
	sentinel)
		# The 24.10 CLI omits the separator from file-mode ARGV.
		# shellcheck disable=SC2016
		set -- -e 's/-- "\$opts"/-- utest "$opts"/'
		;;
	--)
		set --
		;;
	*)
		printf 'Unexpected ucode file-mode ARGV[0]: %s\n' "$argv_first" >&2
		exit 1
		;;
esac

# Expand UTEST_SOURCE when the temporary launcher runs.
# shellcheck disable=SC2016
sed -e 's|^UTEST_SRC=.*|UTEST_SRC="$UTEST_SOURCE"|' "$@" \
	"$UTEST_SOURCE/utest.sh" > "$scratch/utest"

ucode experiments/ucode-release-checks/runtime.uc
node tests/fwlive-ucode-classifier.test.js
sh "$scratch/utest" -j 1 -s "${FWLIVE_UTEST_SEED:-4182}" \
	experiments/ucode-release-checks/resolver_test.uc
