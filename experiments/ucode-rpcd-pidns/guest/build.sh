#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run inside an OpenWrt SDK with this experiment mounted read-only at /src.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/*-openwrt-linux-musl-gcc
[ "$#" = 1 ] && [ -x "$1" ] || { echo 'Expected one musl SDK toolchain' >&2; exit 1; }
cc=$1
build() {
	"$cc" -std=c11 -Os -Wall -Wextra -Werror -s "$@"
}
cd /src
build guest/fixture.c -o /out/fixture
for method in nft dns ok long limit; do
	script=$method
	deadline=3500
	if [ "$method" = long ]; then
		script=nft
		deadline=45000
	fi
	build "-DNFT_PATH=\"/tmp/fw1500/$script.uc\"" "-DDEADLINE_MS=$deadline" \
		read-nft.c -o "/out/reader-$method"
done
build '-DNFT_PATH="/tmp/fw1500/rules.uc"' -DMAX_BYTES=65536 read-nft.c -o /out/reader-rules
wc -c /out/reader-ok
