#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Invoked in the SDK container by build.sh.
set -eu
apk=/builder/staging_dir/host/bin/apk
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/usr/libexec/fwlive-apk-hook-probe"

for revision in 1 2 3 4; do
	printf '%s\n' "$revision" > "$stage/usr/libexec/fwlive-apk-hook-probe/marker"
	case "$revision" in
		1) set -- ;;
		2|4) set -- --script pre-upgrade:/experiment/pre-upgrade ;;
		3) set -- --script pre-upgrade:/experiment/reject-upgrade ;;
	esac
	if [ "$revision" != 1 ]; then
		set -- "$@" --script post-upgrade:/experiment/post-upgrade
	fi
	"$apk" mkpkg --info name:fwlive-apk-hook-probe --info "version:0.0.1-r$revision" \
		--info arch:noarch --files "$stage" --output "/output/probe-$revision.apk" "$@"
done
