#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Mount the experiments/ directory at /src and the destination at /out in the SDK.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/*-openwrt-linux-musl-gcc
[ "$#" -eq 1 ] && [ -x "$1" ]
cc=$1
cd /src/ucode-rpcd-pidns
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror guest/fixture.c -o /out/fixture
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror \
	'-DNFT_PATH="/tmp/fw1504/rules.uc"' -DDEADLINE_MS=5000 -DMAX_BYTES=65536 \
	read-nft.c -o /out/reader-rules
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror \
	'-DNFT_PATH="/tmp/fw1504/worker"' -DDEADLINE_MS=3000 -DMAX_BYTES=16384 \
	read-nft.c -o /out/reader-resolve
