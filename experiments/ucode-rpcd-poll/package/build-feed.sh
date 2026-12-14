#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Unsigned proof build; output and caches must be outside the repository.
set -eu
[ "$#" = 4 ] || [ "$#" = 6 ] || [ "$#" = 8 ] || exit 2
[ "$1" = --disposable-qemu ] || exit 2
repo=$(realpath "$(dirname "$0")/../../..")
out=$(realpath -m "$2")
cache=$(realpath "$3")
volume=$4
trial_app=${5:-}
trial_runtime=${6:-}
target=x86-64
if [ "$#" -ge 6 ]; then
	for revision in "$trial_app" "$trial_runtime"; do
		case "$revision" in ''|0*|*[!0-9]*) exit 2 ;; esac
	done
fi
if [ "$#" = 8 ]; then
	[ "$7" = --target ] || exit 2
	target=$8
fi
# shellcheck source-path=SCRIPTDIR
. "$repo/experiments/ucode-rpcd-poll/package/sdk-target.sh"
lab_sdk_target "$target"
[ ! -e "$out" ] && [ ! -L "$2" ] || exit 1
case "$out/" in "$repo/"*|"$cache/"*) exit 1 ;; esac
[ -d "$cache/feeds" ] && [ -d "$cache/dl" ] || exit 1
docker volume inspect "$volume" >/dev/null
mkdir -m 0700 "$out"
epoch=${SOURCE_DATE_EPOCH:-$(git -C "$repo" show -s --format=%ct HEAD)}
case "$epoch" in ''|*[!0-9]*) exit 2 ;; esac
# shellcheck disable=SC2154 # lab_image is supplied by sdk-target.sh.
docker run --rm --pull never --network none \
	--mount "type=bind,src=$repo,dst=/source,readonly" \
	--mount "type=bind,src=$cache,dst=/feed-cache,readonly" \
	--mount "type=bind,src=$out,dst=/out" \
	--mount "type=volume,src=$volume,dst=/cached,readonly" \
	-e SOURCE_DATE_EPOCH="$epoch" -e FWLIVE_LAB_APK_TARGET="$target" \
	-e FWLIVE_TRIAL_APP_RELEASE="$trial_app" -e FWLIVE_TRIAL_RUNTIME_RELEASE="$trial_runtime" \
	"$lab_image" \
	sh /source/experiments/ucode-rpcd-poll/package/build-feed-sdk.sh
