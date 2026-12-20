#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Read-only comparison against the unmodified v0.1.69 helper.
set -eu
: "${FWLIVE_TEST_UCI_NATIVE:?set to an absolute native UCI executable}"
cd "$(dirname "$0")"
umask 077
fixture=$(mktemp -d /tmp/fw1505.XXXXXXXX)
trap 'rm -rf "$fixture"' EXIT
for path in /tmp/.uci/firewall /var/run/uci/firewall; do
	[ ! -e "$path" ] && [ ! -L "$path" ] || { echo "ambient UCI delta at $path" >&2; exit 1; }
done
mkdir "$fixture/config" "$fixture/overrides" "$fixture/delta" "$fixture/writer"
pkg=../../openwrt-feed/luci-app-fwlive
git show 595e72e98273d687fda9e31c0c7568aaeeb67d17:openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging.sh >"$fixture/control.sh"
cp -R "$pkg/root" "$fixture/root"
(cd "$pkg" && sh current/prepare.sh "$fixture/root")
cp test-preflight.uc "$fixture/root/usr/libexec/fwlive-wan-native/"
LC_ALL=C python3 layout-parity.py "$fixture" "$@"
