#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../scripts/lib/feed-publish.sh
source "$root/scripts/lib/feed-publish.sh"
tmp="$(mktemp -d)"
trap 'rm -r -- "$tmp"' EXIT
mkdir -p "$tmp/openwrt-feed/luci-app-fwlive" "$tmp/openwrt-feed/fwlive-poll-runtime"
marker="$tmp/openwrt-feed/luci-app-fwlive/apk-recipe-profile"
[[ "$(feed_publish_apk_recipe_profile "$tmp")" == stock ]]
printf '%s\n' optional-install-if-v1 > "$marker"
if feed_publish_apk_recipe_profile "$tmp" >/dev/null; then exit 1; fi
: > "$tmp/openwrt-feed/fwlive-poll-runtime/Makefile"
[[ "$(feed_publish_apk_recipe_profile "$tmp")" == optional-install-if-v1 ]]
printf '%s\n' invalid > "$marker"
if feed_publish_apk_recipe_profile "$tmp" >/dev/null; then exit 1; fi
rm "$marker"
ln -s /dev/null "$marker"
if feed_publish_apk_recipe_profile "$tmp" >/dev/null; then exit 1; fi
recipe="$tmp/openwrt-feed/luci-app-fwlive/Makefile"
printf '%s\n' 'PKG_VERSION:=0.1.61' 'PKG_RELEASE:=3' >"$recipe"
[[ "$(FWLIVE_PKG_VERSION=9.9.9 feed_publish_apk_recipe_version "$recipe")" == 0.1.61-r3 ]]
[[ "$(feed_publish_apk_recipe_version "$recipe" 1603)" == 0.1.61-r1603 ]]
if feed_publish_apk_recipe_version "$recipe" 03 >/dev/null 2>&1; then exit 1; fi
printf '%s\n' 'PKG_RELEASE:=2' >>"$recipe"
if feed_publish_apk_recipe_version "$recipe" >/dev/null 2>&1; then exit 1; fi
printf '%s\n' 'recipe profile checks passed'
