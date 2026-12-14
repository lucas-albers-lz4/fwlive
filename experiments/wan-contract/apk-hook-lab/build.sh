#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run in the 25.12.5 SDK with this lab directory at /src and an empty /out.
set -eu
[ ! -e package/fwlive-wan-hook-lab ] && [ ! -L package/fwlive-wan-hook-lab ] || exit 1
[ -d /out ] && [ -z "$(ls -A /out)" ] || exit 1
cp -a /src package/fwlive-wan-hook-lab
make defconfig > /out/defconfig.log 2>&1
for version in 1.0 2.0; do
	make package/fwlive-wan-hook-lab/compile V=s LAB_VERSION="$version" >"/out/build-$version.log" 2>&1
	set -- bin/packages/x86_64/base/fwlive-wan-hook-lab-"$version"-r1.apk
	[ "$#" = 1 ] && [ -f "$1" ] || exit 1
	cp "$1" /out/
	make package/fwlive-wan-hook-lab/clean V=s LAB_VERSION="$version" >"/out/clean-$version.log" 2>&1
done
sha256sum /out/*.apk
