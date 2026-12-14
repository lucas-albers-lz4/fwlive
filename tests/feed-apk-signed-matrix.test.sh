#!/usr/bin/env bash
# Offline integration check. Requires the pinned OpenWrt 25.12 SDK in Docker.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/lib/feed-publish.sh
source "$root/scripts/lib/feed-publish.sh"
feed_publish_apply_sdk_pin 25.12
image="$SDK_MATRIX_IMAGE"
label="$(sdk_matrix_version_label 25.12)"
app_recipe="$root/openwrt-feed/luci-app-fwlive/Makefile"
runtime_recipe="$root/openwrt-feed/fwlive-poll-runtime/Makefile"
app_version="$(feed_publish_apk_recipe_version "$app_recipe")"
runtime_version="$(feed_publish_apk_recipe_version "$runtime_recipe")"
previous_version="${app_version%-r*}-r0"
trial_app_release=1603
trial_runtime_release=1603
trial_app_version="$(feed_publish_apk_recipe_version "$app_recipe" "$trial_app_release")"
trial_runtime_version="$(feed_publish_apk_recipe_version "$runtime_recipe" "$trial_runtime_release")"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work"/{keys,pins,previous,base}
printf '%s\n' "$image" >"$work/pins/x86-64_$label"
openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$work/keys/test.rsa"
openssl pkey -in "$work/keys/test.rsa" -pubout -out "$work/keys/test.pub"
docker_sdk() {
	docker run --rm --pull never --network none --platform linux/amd64 \
		-v "$work:/work" --user "$1" "$image" sh -ec "$2" sh "$label" \
		"$app_version" "$runtime_version" "$previous_version" "$trial_app_version" "$trial_runtime_version"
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
	build luci-app-fwlive "$2" noarch "$cell" -I depends:libc
	build luci-app-fwlive "$4" noarch previous -I depends:libc
	for locale in de ru zh-cn; do
		build "luci-i18n-fwlive-$locale" 1-r1 noarch "$cell"
	done
	cp "$cell"/luci-*.apk "$arm"/
	build fwlive-poll-runtime "$3" x86_64 "$cell" -I "install-if:luci-app-fwlive=$2 libc"
	build fwlive-poll-runtime "$3" aarch64_generic "$arm" -I "install-if:luci-app-fwlive=$2 libc"
	trial_x86="trial/x86_64/$1/fwlive"
	trial_arm="trial/aarch64_generic/$1/fwlive"
	stale_x86="stale-runtime/x86_64/$1/fwlive"
	stale_arm="stale-runtime/aarch64_generic/$1/fwlive"
	mkdir -p "$trial_x86" "$trial_arm" "$stale_x86" "$stale_arm"
	build luci-app-fwlive "$5" noarch "$trial_x86" -I depends:libc
	cp "$cell"/luci-i18n-*.apk "$trial_x86"/
	cp "$trial_x86"/luci-*.apk "$trial_arm"/
	build fwlive-poll-runtime "$6" x86_64 "$trial_x86" -I "install-if:luci-app-fwlive=$5 libc"
	build fwlive-poll-runtime "$6" aarch64_generic "$trial_arm" -I "install-if:luci-app-fwlive=$5 libc"
	cp "$cell"/luci-*.apk "$stale_x86"/
	cp "$arm"/luci-*.apk "$stale_arm"/
	build fwlive-poll-runtime "$6" x86_64 "$stale_x86" -I "install-if:luci-app-fwlive=$2 libc"
	build fwlive-poll-runtime "$6" aarch64_generic "$stale_arm" -I "install-if:luci-app-fwlive=$2 libc"
	build libc 1-r1 noarch base
	for repo in previous base; do
		"$apk" mkndx --allow-untrusted --sign keys/test.rsa --output "$repo/packages.adb" "$repo"/*.apk
	done
'
stage_optional() {
	local input="$1" output="$2"
	shift 2
	SDK_MATRIX_DIGEST_CACHE_DIR="$work/pins" "$root/scripts/stage-optional-apk-feed.sh" \
		"$@" "$input" "$output" "$work/keys/test.rsa" "$work/keys/test.pub"
}
stage_optional "$work/build" "$work/feed"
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
		query --arch "$arch" add --initdb --no-scripts "luci-app-fwlive=$4"
		test ! -e "$probe/fwlive-poll-runtime"
		query add --no-scripts "luci-app-fwlive=$2"
		test "$(cat "$probe/luci-app-fwlive")" = noarch
		case "$arch" in
			mips_24kc) test ! -e "$probe/fwlive-poll-runtime" ;;
			*) test "$(cat "$probe/fwlive-poll-runtime")" = "$arch" ;;
		esac
		query add --no-scripts "luci-app-fwlive=$4"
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
arm_app="$work/build/aarch64_generic/$label/fwlive/luci-app-fwlive-$app_version.apk"
cp "$arm_app" "$work/arm-app"
printf x >> "$arm_app"
if stage_optional "$work/build" "$work/different-noarch" >"$work/different-noarch.log" 2>&1; then
	echo "APK feed unexpectedly accepted differing noarch packages" >&2
	exit 1
fi
[[ ! -e "$work/different-noarch" ]]
grep -q 'Noarch APK differs between SDK targets' "$work/different-noarch.log"
mv "$work/arm-app" "$arm_app"
echo 'PASS signed optional staging rejects differing noarch packages'

# Keep both correct filenames and equal versions, while swapping their payloads.
archive="fwlive-poll-runtime-$runtime_version.apk"
x86="$work/build/x86_64/$label/fwlive/$archive"
arm="$work/build/aarch64_generic/$label/fwlive/$archive"
mv "$x86" "$work/runtime"
mv "$arm" "$x86"
mv "$work/runtime" "$arm"
if stage_optional "$work/build" "$work/swapped" >"$work/swapped.log" 2>&1; then
	echo "APK feed unexpectedly accepted swapped architecture payloads" >&2
	exit 1
fi
[[ ! -e "$work/swapped" ]]
grep -q 'APK archive does not match its signed index record' "$work/swapped.log"
echo 'PASS signed optional staging rejects swapped architecture payloads'

if stage_optional "$work/trial" "$work/wrong-app" >"$work/wrong-app.log" 2>&1; then
	echo "APK feed unexpectedly accepted the wrong app revision" >&2
	exit 1
fi
[[ ! -e "$work/wrong-app" ]]
grep -Fq "app revision $trial_app_version does not match expected $app_version" "$work/wrong-app.log"
if stage_optional "$work/stale-runtime" "$work/wrong-runtime" >"$work/wrong-runtime.log" 2>&1; then
	echo "APK feed unexpectedly accepted the wrong runtime revision" >&2
	exit 1
fi
[[ ! -e "$work/wrong-runtime" ]]
grep -Fq "runtime revision $trial_runtime_version does not match expected $runtime_version" "$work/wrong-runtime.log"
echo 'PASS signed optional staging rejects both wrong recipe revisions'

stage_optional "$work/trial" "$work/opt-in-trial" --trial-revisions "$trial_app_release" "$trial_runtime_release"
[[ -s "$work/opt-in-trial/25.12/all/packages.adb" ]]
echo 'PASS signed optional staging accepts explicitly selected trial revisions'
