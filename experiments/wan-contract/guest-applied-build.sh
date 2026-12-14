#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# In an OpenWrt SDK: mount experiments at /src and an empty output at /out.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/*-openwrt-linux-musl-gcc
[ "$#" -eq 1 ] && [ -x "$1" ] || exit 1
cc=$1
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror \
	'-DNFT_PATH="/tmp/fw1505-rpc/applied-ns"' -DDEADLINE_MS=60000 -DMAX_BYTES=65536 \
	/src/ucode-rpcd-pidns/read-nft.c -o /out/applied-reader
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror \
	/src/wan-contract/guest-applied-ns.c -o /out/applied-ns
