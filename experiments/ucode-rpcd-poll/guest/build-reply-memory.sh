#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Mount this directory at /src and the output directory at /out in the SDK.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/*-openwrt-linux-musl-gcc
[ "$#" -eq 1 ] && [ -x "$1" ] || exit 1
"$1" -std=c11 -O2 -s -Wall -Wextra -Werror /src/reply-memory-sampler.c -o /out/reply-memory-sampler
