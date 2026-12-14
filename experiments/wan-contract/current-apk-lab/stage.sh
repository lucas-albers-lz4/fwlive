#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Stage only a new scratch copy of the actual package recipe.
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] || exit 2
repo=$(realpath "$2")
out=$(realpath -m "$3")
[ ! -e "$out" ] && [ ! -L "$3" ] || exit 1
case "$out/" in "$repo/"*) exit 1;; esac
mkdir -m 700 "$out"
cp -a "$repo/openwrt-feed/luci-app-fwlive" "$out/package"
awk '
 $0 == ". /usr/libexec/fwlive-logging.sh" {
  print "# Private lab-only fixed dispatch, gated by the disposable guest fixture."
  print "[ \"$$(cat /tmp/sysinfo/board_name 2>/dev/null)\" = qemu-standard-pc-q35-ich9-2009 ] || exit 0"
  print "grep -qx \"DISTRIB_RELEASE=\04725.12.5\047\" /etc/openwrt_release || exit 0"
  print "if ucode -S -e \047import { lstat } from \"fs\"; const d=lstat(\"/tmp/fw1505-hook-lab\"); const f=lstat(\"/tmp/fw1505-hook-lab/hook\"); assert(d?.type == \"directory\" && d.uid == 0 && d.mode == 0700 && f?.type == \"file\" && f.uid == 0 && f.nlink == 1 && f.mode == 0700);\047; then"
  print "  /tmp/fw1505-hook-lab/hook || logger -t fwlive \047private fixture restore failed\047"
  print "else"
  print "  logger -t fwlive \047private fixture unavailable\047"
  print "fi"
  skip=1; matches++; next
 }
 skip && /^exit 0$/ { skip=0; print; next }
 !skip { print }
 END { if (matches != 1 || skip) exit 1 }
' "$out/package/Makefile" > "$out/Makefile.new"
mv "$out/Makefile.new" "$out/package/Makefile"
