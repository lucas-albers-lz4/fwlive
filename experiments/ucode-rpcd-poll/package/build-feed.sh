#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Unsigned x86/64 proof build; output and caches must be outside the repository.
set -eu
[ "$#" = 4 ] && [ "$1" = --disposable-qemu ] || exit 2
repo=$(realpath "$(dirname "$0")/../../..")
out=$(realpath -m "$2")
cache=$(realpath "$3")
volume=$4
[ ! -e "$out" ] && [ ! -L "$2" ] || exit 1
case "$out/" in "$repo/"*|"$cache/"*) exit 1 ;; esac
[ -d "$cache/feeds" ] && [ -d "$cache/dl" ] || exit 1
docker volume inspect "$volume" >/dev/null
mkdir -m 0700 "$out"
epoch=${SOURCE_DATE_EPOCH:-$(git -C "$repo" show -s --format=%ct HEAD)}
case "$epoch" in ''|*[!0-9]*) exit 2 ;; esac
docker run --rm --pull never --network none \
	--mount "type=bind,src=$repo,dst=/source,readonly" \
	--mount "type=bind,src=$cache,dst=/feed-cache,readonly" \
	--mount "type=bind,src=$out,dst=/out" \
	--mount "type=volume,src=$volume,dst=/cached,readonly" \
	-e SOURCE_DATE_EPOCH="$epoch" \
	ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2 \
	sh /source/experiments/ucode-rpcd-poll/package/build-feed-sdk.sh
