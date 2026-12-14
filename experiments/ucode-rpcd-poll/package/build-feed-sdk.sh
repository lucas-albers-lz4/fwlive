#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
cd /builder
# shellcheck source-path=SCRIPTDIR
. /source/experiments/ucode-rpcd-poll/package/sdk-target.sh
lab_sdk_target "${FWLIVE_LAB_APK_TARGET:-x86-64}"
cp -an /cached/build_dir/. build_dir/
cp -an /cached/staging_dir/. staging_dir/
# The SDK image can retain host compiler links to its original build path.
# Repair only unusable links before Lua host tools are rebuilt.
for compiler in gcc g++; do
	host="staging_dir/host/bin/$compiler"
	if [ ! -x "$host" ]; then
		[ -x "/usr/bin/$compiler" ] || exit 1
		ln -sfn "/usr/bin/$compiler" "$host"
	fi
done
cp /cached/.config .
lab_sdk_check_config
export STAGING_DIR="$PWD/staging_dir"
lab_sdk_compiler
# SDK caches may contain links to absent host ccache wrappers.
for compiler in gcc g++; do
	sdk_compiler="staging_dir/host/bin/$compiler"
	if [ -L "$sdk_compiler" ] && [ ! -e "$sdk_compiler" ]; then
		host_compiler=$(command -v "$compiler")
		[ -x "$host_compiler" ]
		ln -sfn "$host_compiler" "$sdk_compiler"
	fi
	[ -x "$sdk_compiler" ]
done
# shellcheck disable=SC2016 # Check the literal SDK make expression.
grep -Fxq 'VERSION_NUMBER:=$(if $(VERSION_NUMBER),$(VERSION_NUMBER),25.12.5)' include/version.mk
mkdir -p host feeds package/feeds
for feed in base base_root luci packages; do cp -a "/feed-cache/feeds/$feed" feeds/; done
cp -a /feed-cache/dl/. dl/
for feed in base luci packages; do cp -a "/cached/package/feeds/$feed" package/feeds/; done
sed -i '/^CONFIG_SIGNED_PACKAGES=/d; /^# CONFIG_SIGNED_PACKAGES is not set$/d' .config
printf '%s\n' '# CONFIG_SIGNED_PACKAGES is not set' >> .config
for locale in de ru zh_Hans; do
	printf 'CONFIG_LUCI_LANG_%s=y\n' "$locale" >> .config
done
cp -a /source/openwrt-feed/luci-app-fwlive package/luci-app-fwlive
cp -a /source/openwrt-feed/fwlive-poll-runtime package/fwlive-poll-runtime
trial_release() {
	local recipe="$1" revision="$2"
	case "$revision" in ''|0*|*[!0-9]*) return 1 ;; esac
	[ "$(grep -c '^PKG_RELEASE:=[0-9][0-9]*$' "$recipe")" = 1 ] || return 1
	sed -i "s/^PKG_RELEASE:=[0-9][0-9]*$/PKG_RELEASE:=$revision/" "$recipe"
}
if [ -n "${FWLIVE_TRIAL_APP_RELEASE:-}${FWLIVE_TRIAL_RUNTIME_RELEASE:-}" ]; then
	trial_release package/luci-app-fwlive/Makefile "${FWLIVE_TRIAL_APP_RELEASE:-}"
	trial_release package/fwlive-poll-runtime/Makefile "${FWLIVE_TRIAL_RUNTIME_RELEASE:-}"
fi
# Independent SDK checkouts have different checkout and sed timestamps.
# Normalize the copied recipes only; tracked sources remain untouched.
case "${SOURCE_DATE_EPOCH:-}" in ''|*[!0-9]*) exit 2 ;; esac
find package/luci-app-fwlive package/fwlive-poll-runtime \
	-exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
make defconfig > /out/defconfig.log 2>&1
lab_sdk_check_config
make PKG_SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" package/fwlive-poll-runtime/compile V=s > /out/runtime.log 2>&1
make PKG_SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" package/luci-app-fwlive/compile V=s > /out/app.log 2>&1
for name in fwlive-poll-runtime luci-app-fwlive; do
 artifact=$(find bin -type f -name "$name-*.apk")
 [ -f "$artifact" ]
 cp "$artifact" /out/
 staging_dir/host/bin/apk adbdump "$artifact" > "/out/$name.adb.txt"
done
# The optional feed serves the same noarch translations on both targets.
for locale in de ru zh-cn; do
	translation=$(find bin -type f -name "luci-i18n-fwlive-$locale-*.apk")
	[ -f "$translation" ]
	cp "$translation" /out/
done
app=$(find /out -maxdepth 1 -type f -name 'luci-app-fwlive-*.apk')
runtime=$(find /out -maxdepth 1 -type f -name 'fwlive-poll-runtime-*.apk')
[ -f "$app" ] && [ -f "$runtime" ]
tmp="$runtime.metadata.$$"
[ ! -e "$tmp" ] && [ ! -L "$tmp" ]
trap 'rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
# shellcheck disable=SC2154 # lab_arch is supplied by sdk-target.sh.
/builder/staging_dir/host/bin/fakeroot \
	-l /builder/staging_dir/host/lib/libfakeroot.so \
	-f /builder/staging_dir/host/bin/faked \
	python3 /source/scripts/lib/repack-poll-runtime.py \
	/builder/staging_dir/host/bin/apk "$app" "$runtime" "$lab_arch" "$tmp"
mv -f "$tmp" "$runtime"
trap - EXIT HUP INT TERM
staging_dir/host/bin/apk adbdump "$runtime" > /out/fwlive-poll-runtime.adb.txt
grep -Eq "^[[:space:]]+arch: $lab_arch([[:space:]]|$)" /out/fwlive-poll-runtime.adb.txt
grep -Eq "^[[:space:]]+arch: noarch([[:space:]]|$)" /out/luci-app-fwlive.adb.txt
sha256sum /out/*.apk
