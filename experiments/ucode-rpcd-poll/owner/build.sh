#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Mount this directory at /src and the output directory at /out in the SDK.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/*-openwrt-linux-musl-gcc
[ "$#" -eq 1 ] && [ -x "$1" ] || exit 1
"$1" -std=c11 -Os -s -Wall -Wextra -Werror /src/guard.c -o /out/guard
"$1" -std=c11 -Os -s -Wall -Wextra -Werror -DFWLIVE_LAB_OWNER_CONTROL /src/guard.c -o /out/guard-control
"$1" -std=c11 -Os -s -Wall -Wextra -Werror -DFWLIVE_LAB_NATIVE_SOURCE /src/guard.c -o /out/guard-native
