#!/usr/bin/env bash
# Stage signed opkg/apk feed directories for GitHub Pages deploy.
#
#   OPKG_FEED_SECRET_KEY=./opkg-secret.key \
#   OPKG_FEED_PUBLIC_KEY=./public.key \
#   APK_FEED_SECRET_KEY=./apk-secret.rsa \
#   APK_FEED_PUBLIC_KEY=./fwlive-feed.rsa.pub \
#     ./scripts/publish-packages.sh feed-staging
#     ./scripts/publish-packages.sh --allow-outside /tmp/feed-staging
#
# Prerequisite: x86-64 SDK builds for 23.05, 24.10, and 25.12.
# The optional APK recipe also requires the matching armsr-armv8 build.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/feed-publish.sh
source "${ROOT}/scripts/lib/feed-publish.sh"

STAGING="feed-staging"
ALLOW_OUTSIDE=0
POSITIONAL=0
GIT_TAG="${FWLIVE_GIT_TAG:-$(git -C "$ROOT" describe --tags --exact-match 2>/dev/null || git -C "$ROOT" rev-parse --short HEAD)}"

for arg in "$@"; do
	case "$arg" in
		-h | --help)
			sed -n '1,12p' "$0"
			exit 0
			;;
		--allow-outside)
			ALLOW_OUTSIDE=1
			;;
		-*)
			echo "unknown arg: $arg" >&2
			exit 1
			;;
		*)
			if [[ "$POSITIONAL" -ge 1 ]]; then
				echo "publish-packages: extra positional '${arg}' (already have staging '${STAGING}')" >&2
				exit 1
			fi
			STAGING="$arg"
			POSITIONAL=1
			;;
	esac
done

PKG_VER="${FWLIVE_PKG_VERSION:-$(sed -n 's/^PKG_VERSION:=//p' "${ROOT}/openwrt-feed/luci-app-fwlive/Makefile" | head -1)}"
[[ -n "$PKG_VER" ]] || {
	echo "PKG_VERSION missing in openwrt-feed/luci-app-fwlive/Makefile" >&2
	exit 1
}
export FWLIVE_PKG_VERSION="$PKG_VER"

APK_PROFILE="$(feed_publish_apk_recipe_profile "$ROOT")" || {
	echo "Invalid APK recipe profile in release checkout" >&2
	exit 1
}
if [[ "$APK_PROFILE" == optional-install-if-v1 ]]; then
	APP_APK_VERSION="$(feed_publish_apk_recipe_version "$ROOT/openwrt-feed/luci-app-fwlive/Makefile")"
	[[ "$PKG_VER" == "${APP_APK_VERSION%-r*}" ]] || {
		echo "FWLIVE_PKG_VERSION differs from the selected APK recipe" >&2
		exit 1
	}
fi
STAGING="$(feed_publish_assert_staging_clearable "$STAGING" "$ALLOW_OUTSIDE")"

rm -rf "$STAGING"
mkdir -p "$STAGING"

echo "== publish-packages → ${STAGING} (tag: ${GIT_TAG}) ==" >&2

for ver in 23.05 24.10; do
	echo "→ staging opkg feed ${ver}..." >&2
	feed_publish_stage_opkg "$ver" "$STAGING" "$PKG_VER"
done

echo "→ staging apk feed 25.12..." >&2
case "$APK_PROFILE" in
	stock) feed_publish_stage_apk 25.12 "$STAGING" "$PKG_VER" ;;
	optional-install-if-v1) feed_publish_stage_optional_apk "$STAGING" ;;
esac

feed_publish_copy_keys "$STAGING"
feed_publish_write_manifest "$STAGING" "$GIT_TAG" "$PKG_VER"

if [[ -f "${ROOT}/packages-repo/README.md" ]]; then
	cp "${ROOT}/packages-repo/README.md" "${STAGING}/README.md"
fi

echo "== staged feed ==" >&2
find "$STAGING" -type f | sort
echo "Ready to deploy ${STAGING}/ to fwlive-packages gh-pages." >&2
