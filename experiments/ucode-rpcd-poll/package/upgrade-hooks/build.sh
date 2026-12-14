#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Build small, unsigned fixtures using the pinned 25.12.5 APK tooling.
set -eu
[ "$#" = 1 ] || { echo 'Usage: build.sh NEW_OUTPUT_DIRECTORY' >&2; exit 2; }
mkdir -- "$1"
out=$(CDPATH='' cd -- "$1" && pwd)
source_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
image=ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2
docker run --rm --pull never --network none --user "$(id -u):$(id -g)" \
	--mount "type=bind,src=$source_dir,dst=/experiment,readonly" \
	--mount "type=bind,src=$out,dst=/output" \
	--entrypoint /bin/sh "$image" /experiment/mkpkg.sh

install -m 0644 "$source_dir/guest-run.sh" "$out/guest-run.sh"
(cd -- "$out" && sha256sum guest-run.sh probe-*.apk > SHA256SUMS)
