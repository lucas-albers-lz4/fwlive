#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Strict Linux host lane. Build in a fresh prefix, never install into the host.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
work=$(mktemp -d)
trap '
	status=$?
	if (( status != 0 )) && [[ -s "$work/contracts.log" ]]; then
		cat "$work/contracts.log" >&2
	fi
	rm -rf "$work"
' EXIT
prefix="$work/host"
export CMAKE_POLICY_VERSION_MINIMUM=3.5
export FWLIVE_TEST_REQUIRE_ZERO_SKIPS=1
export FWLIVE_JSHN_PREFIX="$work/jshn"
NODE=node
# shellcheck source=lib/fwlive-test-busybox-awk.sh
source scripts/lib/fwlive-test-busybox-awk.sh
# shellcheck source=lib/native-contracts.sh
source scripts/lib/native-contracts.sh

fetch_verified() {
	local url="$1" hash="$2" destination="$3"
	curl -fsSL --retry 3 "$url" -o "$destination"
	printf '%s  %s\n' "$hash" "$destination" | sha256sum -c -
}

extract_host_source() {
	local name="$1" hash="$2" archive="$work/$1.tar.zst"
	fetch_verified "https://sources.openwrt.org/$name.tar.zst" "$hash" "$archive"
	tar -xf "$archive" -C "$work"
}

build_host_tool() {
	local name="$1"
	shift
	cmake -S "$work/$name" -B "$work/$name-build" -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_PREFIX_PATH="$prefix" \
		-DCMAKE_INSTALL_RPATH="$prefix/lib" "$@"
	cmake --build "$work/$name-build" --parallel 2
	cmake --install "$work/$name-build"
}

# Source archive checksums come from the 25.12.5 base feed.
libubox_source=libubox-2026.06.19~7dd12784
extract_host_source "$libubox_source" 82f1a83069c0636722fc1c57d567a21f8b14d14904c8bf10059d2a467edd2a10
build_host_tool "$libubox_source" -DBUILD_LUA=OFF -DBUILD_EXAMPLES=OFF

uci_source=uci-2025.12.02~66127cd7
extract_host_source "$uci_source" ff23a9825aeac8da14a7142e985d598043c0287a463279f24863c580622bf18d
build_host_tool "$uci_source" -DBUILD_LUA=OFF

# Use the 25.12 stable const-pointer backport with the corresponding ucode source.
ucode_source=ucode-2026.01.16~85922056
openwrt_backport=d966bd2e2e324d5d58cefc82edf801838bfd10a5
ucode_patch="$work/130-compiler-fix-const-pointers.patch"
extract_host_source "$ucode_source" 8c6f586f90e704827dc8736bf3726d15989a978c6a726a52d51e33f8019403b6
fetch_verified "https://raw.githubusercontent.com/openwrt/openwrt/$openwrt_backport/package/utils/ucode/patches/${ucode_patch##*/}" \
	3ca058739c6a68ee168018cef8dd85034cc837b6e77e9aed26d2269f127e44f2 "$ucode_patch"
patch --batch --forward --fuzz=0 --strip=1 --directory="$work/$ucode_source" --input="$ucode_patch"
build_host_tool "$ucode_source" \
	-DUCI_SUPPORT=ON -DFS_SUPPORT=ON -DRESOLV_SUPPORT=ON -DUBUS_SUPPORT=OFF \
	-DULOOP_SUPPORT=OFF -DRTNL_SUPPORT=OFF -DNL80211_SUPPORT=OFF -DDIGEST_SUPPORT=OFF
./scripts/install-host-jshn.sh --release 25.12
fwlive_test_prepare_busybox_awk "$ROOT"
fwlive_test_assert_busybox_awk_lane "$FWLIVE_BUSYBOX_AWK_BIN"
export UCODE_BIN="$prefix/bin/ucode" UCODE_MODULE_DIR="$prefix/lib/ucode"
export FWLIVE_TEST_UCI_NATIVE="$prefix/bin/uci" FWLIVE_NATIVE_UCI="$prefix/bin/uci"
native_run_required "$work/contracts.log"
echo "== native dispatcher and WAN transactions in the local package export =="
./scripts/upstream-cut.sh --local-native "$work/owner"
python3 -Bu tests/fwlive-native-pair.test.py "$work/owner"
python3 -Bu experiments/wan-contract/dispatcher/test-integration.py "$work/owner"
echo "PASS: native host contracts for $(git rev-parse HEAD)"
