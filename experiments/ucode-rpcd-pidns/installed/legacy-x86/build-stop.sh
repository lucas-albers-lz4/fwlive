#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Inside a matching release SDK, /src is experiments/ and /out is private.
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
work=$(mktemp -d)
trap 'rm "$work/guard.c"; rmdir "$work"' EXIT
awk '
 $0 == "\t\tif (argc == 3 && !strcmp(argv[2], \"poll\") && !guard_parent(parent))" {
  print "\t\tif (argc == 3 && (!strcmp(argv[2], \"poll\") || !strcmp(argv[2], \"rules\") || !strcmp(argv[2], \"resolve\")) && !guard_parent(parent))"
  matches++; next
 }
 { print }
 END { if (matches != 1) exit 1 }
' /src/ucode-rpcd-poll/owner/guard.c >"$work/guard.c"
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror "$@" \
 '-DCOMPANION="/usr/libexec/fwlive-poll-lab/fwlive.sh"' \
 '-DCOLLECTOR="/usr/libexec/fwlive-poll-lab/guarded-legacy.uc"' \
 "-DFWLIVE_LAB_LEGACY_SERIES=\"$series\"" "$work/guard.c" -o /out/stop-guard
