#!/usr/bin/env bash
# Exercise the real key mount paths with dummy keys and a stubbed Docker client.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/lib/feed-publish.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export SDK_MATRIX_DIGEST_CACHE_DIR="$tmp/cache"
mkdir -p "$SDK_MATRIX_DIGEST_CACHE_DIR" "$tmp/pkg"
printf x > "$tmp/key"
printf x > "$tmp/pkg/pkg.apk"
OPKG_FEED_SECRET_KEY="$tmp/key" APK_FEED_SECRET_KEY="$tmp/key"
export OPKG_FEED_SECRET_KEY APK_FEED_SECRET_KEY
valid="ghcr.io/openwrt/sdk@sha256:$(printf 'a%.0s' {1..64})"
cache="$(sdk_matrix_digest_cache_path x86-64 23.05)"
log="$tmp/docker.log"
MOCK_REPO="" MOCK_ID="sha256:$(printf 'b%.0s' {1..64})"
docker() {
	case "$1" in
		pull) return 0 ;;
		image) case "$4" in *RepoDigests*) printf '%s\n' "$MOCK_REPO";; *) printf '%s\n' "$MOCK_ID";; esac ;;
		run)
			printf 'run' >> "$log"
			shift
			while [[ "$#" -gt 0 ]]; do
				case "$1" in
					--rm) shift ;;
					--network|--user|--platform|-v) shift 2 || return 1 ;;
					-*) echo "unexpected docker run option: $1" >&2; return 1 ;;
					*) break ;;
				esac
			done
			printf ' %s\n' "${1-}" >> "$log"
			;;
	esac
}
sdk_matrix_feeds_ready() { return 0; }
feed_publish_export_opkg_tools() { return 0; }
feed_publish_export_apk_tools() { return 0; }
feed_publish_resolve_artifacts() { FEED_PUBLISH_ARTIFACTS=("$tmp/pkg/pkg.apk"); }
feed_keys_validate_opkg_rewrite_prefix() { return 0; }
require_file() { [[ -f "$1" ]]; }
die() { echo "$*" >&2; exit 1; }
# Source the actual validator function without executing the script's main body.
source <(sed -n '/^validate_opkg_usign_key() {/,/^}/p' "$ROOT/scripts/validate-feed-keys.sh")
check_paths() {
	local expected="$1" path rc
	for path in validator opkg apk; do
		: > "$log"
		rc=0
		case "$path" in
			validator) (validate_opkg_usign_key "$tmp/key" "$tmp/key") >/dev/null 2>&1 || rc=$? ;;
			opkg) feed_publish_stage_opkg_sdk 23.05 "$tmp/pkg" >/dev/null 2>&1 || rc=$? ;;
			apk) feed_publish_stage_apk 23.05 "$tmp/staging" 1 >/dev/null 2>&1 || rc=$? ;;
		esac
		if [[ "$expected" == pass ]]; then
			[[ "$rc" == 0 && "$(wc -l < "$log")" == 1 ]] || { echo "FAIL: $path should mount with valid pin" >&2; exit 1; }
			grep -Fxq "run $valid" "$log" || { echo "FAIL: $path used wrong image" >&2; exit 1; }
		else
			[[ "$rc" != 0 && ! -s "$log" ]] || { echo "FAIL: $path mounted with invalid pin" >&2; exit 1; }
		fi
	done
}
# Validator pulls independently. Other callers use cache when present.
MOCK_REPO="$valid"
printf '%s\n' "$valid" > "$cache"
check_paths pass
for bad in '' '@sha256:abcd' 'ghcr.io/openwrt/sdk@sha256:abcd' "evil.example/sdk@sha256:${valid##*:}" "ghcr.io/openwrt/sdk@sha256:$(printf 'z%.0s' {1..64})"; do
	MOCK_REPO="$bad"
	printf '%s\n' "$bad" > "$cache"
	check_paths fail
done
MOCK_REPO=""
rm -f "$cache"
check_paths fail
# Callers invoke the helper in conditionals: a failed resolve must not mount.
(
	sdk_matrix_resolve() { return 1; }
	: > "$log"
	if sdk_secret_pin 23.05; then exit 1; fi
	[[ ! -s "$log" ]]
)
# Older tag matrices lack digest-cache functions and select their own patch.
(
	unset -f sdk_matrix_digest_cache_path
	sdk_matrix_resolve() {
		SDK_MATRIX_IMAGE="ghcr.io/openwrt/sdk:x86-64-25.12.0"
		SDK_MATRIX_VERSION_LABEL="25.12.0"
		SDK_MATRIX_VOLUME="openwrt_sdk_x86_64_25_12_0"
	}
	MOCK_REPO="$valid"
	sdk_secret_pin 25.12
	[[ "$SDK_MATRIX_IMAGE" == "$valid" && "$SDK_MATRIX_VERSION_LABEL" == 25.12.0 \
		&& "$SDK_MATRIX_VOLUME" == openwrt_sdk_x86_64_25_12_0 ]]
)
echo 'SDK secret mount pin tests passed'
