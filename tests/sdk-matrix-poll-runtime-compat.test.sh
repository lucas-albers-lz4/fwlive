#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Current SDK helper can run from either an old app-only or a split checkout.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../scripts/lib/sdk-matrix.sh
source "$ROOT/scripts/lib/sdk-matrix.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sdk_matrix_root() { printf '%s' "$tmp"; }
sdk_matrix_feeds_lock_path() { printf '%s' "$tmp/feeds.conf"; }
feeds_lock_require_pins() { :; }
: >"$tmp/feeds.conf"
log="$tmp/calls"
sdk_matrix_compose_run() { printf '%s\n' "$*" >>"$log"; }
sdk_matrix_resolve x86-64 25.12
run_checks() {
	local expected="$1"
	: >"$log"
	sdk_matrix_feeds_ready
	[[ "$(tail -n 1 "$log")" == *" 25.12.5 $expected" ]] || return 1
	: >"$log"
	sdk_matrix_feeds_setup
	[[ "$(tail -n 1 "$log")" == *" 25.12.5 $expected" ]] || return 1
	: >"$log"
	sdk_matrix_clear_builder_package_artifacts
	[[ "$(tail -n 1 "$log")" == *" x86_64" ]] || return 1
	grep -q 'fwlive-poll-runtime-\*\.apk' "$log" || return 1
}
run_checks 0
mkdir -p "$tmp/openwrt-feed/fwlive-poll-runtime"
: >"$tmp/openwrt-feed/fwlive-poll-runtime/Makefile"
run_checks 1
# The same split checkout on a legacy release must not require the runtime.
sdk_matrix_resolve x86-64 24.10
sdk_matrix_needs_poll_runtime && exit 1
sdk_matrix_resolve x86-64 25.12
# Stub readiness so compile/clean dispatch can be checked without Docker.
sdk_matrix_feeds_ready() { :; }
: >"$log"
sdk_matrix_make
if ! grep -q 'package/fwlive-poll-runtime/clean' "$log" ||
   ! grep -q 'package/fwlive-poll-runtime/compile' "$log"; then exit 1; fi
# Unmarked historical checkouts keep the old make contract.
if grep -q 'PKG_SOURCE_DATE_EPOCH=\|CONFIG_LUCI_LANG_' "$log"; then exit 1; fi
mkdir -p "$tmp/openwrt-feed/luci-app-fwlive"
printf '%s\n' optional-install-if-v1 > "$tmp/openwrt-feed/luci-app-fwlive/apk-recipe-profile"
: >"$log"
SOURCE_DATE_EPOCH=123 sdk_matrix_make
grep -q 'PKG_SOURCE_DATE_EPOCH=123 package/luci-app-fwlive/compile' "$log"
grep -q 'for locale in de ru zh_Hans' "$log"
grep -q 'for locale in de ru zh-cn' "$log"
grep -q 'luci-i18n-fwlive-\*\.apk' "$log"
printf '%s\n' invalid > "$tmp/openwrt-feed/luci-app-fwlive/apk-recipe-profile"
if sdk_matrix_make 2>/dev/null; then exit 1; fi
rm "$tmp/openwrt-feed/luci-app-fwlive/apk-recipe-profile"
# Pre-metadata split checkouts build without requiring a tool they lack.
if grep -q 'repack-poll-runtime.py' "$log"; then exit 1; fi
mkdir -p "$tmp/scripts/lib"
: >"$tmp/scripts/lib/repack-poll-runtime.py"
: >"$log"
sdk_matrix_make
if ! grep -q 'repack-poll-runtime.py' "$log"; then exit 1; fi
mv "$tmp/openwrt-feed/fwlive-poll-runtime/Makefile" "$tmp/old-recipe"
: >"$log"
sdk_matrix_make
if grep -q 'package/fwlive-poll-runtime/clean\|package/fwlive-poll-runtime/compile\|repack-poll-runtime.py' "$log"; then exit 1; fi
printf '%s\n' 'PASS SDK runtime operations follow the checked-out recipe and release'
