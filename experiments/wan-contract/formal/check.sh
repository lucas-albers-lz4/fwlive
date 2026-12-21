#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
jar="$scratch/tla2tools.jar"
cp "${TLA2TOOLS_JAR:?set TLA2TOOLS_JAR to the project TLC jar}" "$jar"
echo "936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88  $jar" | sha256sum -c -
cp "$here/WanReloadLifecycle.tla" "$here/WanReloadOrder.tla" "$here/WanReloadEdits.tla" "$scratch/"
cd "$scratch"
check() {
	local policy=$1 code=$2 expected=$3 status=0 model=${5:-WanReloadLifecycle}
	{
		echo 'SPECIFICATION Spec'
		if [[ $model = WanReloadEdits ]]; then
			echo "CONSTANT Cached = $6"
			echo "INVARIANT $4"
		elif [[ $model = WanReloadOrder ]]; then
			echo "CONSTANT Mode = \"$policy\""
			echo 'INVARIANT Latest'
		else
			echo "CONSTANT Policy = \"$policy\""
			echo "INVARIANTS SingleOwner Independent $4"
			if [[ $policy = worker ]]; then
				echo 'PROPERTY AfterFinish'
			else
				echo 'PROPERTY CanRetry'
			fi
		fi
		echo 'CHECK_DEADLOCK FALSE'
	} > "$policy.cfg"
	timeout 60 java -XX:+UseParallelGC -cp "$jar" tlc2.TLC -workers 1 \
		-metadir "$policy" -config "$policy.cfg" "$model" >"$policy.log" 2>&1 || status=$?
	if [[ $status != "$code" ]] || ! grep -Fq "$expected" "$policy.log"; then
		cat "$policy.log" >&2
		exit 1
	fi
	echo "$policy: $expected"
	grep -E '^State [0-9]+:|distinct states found|^Error: Invariant' "$policy.log"
}
check slot 12 'Invariant NoLateApply is violated' NoLateApply
check expire 12 'Invariant SingleOwner is violated' ''
check refuse 13 'Temporal properties were violated' NoLateApply
check worker 13 'Temporal properties were violated' NoLateApply
check global 12 'Invariant Independent is violated' NoLateApply
check witness 0 'Model checking completed. No error has been found.' NoLateApply
check parallel 12 'Invariant Latest is violated' '' WanReloadOrder
check cached 12 'Invariant Latest is violated' '' WanReloadOrder
check serialized 0 'Model checking completed. No error has been found.' '' WanReloadOrder

check freshEdits 0 'Model checking completed. No error has been found.' NoRegression WanReloadEdits FALSE
check cachedEdits 12 'Invariant NoRegression is violated' NoRegression WanReloadEdits TRUE
check duringEdit 12 'Invariant AlwaysCurrent is violated' AlwaysCurrent WanReloadEdits FALSE
