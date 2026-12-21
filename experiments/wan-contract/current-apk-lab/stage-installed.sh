#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Stage the installed native WAN writer in a new disposable package copy.
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] || exit 2
repo=$(realpath "$2")
out=$(realpath -m "$3")
[ ! -e "$out" ] && [ ! -L "$3" ] || exit 1
case "$out/" in "$repo/"*) exit 1;; esac
mkdir -m 700 "$out"
cp -a "$repo/openwrt-feed/luci-app-fwlive" "$out/package"
source="$repo/experiments/wan-contract"
libexec="$out/package/root/usr/libexec"
destination="$libexec/fwlive-wan-native"
install -d -m 0700 "$destination"
for module in direct.uc wan-policy.uc state.uc lock.uc lifecycle.uc installed-map.uc installed-entry.uc installed-toggle.sh; do
	install -m 0600 "$source/$module" "$destination/$module"
done

awk '
	$0 == "\t\t\t\tenable_wan_logging" || $0 == "\t\t\t\tdisable_wan_logging" {
		print "\t\t\t\t. /usr/libexec/fwlive-wan-native/installed-toggle.sh"
		if ($1 == "enable_wan_logging") { print "\t\t\t\tnative_wan_toggle enable"; enabled++ }
		else { print "\t\t\t\tnative_wan_toggle disable"; disabled++ }
		next
	}
	{ print }
	END { if (enabled != 1 || disabled != 1) exit 1 }
' "$libexec/rpcd/fwlive" > "$out/rpcd.new"
sh -n "$out/rpcd.new"
install -m 0755 "$out/rpcd.new" "$libexec/rpcd/fwlive"
rm "$out/rpcd.new"

awk '
	/^restore_wan_log_baseline >\/dev\/null / {
		print ". /usr/libexec/fwlive-wan-native/installed-toggle.sh"
		sub(/^restore_wan_log_baseline/, "native_wan_restore")
		restored++
	}
	{ print }
	END { if (restored != 1) exit 1 }
' "$out/package/Makefile" > "$out/Makefile.new"
mv "$out/Makefile.new" "$out/package/Makefile"
