#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Print a private guest archive with the exact legacy source delta.
set -eu
lab=$(cd "$(dirname "$0")/.." && pwd -P)
root=$(cd "$lab/../.." && pwd -P)
legacy="$root/openwrt-feed/luci-app-fwlive/legacy/fwlive-poll-legacy.uc"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf '%s  %s\n' 5b027e9eb6241cbcc94db9e14d6b27359ed2a03786cfe430cf8579f2dfcca864 "$legacy" | sha256sum -c - >&2
patch -s --fuzz=0 -o "$work/overlay-legacy.uc" "$legacy" "$lab/guest/legacy-source-deadline.patch"
tar --owner=0 --group=0 --mode=0600 -cf - \
	-C "$work" overlay-legacy.uc \
	-C "$lab" reply-budget.uc \
	-C "$lab/guest" legacy-source-deadline.sh
