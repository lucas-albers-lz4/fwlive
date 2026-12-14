#!/usr/bin/env bash
# Stage the optional 25.12 runtime profile locally. This does not deploy a feed.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/feed-publish.sh
source "$root/scripts/lib/feed-publish.sh"

if [[ $# -ne 4 ]]; then
	echo "usage: $0 BUILD_ROOT NEW_OUTPUT_DIR APK_PRIVATE_KEY APK_PUBLIC_KEY" >&2
	exit 2
fi
build="$(realpath -e -- "$1")"
[[ ! -e "$2" && ! -L "$2" ]] || exit 2
output="$(realpath -m -- "$2")"
secret="$(realpath -e -- "$3")"
public="$(realpath -e -- "$4")"
[[ -d "$build" && -f "$secret" && -f "$public" && "$secret" != "$public" ]] || exit 2
[[ ! -e "$output" && ! -L "$output" ]] || {
	echo "Optional feed output must be a new directory" >&2
	exit 2
}

version=25.12
label="$(sdk_matrix_version_label "$version")"
pkg_version="$(feed_publish_pkg_version)"
app_dir="$build/x86_64/$label/fwlive"
feed_publish_resolve_artifacts "$label" "$pkg_version" "$app_dir" || exit 1
app_artifacts=("${FEED_PUBLISH_ARTIFACTS[@]}")
arches=(x86_64 aarch64_generic)
runtime=()
for arch in "${arches[@]}"; do
	runtime+=("$(feed_publish_find_i18n_artifact "$build/$arch/$label/fwlive" fwlive-poll-runtime)") || exit 1
done

# Only the private temporary directory is removed on failure. The final
# directory receives no files until metadata and both runtime cells agree.
work="$(mktemp -d "$(dirname "$output")/.fwlive-optional.XXXXXX")"
trap 'rm -r -- "$work"' EXIT
stage="$work/feed"
cell="$stage/25.12/all"
meta="$work/metadata"
keys="$work/keys"
mkdir -p "$cell" "$meta" "$keys"
copy_archive() {
	[[ "$1" == *.apk && -f "$1" && ! -L "$1" ]] || return 1
	local archive="${1##*/}"
	install -m 0644 -- "$1" "$cell/${archive%.apk}-$2.apk"
}
for path in "${app_artifacts[@]}"; do copy_archive "$path" noarch; done
for index in "${!arches[@]}"; do
	copy_archive "${runtime[index]}" "${arches[index]}"
done
openssl pkey -pubin -in "$public" -pubout -out "$keys/fwlive-feed.rsa.pub"
feed_publish_apply_sdk_pin "$version"
docker run --rm --pull never --network none --platform linux/amd64 \
	--user "$(id -u):$(id -g)" \
	-v "$cell:/feed" -v "$meta:/metadata" -v "$keys:/keys:ro" \
	-v "$secret:/signing.rsa:ro" "$SDK_MATRIX_IMAGE" sh -ec '
		apk=/builder/staging_dir/host/bin/apk
		cd /feed
		"$apk" mkndx --allow-untrusted --sign /signing.rsa --pkgname-spec "$1" --output packages.adb *.apk
		"$apk" verify --keys-dir /keys packages.adb
		"$apk" adbdump --allow-untrusted --format json packages.adb >/metadata/all.json
	' sh '${name}-${version}-${arch}.apk'
python3 "$root/scripts/lib/feed-apk-profile.py" "$cell" optional <"$meta/all.json" >/dev/null
install -m 0644 -- "$keys/fwlive-feed.rsa.pub" "$stage/"
mv -T --no-clobber -- "$stage" "$output"
[[ ! -e "$stage" ]] || { echo "Optional feed output already exists" >&2; exit 1; }
printf '%s\n' "$output"
