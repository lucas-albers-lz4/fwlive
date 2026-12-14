#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Build unsigned fixture packages using only the pinned offline SDK cache.
set -eu
[ "$#" = 4 ] || { [ "$#" = 5 ] && [ "$5" = --installed-layout ]; } || exit 2
[ "$1" = --disposable-qemu ] || exit 2
repo=$(realpath "$(dirname "$0")/../../..")
out=$(realpath -m "$2")
cache=$(realpath "$3")
volume=$4
[ ! -e "$out" ] && [ ! -L "$2" ] || exit 1
case "$out/" in "$repo/"*|"$cache/"*) exit 1;; esac
[ -d "$cache/feeds" ] && [ -d "$cache/dl" ]
docker volume inspect "$volume" >/dev/null
stage=$(mktemp -d /tmp/fw1505-current-apk.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
case "${5-}" in
	--installed-layout) staging_script='stage-installed.sh'; revisions=1610 ;;
	'') staging_script=stage.sh; revisions='1505 1506' ;;
esac
sh "$repo/experiments/wan-contract/current-apk-lab/$staging_script" --disposable-qemu "$repo" "$stage/source"
cp "$repo/experiments/wan-contract/current-apk-lab/build-in-sdk.sh" "$stage/source/build.sh"
mkdir -m 700 "$out"
docker run --rm --pull never --network none \
 --mount "type=bind,src=$stage/source,dst=/source,readonly" \
 --mount "type=bind,src=$cache,dst=/feed-cache,readonly" \
 --mount "type=bind,src=$out,dst=/out" \
 --mount "type=volume,src=$volume,dst=/cached,readonly" \
 -e SOURCE_DATE_EPOCH="$(git -C "$repo" show -s --format=%ct HEAD)" \
 -e FWLIVE_WAN_TRIAL_REVISIONS="$revisions" \
 ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2 sh /source/build.sh
