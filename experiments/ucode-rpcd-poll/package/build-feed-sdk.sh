#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
cd /builder
cp -an /cached/build_dir/. build_dir/
cp -an /cached/staging_dir/. staging_dir/
cp /cached/.config .
for expected in CONFIG_TARGET_x86=y CONFIG_TARGET_x86_64=y CONFIG_USE_APK=y; do
	grep -qx "$expected" .config
done
# shellcheck disable=SC2016 # Check the literal SDK make expression.
grep -Fxq 'VERSION_NUMBER:=$(if $(VERSION_NUMBER),$(VERSION_NUMBER),25.12.5)' include/version.mk
mkdir -p feeds package/feeds
for feed in base base_root luci packages; do cp -a "/feed-cache/feeds/$feed" feeds/; done
cp -a /feed-cache/dl/. dl/
for feed in base luci packages; do cp -a "/cached/package/feeds/$feed" package/feeds/; done
sed -i '/^CONFIG_SIGNED_PACKAGES=/d; /^# CONFIG_SIGNED_PACKAGES is not set$/d' .config
printf '%s\n' '# CONFIG_SIGNED_PACKAGES is not set' >> .config
cp -a /source/openwrt-feed/luci-app-fwlive package/luci-app-fwlive
cp -a /source/openwrt-feed/fwlive-poll-runtime package/fwlive-poll-runtime
make defconfig > /out/defconfig.log 2>&1
make package/fwlive-poll-runtime/compile V=s > /out/runtime.log 2>&1
make package/luci-app-fwlive/compile V=s > /out/app.log 2>&1
for name in fwlive-poll-runtime luci-app-fwlive; do
 artifact=$(find bin -type f -name "$name-*.apk")
 [ -f "$artifact" ]
 cp "$artifact" /out/
 staging_dir/host/bin/apk adbdump "$artifact" > "/out/$name.adb.txt"
done
sha256sum /out/*.apk
