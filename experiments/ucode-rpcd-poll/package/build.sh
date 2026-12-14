#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Build the unsigned lab APK in a disposable, network-disabled SDK container.
set -eu

usage() {
	printf '%s\n' 'usage: build.sh --disposable-qemu NEW_OUTPUT_DIR FEED_CACHE SDK_CACHE_VOLUME [--integrated-reads] [--target x86-64|armsr-armv8]' >&2
	exit 2
}
[ "$#" -ge 4 ] && [ "$1" = --disposable-qemu ] || usage
case "${5:-}" in
	--integrated-reads) lab_release=1504; shift_count=5 ;;
	*) lab_release=1503; shift_count=4 ;;
esac
repo=$(realpath "$(dirname "$0")/../../..")
out=$(realpath -m "$2")
cache=$(realpath "$3")
volume=$4
output_arg=$2
shift "$shift_count"
case "$#:${1:-}" in
	0:) target=x86-64 ;;
	2:--target) target=$2 ;;
	*) usage ;;
esac
# shellcheck source-path=SCRIPTDIR
. "$repo/experiments/ucode-rpcd-poll/package/sdk-target.sh"
lab_sdk_target "$target"
[ "$out" != / ] && [ ! -e "$out" ] && [ ! -L "$output_arg" ] || exit 1
case "$out/" in "$repo/"*|"$cache/"*) exit 1 ;; esac
[ -d "$cache/feeds" ] && [ -d "$cache/dl" ] || exit 1
docker volume inspect "$volume" >/dev/null
mkdir -m 0700 "$out"
source_date_epoch=$(git -C "$repo" show -s --format=%ct HEAD)
docker run --rm --pull never --network none \
	--mount "type=bind,src=$repo,dst=/source,readonly" \
	--mount "type=bind,src=$cache,dst=/feed-cache,readonly" \
	--mount "type=bind,src=$out,dst=/out" \
	--mount "type=volume,src=$volume,dst=/cached,readonly" \
	-e SOURCE_DATE_EPOCH="$source_date_epoch" -e FWLIVE_LAB_APK_RELEASE="$lab_release" \
	-e FWLIVE_LAB_APK_TARGET="$target" "$lab_image" sh -ec '
	cd /builder
	. /source/experiments/ucode-rpcd-poll/package/sdk-target.sh
	lab_sdk_target "$FWLIVE_LAB_APK_TARGET"
	test -f /cached/.config
	# Use only the warmed dependencies, never the old fwlive package, feed
	# registration or SDK signing keys. The image itself supplies the SDK.
	cp -an /cached/build_dir/. build_dir/
	cp -an /cached/staging_dir/. staging_dir/
	# The SDK may retain dangling links to the builder host ccache wrappers.
	# Use the same pinned container host compilers for offline rebuilds.
	for compiler in gcc g++; do
		sdk_compiler="staging_dir/host/bin/$compiler"
		if [ -L "$sdk_compiler" ] && [ ! -e "$sdk_compiler" ]; then
			host_compiler=$(command -v "$compiler")
			test -x "$host_compiler"
			ln -sfn "$host_compiler" "$sdk_compiler"
		fi
		test -x "$sdk_compiler"
	done
	cp /cached/.config .
	mkdir -p feeds package/feeds
	for feed in base base_root luci packages; do
		cp -a "/feed-cache/feeds/$feed" feeds/
	done
	cp -a /feed-cache/dl/. dl/
	for feed in base luci packages; do
		cp -a "/cached/package/feeds/$feed" package/feeds/
	done
	lab_sdk_check_config
	sed -i "/^CONFIG_SIGNED_PACKAGES=/d; /^# CONFIG_SIGNED_PACKAGES is not set$/d" .config
	printf "%s\n" "# CONFIG_SIGNED_PACKAGES is not set" >> .config
	/source/experiments/ucode-rpcd-poll/package/stage.sh \
		--disposable-qemu /source /builder/package/luci-app-fwlive
	if [ "$FWLIVE_LAB_APK_RELEASE" = 1504 ]; then
		/source/experiments/ucode-rpcd-poll/package/integrated/stage.sh \
			--disposable-qemu /source /builder/package/luci-app-fwlive
	fi
	make defconfig
	lab_sdk_check_config
	grep -qx "# CONFIG_SIGNED_PACKAGES is not set" .config
	make package/luci-app-fwlive/compile V=s
	apk_name="luci-app-fwlive-0.1.61-r$FWLIVE_LAB_APK_RELEASE.apk"
	apk_matches=$(find bin -type f -name "$apk_name") || exit 1
	set -- $apk_matches
	[ "$#" -eq 1 ] && [ -f "$1" ] || exit 1
	apk="$PWD/staging_dir/host/bin/apk"
	"$apk" adbdump "$1" > /out/package.adb.txt
	grep -Eq "^[[:space:]]+arch: $lab_arch([[:space:]]|$)" /out/package.adb.txt
	install -m 0600 "$1" "/out/$apk_name"
	(cd /out && sha256sum "$apk_name" > SHA256SUMS)
'
