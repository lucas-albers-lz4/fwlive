#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run inside the pinned SDK with the poll experiment mounted at /src.
set -eu
[ "$#" = 1 ] || exit 2
case "$1" in
	23.05.5) series=23.05; gcc=12.3.0; set -- ;;
	24.10.8) series=24.10; gcc=13.3.0; set -- -DFWLIVE_LAB_LEGACY_FILE ;;
	*) exit 2 ;;
esac
export STAGING_DIR="$PWD/staging_dir"
cc="$STAGING_DIR/toolchain-x86_64_gcc-${gcc}_musl/bin/x86_64-openwrt-linux-musl-gcc"
[ -x "$cc" ] || exit 1
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror "$@" \
	'-DCOMPANION="/tmp/fw1502-legacy-owner/fwlive.sh"' \
	'-DCOLLECTOR="/tmp/fw1502-legacy-owner/guarded-legacy.uc"' \
	"-DFWLIVE_LAB_LEGACY_SERIES=\"$series\"" \
	/src/owner/guard.c -o /out/guard
