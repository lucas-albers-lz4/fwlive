#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Mount the experiments directory read-only at /src inside the 25.12.5 SDK.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/*-openwrt-linux-musl-gcc
[ "$#" = 1 ] && [ -x "$1" ] || exit 1
cc=$1
cd /src/ucode-rpcd-pidns
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror guest/fixture.c -o /out/fixture
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror \
	'-DNFT_PATH="/tmp/fw1504/worker"' -DDEADLINE_MS=7000 -DMAX_BYTES=16384 \
	read-nft.c -o /out/reader
wc -c /out/reader
