#!/usr/bin/env bash
# Offline integration check. Requires the pinned OpenWrt 25.12 SDK in Docker.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/lib/feed-publish.sh
source "$root/scripts/lib/feed-publish.sh"
feed_publish_apply_sdk_pin 25.12
image="$SDK_MATRIX_IMAGE"
label="$(sdk_matrix_version_label 25.12)"
pkg_version="$(feed_publish_pkg_version)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work"/{keys,pins,previous,base}
printf '%s\n' "$image" >"$work/pins/x86-64_$label"
openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$work/keys/test.rsa"
openssl pkey -in "$work/keys/test.rsa" -pubout -out "$work/keys/test.pub"
docker_sdk() {
	docker run --rm --pull never --network none --platform linux/amd64 \
		-v "$work:/work" --user "$1" "$image" sh -ec "$2" sh "$label" "$pkg_version"
}
docker_sdk "$(id -u):$(id -g)" '
	cd /work
	apk=/builder/staging_dir/host/bin/apk
	cell="build/x86_64/$1/fwlive"
	arm="build/aarch64_generic/$1/fwlive"
	mkdir -p "$cell" "$arm"
	build() {
		local pkg="$1" version="$2" arch="$3" out="$4" files
		shift 4
		files=$(mktemp -d /work/payload.XXXXXXXX)
		mkdir -p "$files/usr/share/fwlive-feed-probe"
		printf "%s\n" "$arch" >"$files/usr/share/fwlive-feed-probe/$pkg"
		"$apk" mkpkg --no-xattrs -I "name:$pkg" -I "version:$version" -I "arch:$arch" \
			-F "$files" -o "$out/$pkg-$version.apk" "$@"
		rm -r "$files"
	}
	build luci-app-fwlive "$2-r2" noarch "$cell" -I depends:libc
	build luci-app-fwlive "$2-r1" noarch previous -I depends:libc
	for locale in de ru zh-cn; do
		build "luci-i18n-fwlive-$locale" 1-r1 noarch "$cell"
	done
	cp "$cell"/luci-*.apk "$arm"/
	build fwlive-poll-runtime 1-r1 x86_64 "$cell" -I "install-if:luci-app-fwlive=$2-r2 libc"
	build fwlive-poll-runtime 1-r1 aarch64_generic "$arm" -I "install-if:luci-app-fwlive=$2-r2 libc"
	build libc 1-r1 noarch base
	for repo in previous base; do
		"$apk" mkndx --allow-untrusted --sign keys/test.rsa --output "$repo/packages.adb" "$repo"/*.apk
	done
'
stage_optional() {
	SDK_MATRIX_DIGEST_CACHE_DIR="$work/pins" "$root/scripts/stage-optional-apk-feed.sh" \
		"$work/build" "$1" "$work/keys/test.rsa" "$work/keys/test.pub"
}
stage_optional "$work/feed"
docker_sdk 0:0 '
	apk=/builder/staging_dir/host/bin/apk
	index=/work/feed/25.12/all/packages.adb
	query() {
		"$apk" --root "$guest" --no-network --repositories-file /dev/null -X "$index" \
			-X /work/previous/packages.adb -X /work/base/packages.adb "$@"
	}
	for arch in x86_64 aarch64_generic mips_24kc; do
		guest=$(mktemp -d)
		mkdir -p "$guest/etc/apk/keys"
		cp /work/feed/fwlive-feed.rsa.pub "$guest/etc/apk/keys/"
		probe="$guest/usr/share/fwlive-feed-probe"
		query --arch "$arch" add --initdb --no-scripts "luci-app-fwlive=$2-r1"
		test ! -e "$probe/fwlive-poll-runtime"
		query add --no-scripts "luci-app-fwlive=$2-r2"
		test "$(cat "$probe/luci-app-fwlive")" = noarch
		case "$arch" in
			mips_24kc) test ! -e "$probe/fwlive-poll-runtime" ;;
			*) test "$(cat "$probe/fwlive-poll-runtime")" = "$arch" ;;
		esac
		query add --no-scripts "luci-app-fwlive=$2-r1"
		test ! -e "$probe/fwlive-poll-runtime"
		echo "PASS signed optional APK upgrade and rollback for $arch"
	done
	mkdir /tmp/fwlive-empty-keys
	if "$apk" verify --keys-dir /tmp/fwlive-empty-keys "$index" >/tmp/fwlive-verify 2>&1; then
		echo "APK unexpectedly verified without the test key" >&2
		exit 1
	fi
	grep -q "UNTRUSTED signature" /tmp/fwlive-verify
'

# A target-specific noarch payload must never be silently published.
arm_app="$work/build/aarch64_generic/$label/fwlive/luci-app-fwlive-$pkg_version-r2.apk"
cp "$arm_app" "$work/arm-app"
printf x >> "$arm_app"
if stage_optional "$work/different-noarch" >"$work/different-noarch.log" 2>&1; then
	echo "APK feed unexpectedly accepted differing noarch packages" >&2
	exit 1
fi
[[ ! -e "$work/different-noarch" ]]
grep -q 'Noarch APK differs between SDK targets' "$work/different-noarch.log"
mv "$work/arm-app" "$arm_app"
echo 'PASS signed optional staging rejects differing noarch packages'

# Keep both correct filenames and equal versions, while swapping their payloads.
archive=fwlive-poll-runtime-1-r1.apk
x86="$work/build/x86_64/$label/fwlive/$archive"
arm="$work/build/aarch64_generic/$label/fwlive/$archive"
mv "$x86" "$work/runtime"
mv "$arm" "$x86"
mv "$work/runtime" "$arm"
if stage_optional "$work/swapped" >"$work/swapped.log" 2>&1; then
	echo "APK feed unexpectedly accepted swapped architecture payloads" >&2
	exit 1
fi
[[ ! -e "$work/swapped" ]]
grep -q 'APK archive does not match its signed index record' "$work/swapped.log"
echo 'PASS signed optional staging rejects swapped architecture payloads'
