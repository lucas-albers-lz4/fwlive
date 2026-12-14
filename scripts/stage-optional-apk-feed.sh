#!/usr/bin/env bash
# Stage the optional 25.12 runtime profile locally. This does not deploy a feed.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/feed-publish.sh
source "$root/scripts/lib/feed-publish.sh"

usage() {
	echo "usage: $0 [--trial-revisions APP_RELEASE RUNTIME_RELEASE] BUILD_ROOT NEW_OUTPUT_DIR APK_PRIVATE_KEY APK_PUBLIC_KEY" >&2
	exit 2
}
trial_app=
trial_runtime=
if [[ "${1:-}" == --trial-revisions ]]; then
	[[ $# -eq 7 ]] || usage
	trial_app="$2"
	trial_runtime="$3"
	[[ "$trial_app" =~ ^[1-9][0-9]*$ && "$trial_runtime" =~ ^[1-9][0-9]*$ ]] || usage
	shift 3
fi
[[ $# -eq 4 ]] || usage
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

# The profile belongs to the checked-out release recipe, not an ambient
# version or caller-supplied variable. This remains an explicit local stage.
[[ "$(feed_publish_apk_recipe_profile "$root")" == optional-install-if-v1 ]] || {
	echo "Selected release recipe does not enable the optional Poll profile" >&2
	exit 1
}

version=25.12
label="$(sdk_matrix_version_label "$version")"
app_version="$(feed_publish_apk_recipe_version "$root/openwrt-feed/luci-app-fwlive/Makefile" "$trial_app")"
runtime_version="$(feed_publish_apk_recipe_version "$root/openwrt-feed/fwlive-poll-runtime/Makefile" "$trial_runtime")"
pkg_version="${app_version%-r*}"
app_dir="$build/x86_64/$label/fwlive"
feed_publish_resolve_artifacts "$label" "$pkg_version" "$app_dir" || exit 1
app_artifacts=("${FEED_PUBLISH_ARTIFACTS[@]}")
arm_app_dir="$build/aarch64_generic/$label/fwlive"
feed_publish_resolve_artifacts "$label" "$pkg_version" "$arm_app_dir" || exit 1
arm_app_artifacts=("${FEED_PUBLISH_ARTIFACTS[@]}")
[[ ${#app_artifacts[@]} -eq ${#arm_app_artifacts[@]} ]] || exit 1
for index in "${!app_artifacts[@]}"; do
	[[ "${app_artifacts[index]##*/}" == "${arm_app_artifacts[index]##*/}" ]] || exit 1
	cmp -s -- "${app_artifacts[index]}" "${arm_app_artifacts[index]}" || {
		echo "Noarch APK differs between SDK targets: ${app_artifacts[index]##*/}" >&2
		exit 1
	}
done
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
	-v "$cell:/feed:ro" -v "$meta:/metadata" -v "$keys:/keys:ro" \
	-v "$secret:/signing.rsa:ro" "$SDK_MATRIX_IMAGE" sh -ec '
		apk=/builder/staging_dir/host/bin/apk
		cd /feed
		"$apk" mkndx --allow-untrusted --sign /signing.rsa --pkgname-spec "$1" --output /metadata/packages.adb *.apk
		"$apk" verify --keys-dir /keys /metadata/packages.adb
		"$apk" adbdump --allow-untrusted --format json /metadata/packages.adb >/metadata/all.json
		for archive in *.apk; do
			# Reindex this file alone to calculate the same digest used by
			# the signed index. Package info has a different hashes field.
			"$apk" mkndx --allow-untrusted --output /metadata/archive.adb "$archive" >/dev/null
			"$apk" adbdump --allow-untrusted --format json /metadata/archive.adb >"/metadata/$archive.json"
		done
	' sh '${name}-${version}-${arch}.apk'
python3 "$root/scripts/lib/feed-apk-profile.py" "$cell" "$meta" "$app_version" "$runtime_version" <"$meta/all.json"
install -m 0644 -- "$meta/packages.adb" "$cell/"
install -m 0644 -- "$keys/fwlive-feed.rsa.pub" "$stage/"
mv -T --no-clobber -- "$stage" "$output"
[[ ! -e "$stage" ]] || { echo "Optional feed output already exists" >&2; exit 1; }
printf '%s\n' "$output"
