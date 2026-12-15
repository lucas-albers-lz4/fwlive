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

build_host_tool() {
	local name="$1" hash="$2"
	shift 2
	curl -fsSL --retry 3 "https://sources.openwrt.org/$name.tar.zst" -o "$work/$name.tar.zst"
	printf '%s  %s\n' "$hash" "$work/$name.tar.zst" | sha256sum -c -
	tar -xf "$work/$name.tar.zst" -C "$work"
	cmake -S "$work/$name" -B "$work/$name-build" -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_PREFIX_PATH="$prefix" \
		-DCMAKE_INSTALL_RPATH="$prefix/lib" "$@"
	cmake --build "$work/$name-build" --parallel 2
	cmake --install "$work/$name-build"
}

# PKG_MIRROR_HASH from the base commit in scripts/feeds.lock/25.12.5/feeds.conf.
build_host_tool libubox-2026.06.19~7dd12784 82f1a83069c0636722fc1c57d567a21f8b14d14904c8bf10059d2a467edd2a10 \
	-DBUILD_LUA=OFF -DBUILD_EXAMPLES=OFF
build_host_tool uci-2025.12.02~66127cd7 ff23a9825aeac8da14a7142e985d598043c0287a463279f24863c580622bf18d \
	-DBUILD_LUA=OFF
# OpenWrt recipe 23ac692e6d1164694fe354bcc9a2d94b339271fd pins a ucode
# revision with upstream const-pointer fix beafcff8 for newer host toolchains.
build_host_tool ucode-2026.07.09~b885dd0f 654ba9dc8714aa8caf75ef422962fb465c2b21c8fbe4518a47f9de391cce6e71 \
	-DUCI_SUPPORT=ON -DFS_SUPPORT=ON -DRESOLV_SUPPORT=ON -DUBUS_SUPPORT=OFF \
	-DULOOP_SUPPORT=OFF -DRTNL_SUPPORT=OFF -DNL80211_SUPPORT=OFF -DDIGEST_SUPPORT=OFF
./scripts/install-host-jshn.sh --release 25.12
fwlive_test_prepare_busybox_awk "$ROOT"
fwlive_test_assert_busybox_awk_lane "$FWLIVE_BUSYBOX_AWK_BIN"
export UCODE_BIN="$prefix/bin/ucode" UCODE_MODULE_DIR="$prefix/lib/ucode"
export FWLIVE_TEST_UCI_NATIVE="$prefix/bin/uci" FWLIVE_NATIVE_UCI="$prefix/bin/uci"
native_run_required "$work/contracts.log"
echo "PASS: native host contracts for $(git rev-parse HEAD)"
