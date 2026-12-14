#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run in the pinned x86/64 SDK with experiments/ mounted at /src.
set -eu
export STAGING_DIR="$PWD/staging_dir"
set -- "$STAGING_DIR"/toolchain-*/bin/x86_64-openwrt-linux-musl-gcc
[ "$#" = 1 ] && [ -x "$1" ] || exit 1
cc=$1
work=$(mktemp -d)
trap 'rm "$work/guard.c"; rmdir "$work"' EXIT
awk '
	/^#define COMPANION "\/tmp\/fw1502-owner\/fwlive\.sh"$/ {
		print "#define COMPANION \"/usr/libexec/fwlive-poll-lab/fwlive.sh\""
		companion++
		next
	}
	/^#define COLLECTOR "\/tmp\/fw1502\/guarded-reply\.uc"$/ {
		print "#define COLLECTOR \"/usr/libexec/fwlive-poll-lab/guarded-reply.uc\""
		collector++
		next
	}
	$0 == "\t\tif (argc == 3 && !strcmp(argv[2], \"poll\") && !guard_parent(parent))" {
		print "\t\tif (argc == 3 && (!strcmp(argv[2], \"poll\") ||"
		print "\t\t    !strcmp(argv[2], \"rules\") || !strcmp(argv[2], \"resolve\")) &&"
		print "\t\t    !guard_parent(parent))"
		peers++
		next
	}
	{ print }
	END { if (companion != 1 || collector != 1 || peers != 1) exit 1 }
' /src/ucode-rpcd-poll/owner/guard.c >"$work/guard.c"
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror "$work/guard.c" -o /out/restart-guard
