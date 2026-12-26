# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=bash
# Test bodies shared by the optional local runner and strict native host job.

native_poll() {
	echo "== fwlive native poll, rules and reverse DNS contracts ==" >&2
	PATH="${FWLIVE_BUSYBOX_AWK_BIN}:${PATH}" bash experiments/ucode-rpcd-poll/test-contract.sh
	bash experiments/ucode-rpcd-poll/test-policy.sh
	echo "== C1 policy and dispatcher contracts ==" >&2
	UCODE_BIN="$(command -v "$UCODE_BIN")" UCODE_MODULE_DIR="${UCODE_MODULE_DIR:-}" \
		sh experiments/ucode-rpcd/c1/test.sh
	local -a ucode_args=("$UCODE_BIN")
	if [[ -n "${UCODE_MODULE_DIR:-}" ]]; then
		ucode_args+=(-L "$UCODE_MODULE_DIR")
	fi
	"$NODE" tests/fwlive-ucode-resolve.test.js "${ucode_args[@]}"
	"$NODE" tests/fwlive-rpc-contract.test.js --rules-worker "${ucode_args[@]}" \
		-S openwrt-feed/fwlive-poll-runtime/files/rules.uc
}

native_rules() {
	UCODE_BIN="$(command -v "$UCODE_BIN")" python3 experiments/ucode-rpcd/test-rules-uci.py -v
}

native_wan() {
	local mode interpreter_name
	local -a interpreter
	for interpreter_name in dash busybox; do
		interpreter=("$interpreter_name")
		if [[ "$interpreter_name" == busybox ]]; then
			interpreter+=(sh)
		fi
		for mode in --enable-reorder --disable-reorder --prerm --lock-wait --concurrent; do
			"${interpreter[@]}" experiments/wan-contract/native.sh "$mode"
		done
		"${interpreter[@]}" tests/fwlive-logging-native-budget.test.sh
		"${interpreter[@]}" tests/fwlive-logging-native-override.test.sh
		for mode in empty quoted; do
			"${interpreter[@]}" tests/fwlive-logging-native-budget.test.sh "$mode"
		done
		for mode in forward-reorder forward-wan-reorder already-on-reorder forward-named-after-marker \
			already-on-named-after-marker already-on-device-after-marker forward-anon-after-marker \
			rollback-replacement rollback-same-id rollback-multiline; do
			"${interpreter[@]}" tests/fwlive-logging-native-identity.test.sh "$mode"
		done
		for mode in operator-edit already-on-edit normal leading-zero equivalent-off; do
			"${interpreter[@]}" tests/fwlive-logging-native-restore-mask.test.sh "$mode"
		done
	done
}

native_status() {
	local -a ucode_status_args=("${UCODE_BIN:-ucode}")
	if [[ -n "${UCODE_MODULE_DIR:-}" ]]; then
		ucode_status_args+=(-L "$UCODE_MODULE_DIR")
	fi
	"$NODE" tests/fwlive-logging-status-package-input.test.js "${ucode_status_args[@]}"
	"$NODE" tests/fwlive-ucode-logging-status.test.js "${ucode_status_args[@]}"
	FWLIVE_TEST_UCI_NATIVE="$FWLIVE_NATIVE_UCI" dash experiments/wan-contract/test-direct.sh
	FWLIVE_TEST_UCI_NATIVE="$FWLIVE_NATIVE_UCI" busybox sh experiments/wan-contract/test-direct.sh
	FWLIVE_TEST_UCI_NATIVE="$FWLIVE_NATIVE_UCI" dash experiments/wan-contract/test-preflight.sh
	FWLIVE_TEST_UCI_NATIVE="$FWLIVE_NATIVE_UCI" busybox sh experiments/wan-contract/test-preflight.sh
	FWLIVE_TEST_UCI_NATIVE="$FWLIVE_NATIVE_UCI" dash experiments/wan-contract/test-lifecycle.sh
	FWLIVE_TEST_UCI_NATIVE="$FWLIVE_NATIVE_UCI" busybox sh experiments/wan-contract/test-lifecycle.sh
	local layout
	for layout in feed owner; do
		echo "== prerm $layout =="
		dash tests/fwlive-wan-native-prerm.test.sh "$layout"
		busybox sh tests/fwlive-wan-native-prerm.test.sh "$layout"
	done
}

native_request() {
	FWLIVE_UCODE="$UCODE_BIN" FWLIVE_UCODE_LIB="${UCODE_MODULE_DIR:-}" \
		python3 tests/fwlive-poll-request-budget.test.py
}

native_contracts_required() {
	[[ "$(uname -s)" == Linux && -x /bin/busybox ]] || { echo 'Need Linux and /bin/busybox' >&2; return 1; }
	[[ -x "${FWLIVE_TEST_UCI_NATIVE:?}" && -x "${FWLIVE_NATIVE_UCI:?}" ]] || { echo 'Missing native UCI' >&2; return 1; }
	local tool group module
	for tool in cc busybox dash jq flock "$NODE" python3; do
		command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; return 1; }
	done
	for module in fs uci resolv; do
		[[ -f "${UCODE_MODULE_DIR:?}/$module.so" ]] || { echo "Missing $module.so" >&2; return 1; }
	done
	"${UCODE_BIN:?}" -L "${UCODE_MODULE_DIR:?}" -S -e 'import "fs"; import "uci"; import "resolv";'
	for group in poll rules wan status request; do
		echo "== native $group ==" >&2
		"native_$group"
	done
}

# Shell tests and test frameworks may report skips with a zero exit status.
native_assert_no_skips() {
	awk '
		/^SKIP:|# SKIP([[:space:]]|$)|skipped[ =][1-9]/ { print "FAIL: required native contract skipped: " $0; bad=1 }
		END { exit bad || !NR }
	' "$1"
}


native_run_required() {
	local log="$1"
	# Run directly under errexit so an inner failure stops the full suite.
	native_contracts_required >"$log" 2>&1
	native_assert_no_skips "$log"
	cat "$log"
}
