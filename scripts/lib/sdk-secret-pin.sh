#!/usr/bin/env bash
# Pin the tag-selected SDK before mounting a signing key. Source with sdk-matrix.

sdk_secret_pin_is_trusted() {
	[[ "$1" =~ ^ghcr\.io/openwrt/sdk@sha256:[0-9a-f]{64}$ ]]
}

sdk_secret_pin() {
	local version="$1" fresh="${2:-false}" pin cache=""
	sdk_matrix_resolve x86-64 "$version" || return 1
	if [[ "$fresh" != true ]] && declare -F sdk_matrix_digest_cache_path >/dev/null; then
		cache="$(sdk_matrix_digest_cache_path x86-64 "$version")" || return 1
	fi
	if [[ -n "$cache" && -f "$cache" ]]; then
		pin="$(cat "$cache")" || return 1
	else
		# Older release-tag matrices do not provide a pin-cache helper.
		docker pull "$SDK_MATRIX_IMAGE" >/dev/null || return 1
		pin="$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$SDK_MATRIX_IMAGE" 2>/dev/null \
			| awk 'index($0, "ghcr.io/openwrt/sdk@sha256:") == 1 {print; exit}')" || return 1
	fi
	if ! sdk_secret_pin_is_trusted "$pin"; then
		echo "sdk-secret-pin: refusing secret mount without trusted SDK repository digest" >&2
		return 1
	fi
	SDK_MATRIX_IMAGE="$pin"
}
