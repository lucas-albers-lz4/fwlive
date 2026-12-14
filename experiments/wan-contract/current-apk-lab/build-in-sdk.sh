#!/bin/sh
set -eu
cd /builder
cp -an /cached/build_dir/. build_dir/
cp -an /cached/staging_dir/. staging_dir/
cp /cached/.config .
mkdir -p feeds package/feeds
for feed in base base_root luci packages; do cp -a "/feed-cache/feeds/$feed" feeds/; done
cp -a /feed-cache/dl/. dl/
for feed in base luci packages; do cp -a "/cached/package/feeds/$feed" package/feeds/; done
for expected in CONFIG_TARGET_x86=y CONFIG_TARGET_x86_64=y CONFIG_USE_APK=y; do grep -qx "$expected" .config; done
sed -i '/^CONFIG_SIGNED_PACKAGES=/d; /^# CONFIG_SIGNED_PACKAGES is not set$/d' .config
printf '%s\n' '# CONFIG_SIGNED_PACKAGES is not set' >> .config
cp -a /source/package package/luci-app-fwlive
make defconfig > /out/defconfig.log 2>&1
for rev in 1505 1506; do
 sed -i "s/^PKG_RELEASE:=.*/PKG_RELEASE:=$rev/" package/luci-app-fwlive/Makefile
 make package/luci-app-fwlive/compile V=s > "/out/build-$rev.log" 2>&1
 artifact=$(find bin -type f -name "luci-app-fwlive-0.1.61-r$rev.apk")
 [ -f "$artifact" ]
 cp "$artifact" /out/
 staging_dir/host/bin/apk adbdump "$artifact" > "/out/package-$rev.adb.txt"
 make package/luci-app-fwlive/clean V=s > "/out/clean-$rev.log" 2>&1
done
sha256sum /out/*.apk
