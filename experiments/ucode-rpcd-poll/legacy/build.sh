#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run inside the pinned SDK with the poll experiment mounted at /src.
set -eu
[ "$#" -ge 1 ] && [ "$#" -le 2 ] || exit 2
arch=${2:-x86_64}
case "$arch" in
	x86_64) triple=x86_64 ;;
	aarch64_generic) triple=aarch64 ;;
	*) exit 2 ;;
esac
case "$1" in
	23.05.5) series=23.05; gcc=12.3.0; set -- ;;
	24.10.8) series=24.10; gcc=13.3.0; set -- -DFWLIVE_LAB_LEGACY_FILE ;;
	*) exit 2 ;;
esac
export STAGING_DIR="$PWD/staging_dir"
cc="$STAGING_DIR/toolchain-${arch}_gcc-${gcc}_musl/bin/${triple}-openwrt-linux-musl-gcc"
[ -x "$cc" ] || exit 1
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror "$@" \
	'-DCOMPANION="/tmp/fw1502-legacy-owner/fwlive.sh"' \
	'-DCOLLECTOR="/tmp/fw1502-legacy-owner/guarded-legacy.uc"' \
	"-DFWLIVE_LAB_LEGACY_SERIES=\"$series\"" \
	/src/owner/guard.c -o /out/guard
