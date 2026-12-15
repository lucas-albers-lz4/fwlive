#!/usr/bin/env bash
# Offline integration check. Requires the pinned OpenWrt 25.12 SDK in Docker.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/lib/feed-publish.sh
source "$root/scripts/lib/feed-publish.sh"
feed_publish_apply_sdk_pin 25.12
image="$SDK_MATRIX_IMAGE"
label="$(sdk_matrix_version_label 25.12)"
app_recipe="$root/openwrt-feed/luci-app-fwlive/Makefile"
runtime_recipe="$root/openwrt-feed/fwlive-poll-runtime/Makefile"
app_version="$(feed_publish_apk_recipe_version "$app_recipe")"
runtime_version="$(feed_publish_apk_recipe_version "$runtime_recipe")"
# The synthetic SDK packages exercise the recipe's real dependencies.
runtime_depends="$(sed -n 's/^[[:blank:]]*DEPENDS:=//p' "$runtime_recipe")"
runtime_depends="${runtime_depends//+/}"
previous_version="${app_version%-r*}-r0"
trial_app_release=1603
trial_runtime_release=1603
trial_app_version="$(feed_publish_apk_recipe_version "$app_recipe" "$trial_app_release")"
trial_runtime_version="$(feed_publish_apk_recipe_version "$runtime_recipe" "$trial_runtime_release")"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work"/{keys,pins,previous,base}
printf '%s\n' "$image" >"$work/pins/x86-64_$label"
openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$work/keys/test.rsa"
openssl pkey -in "$work/keys/test.rsa" -pubout -out "$work/keys/test.pub"
docker_sdk() {
	docker run --rm --pull never --network none --platform linux/amd64 \
		-v "$work:/work" --user "$1" "$image" sh -ec "$2" sh "$label" \
		"$app_version" "$runtime_version" "$previous_version" "$trial_app_version" "$trial_runtime_version" "$runtime_depends"
}
docker_sdk "$(id -u):$(id -g)" '
	cd /work
	apk=/builder/staging_dir/host/bin/apk
	cell="build/x86_64/$1/fwlive"
	arm="build/aarch64_generic/$1/fwlive"
	mkdir -p "$cell" "$arm"
	build() {
		local pkg="$1" version="$2" arch="$3" out="$4" files
		shift 4
		files=$(mktemp -d /work/payload.XXXXXXXX)
		mkdir -p "$files/usr/share/fwlive-feed-probe"
		printf "%s\n" "$arch" >"$files/usr/share/fwlive-feed-probe/$pkg"
		"$apk" mkpkg --no-xattrs -I "name:$pkg" -I "version:$version" -I "arch:$arch" \
			-F "$files" -o "$out/$pkg-$version.apk" "$@"
		rm -r "$files"
	}
	build luci-app-fwlive "$2" noarch "$cell" -I depends:libc
	build luci-app-fwlive "$4" noarch previous -I depends:libc
	for locale in de ru zh-cn; do
		build "luci-i18n-fwlive-$locale" 1-r1 noarch "$cell"
	done
	cp "$cell"/luci-*.apk "$arm"/
	build fwlive-poll-runtime "$3" x86_64 "$cell" -I "install-if:luci-app-fwlive=$2 libc" -I "depends:$7"
	build fwlive-poll-runtime "$3" aarch64_generic "$arm" -I "install-if:luci-app-fwlive=$2 libc" -I "depends:$7"
	trial_x86="trial/x86_64/$1/fwlive"
	trial_arm="trial/aarch64_generic/$1/fwlive"
	stale_x86="stale-runtime/x86_64/$1/fwlive"
	stale_arm="stale-runtime/aarch64_generic/$1/fwlive"
	mkdir -p "$trial_x86" "$trial_arm" "$stale_x86" "$stale_arm"
	build luci-app-fwlive "$5" noarch "$trial_x86" -I depends:libc
	cp "$cell"/luci-i18n-*.apk "$trial_x86"/
	cp "$trial_x86"/luci-*.apk "$trial_arm"/
	build fwlive-poll-runtime "$6" x86_64 "$trial_x86" -I "install-if:luci-app-fwlive=$5 libc" -I "depends:$7"
	build fwlive-poll-runtime "$6" aarch64_generic "$trial_arm" -I "install-if:luci-app-fwlive=$5 libc" -I "depends:$7"
	cp "$cell"/luci-*.apk "$stale_x86"/
	cp "$arm"/luci-*.apk "$stale_arm"/
	build fwlive-poll-runtime "$6" x86_64 "$stale_x86" -I "install-if:luci-app-fwlive=$2 libc" -I "depends:$7"
	build fwlive-poll-runtime "$6" aarch64_generic "$stale_arm" -I "install-if:luci-app-fwlive=$2 libc" -I "depends:$7"
	build libc 1-r1 noarch base
	for dependency in ucode ucode-mod-fs ucode-mod-resolv; do
		build "$dependency" 1-r1 noarch base
	done
	for repo in previous base; do
		"$apk" mkndx --allow-untrusted --sign keys/test.rsa --output "$repo/packages.adb" "$repo"/*.apk
	done
'
stage_optional() {
	local input="$1" output="$2"
	shift 2
	SDK_MATRIX_DIGEST_CACHE_DIR="$work/pins" "$root/scripts/stage-optional-apk-feed.sh" \
		"$@" "$input" "$output" "$work/keys/test.rsa" "$work/keys/test.pub"
}
stage_optional "$work/build" "$work/feed"
docker_sdk 0:0 '
	apk=/builder/staging_dir/host/bin/apk
	index=/work/feed/25.12/all/packages.adb
	query() {
		"$apk" --root "$guest" --no-network --repositories-file /dev/null -X "$index" \
			-X /work/previous/packages.adb -X /work/base/packages.adb "$@"
	}
	for arch in x86_64 aarch64_generic mips_24kc; do
		guest=$(mktemp -d)
		mkdir -p "$guest/etc/apk/keys"
		cp /work/feed/fwlive-feed.rsa.pub "$guest/etc/apk/keys/"
		probe="$guest/usr/share/fwlive-feed-probe"
		query --arch "$arch" add --initdb --no-scripts "luci-app-fwlive=$4"
		test ! -e "$probe/fwlive-poll-runtime"
		query add --no-scripts "luci-app-fwlive=$2"
		test "$(cat "$probe/luci-app-fwlive")" = noarch
		case "$arch" in
			mips_24kc)
				test ! -e "$probe/fwlive-poll-runtime"
				test ! -e "$probe/ucode-mod-resolv"
				;;
			*)
				test "$(cat "$probe/fwlive-poll-runtime")" = "$arch"
				test -f "$probe/ucode-mod-resolv"
				;;
		esac
		query add --no-scripts "luci-app-fwlive=$4"
		test ! -e "$probe/fwlive-poll-runtime"
		test ! -e "$probe/ucode-mod-resolv"
		echo "PASS signed optional APK upgrade and rollback for $arch"
	done
	mkdir /tmp/fwlive-empty-keys
	if "$apk" verify --keys-dir /tmp/fwlive-empty-keys "$index" >/tmp/fwlive-verify 2>&1; then
		echo "APK unexpectedly verified without the test key" >&2
		exit 1
	fi
	grep -q "UNTRUSTED signature" /tmp/fwlive-verify
'

# Exercise the publish entry point with the real optional signer. The old IPK
# signers are stubs here; separate publisher tests cover their existing path.
checkout="$work/checkout"
mkdir -p "$checkout/openwrt-feed"/{luci-app-fwlive,fwlive-poll-runtime} "$checkout/scripts"
cp -r "$root/scripts"/{lib,feeds.lock} "$checkout/scripts/"
cp "$root/scripts"/{publish-packages,stage-optional-apk-feed}.sh "$checkout/scripts/"
cp "$app_recipe" "$root/openwrt-feed/luci-app-fwlive/apk-recipe-profile" "$checkout/openwrt-feed/luci-app-fwlive/"
cp "$runtime_recipe" "$checkout/openwrt-feed/fwlive-poll-runtime/"
cp -r "$work/build" "$checkout/out"
cat >>"$checkout/scripts/lib/feed-publish.sh" <<'STUB'
feed_publish_stage_opkg() {
	mkdir -p "$2/$1"
	printf 'legacy staging fixture\n' >"$2/$1/Packages.sig"
}
feed_publish_stage_apk() {
	mkdir -p "$2/$1/all"
	printf 'stock staging fixture\n' >"$2/$1/all/packages.adb"
}
STUB
for line in 23.05 24.10; do
	legacy_label="$(sdk_matrix_version_label "$line")"
	legacy="$checkout/out/x86_64/$legacy_label/fwlive"
	mkdir -p "$legacy"
	printf 'legacy app\n' >"$legacy/luci-app-fwlive_${app_version%-r*}_all.ipk"
	for locale in de ru zh-cn; do
		printf 'legacy locale\n' >"$legacy/luci-i18n-fwlive-${locale}_1_all.ipk"
	done
done
export SDK_MATRIX_DIGEST_CACHE_DIR="$work/pins"
# Only the actual signer image is used. Other SDK pins are inert provenance
# fixtures, with a different ARM digest to catch accidental target reuse.
for line in 23.05 24.10; do
	cp "$work/pins/x86-64_$label" "$work/pins/x86-64_$(sdk_matrix_version_label "$line")"
done
arm_digest="ghcr.io/openwrt/sdk@sha256:$(printf armsr-armv8 | sha256sum | awk '{print $1}')"
printf '%s\n' "$arm_digest" >"$work/pins/armsr-armv8_$label"
publish_fixture() {
	FWLIVE_GIT_TAG=v0.1.61 OPKG_FEED_PUBLIC_KEY="$work/keys/opkg.pub" \
		APK_FEED_SECRET_KEY="$work/keys/test.rsa" APK_FEED_PUBLIC_KEY="$work/keys/test.pub" \
		"$checkout/scripts/publish-packages.sh" "$1"
}
printf 'unused legacy fixture public key\n' >"$work/keys/opkg.pub"
publish_fixture feed-staging
signed_stage="$checkout/feed-staging"
if FWLIVE_PKG_VERSION=99.99.99 publish_fixture feed-staging >"$work/wrong-publish-version.log" 2>&1; then
	echo "Optional publisher unexpectedly accepted a mismatched package version" >&2
	exit 1
fi
grep -Fq 'FWLIVE_PKG_VERSION differs from the selected APK recipe' "$work/wrong-publish-version.log"
[[ -s "$signed_stage/25.12/all/packages.adb" ]]
find "$signed_stage" -name '.fwlive-*' -print >"$work/scratch-left"
[[ ! -s "$work/scratch-left" ]]
for line in 23.05 24.10; do
	[[ -s "$signed_stage/$line/Packages.sig" ]]
done
(
	# shellcheck source=../scripts/lib/feed-publish.sh
	source "$checkout/scripts/lib/feed-publish.sh"
	if feed_publish_stage_release_assets "$work/incomplete-assets" "${app_version%-r*}"; then
		echo "Optional release assets unexpectedly staged without signed feed output" >&2
		exit 1
	fi
	[[ ! -e "$work/incomplete-assets" ]]
	arm_archive="$signed_stage/25.12/all/fwlive-poll-runtime-$runtime_version-aarch64_generic.apk"
	mv "$arm_archive" "$work/missing-arm"
	if feed_publish_stage_release_assets "$work/incomplete-assets" "${app_version%-r*}" "$signed_stage"; then
		echo "Optional release assets unexpectedly staged without the ARM runtime" >&2
		exit 1
	fi
	[[ ! -e "$work/incomplete-assets" ]]
	mv "$work/missing-arm" "$arm_archive"
	feed_publish_stage_release_assets "$work/assets" "${app_version%-r*}" "$signed_stage"
)
python3 - "$root" "$signed_stage" "$work/assets" "$app_version" "$runtime_version" "$image" "$arm_digest" <<'PYTEST'
import hashlib
import json
import os
from pathlib import Path
import runpy
import sys

root, stage, assets = map(Path, sys.argv[1:4])
app, runtime, x86, arm = sys.argv[4:]
records = json.loads((stage / "manifest.json").read_text())["packages"]
assert [cell["openwrt"] for cell in records] == ["23.05", "24.10", "25.12"]
cell = records[-1]
archives = stage / "25.12/all"
noarch = [f"luci-app-fwlive-{app}", *(f"luci-i18n-fwlive-{l}-1-r1" for l in ("de", "ru", "zh-cn"))]
expected_archives = {f"{name}-noarch.apk" for name in noarch}
expected_archives.update(f"fwlive-poll-runtime-{runtime}-{arch}.apk" for arch in ("x86_64", "aarch64_generic"))
assert cell["file"] == f"luci-app-fwlive-{app}-noarch.apk"
receipt = {package["file"]: package for package in cell["artifacts"]}
assert len(cell["artifacts"]) == len(receipt) == 6
assert receipt.keys() == expected_archives
expected_assets = {
    f"luci-{package}_{version}_{line}_all.ipk"
    for line in ("23.05", "24.10")
    for package, version in [("app-fwlive", app.rsplit("-r", 1)[0]), *[(f"i18n-fwlive-{l}", "1") for l in ("de", "ru", "zh-cn")]]
}
for filename, package in receipt.items():
    name = filename.removesuffix("-noarch.apk") + ".apk" if filename.endswith("-noarch.apk") else filename
    expected_assets.add(name)
    payload = (archives / filename).read_bytes()
    assert (assets / name).read_bytes() == payload
    assert package["sha256"] == hashlib.sha256(payload).hexdigest()
for arch, digest in (("x86_64", x86), ("aarch64_generic", arm)):
    package = receipt[f"fwlive-poll-runtime-{runtime}-{arch}.apk"]
    assert package["arch"] == arch and package["sdk_digest"] == digest
assert {path.name for path in stage.iterdir()} == {"23.05", "24.10", "25.12", "fwlive-feed.rsa.pub", "manifest.json", "public.key"}
guard = runpy.run_path(str(root / "scripts/guard-release-assets.py"))
local = guard["local_assets"](assets)
assert set(local) == expected_assets
published = [{"name": name, "digest": digest, "state": "uploaded"} for name, digest in local.items()]
os.environ["GITHUB_REPOSITORY"] = "fixture/fwlive"

def api(endpoint, **kwargs):
    if endpoint.endswith("/assets?per_page=100"):
        return [published]
    return {"tag_name": "v0.1.61", "id": 1, "immutable": True, "draft": False}

check = guard["check"]
check.__globals__["api"] = api
assert check("v0.1.61", assets) == "published"
published[:] = [item for item in published if not item["name"].endswith("-aarch64_generic.apk")]
try:
    check("v0.1.61", assets)
except ValueError as error:
    assert "published release package names or digests differ" in str(error)
else:
    raise AssertionError("release asset guard accepted a published release with the ARM runtime missing")
PYTEST
echo 'PASS optional publisher records and stages the complete signed APK set'
(
	# shellcheck source=../scripts/lib/feed-publish.sh
	source "$checkout/scripts/lib/feed-publish.sh"
	cp -r "$signed_stage" "$work/invalid-receipt-stage"
	receipt="$work/pins/armsr-armv8_$label"
	for invalid_digest in "" "${arm_digest/ghcr.io/example.invalid}" "${arm_digest/ghcr.io/ghcr .io}"; do
		printf '%s\n' "$invalid_digest" >"$receipt"
		if feed_publish_write_manifest "$work/invalid-receipt-stage" v0.1.61 "${app_version%-r*}" >"$work/invalid-receipt.log" 2>&1; then
			echo "Optional publisher unexpectedly accepted an invalid ARM SDK receipt" >&2
			exit 1
		fi
		grep -Fq 'Missing or invalid build SDK digest for armsr-armv8 25.12 runtime' "$work/invalid-receipt.log"
	done
	printf '%s\n' "$arm_digest" >"$receipt"
)
echo 'PASS optional publisher rejects empty, wrong-repository and malformed ARM SDK receipts'


# With an older checkout's absent marker the ordinary path still works even
# if the optional entry point and validator are absent.
rm "$checkout/openwrt-feed/luci-app-fwlive/apk-recipe-profile" \
	"$checkout/scripts/stage-optional-apk-feed.sh" "$checkout/scripts/lib/feed-apk-profile.py"
publish_fixture feed-staging-stock
grep -Fxq 'stock staging fixture' "$checkout/feed-staging-stock/25.12/all/packages.adb"
(
	# shellcheck source=../scripts/lib/feed-publish.sh
	source "$checkout/scripts/lib/feed-publish.sh"
	feed_publish_stage_release_assets "$work/stock-assets" "${app_version%-r*}"
)
[[ "$(find "$work/stock-assets" -type f | wc -l)" -eq 12 ]]
echo 'PASS older publisher profile keeps the stock asset and feed staging path'

# A target-specific noarch payload must never be silently published.
arm_app="$work/build/aarch64_generic/$label/fwlive/luci-app-fwlive-$app_version.apk"
cp "$arm_app" "$work/arm-app"
printf x >> "$arm_app"
if stage_optional "$work/build" "$work/different-noarch" >"$work/different-noarch.log" 2>&1; then
	echo "APK feed unexpectedly accepted differing noarch packages" >&2
	exit 1
fi
[[ ! -e "$work/different-noarch" ]]
grep -q 'Noarch APK differs between SDK targets' "$work/different-noarch.log"
mv "$work/arm-app" "$arm_app"
echo 'PASS signed optional staging rejects differing noarch packages'

# Keep both correct filenames and equal versions, while swapping their payloads.
archive="fwlive-poll-runtime-$runtime_version.apk"
x86="$work/build/x86_64/$label/fwlive/$archive"
arm="$work/build/aarch64_generic/$label/fwlive/$archive"
mv "$x86" "$work/runtime"
mv "$arm" "$x86"
mv "$work/runtime" "$arm"
if stage_optional "$work/build" "$work/swapped" >"$work/swapped.log" 2>&1; then
	echo "APK feed unexpectedly accepted swapped architecture payloads" >&2
	exit 1
fi
[[ ! -e "$work/swapped" ]]
grep -q 'APK archive does not match its signed index record' "$work/swapped.log"
echo 'PASS signed optional staging rejects swapped architecture payloads'

if stage_optional "$work/trial" "$work/wrong-app" >"$work/wrong-app.log" 2>&1; then
	echo "APK feed unexpectedly accepted the wrong app revision" >&2
	exit 1
fi
[[ ! -e "$work/wrong-app" ]]
grep -Fq "app revision $trial_app_version does not match expected $app_version" "$work/wrong-app.log"
if stage_optional "$work/stale-runtime" "$work/wrong-runtime" >"$work/wrong-runtime.log" 2>&1; then
	echo "APK feed unexpectedly accepted the wrong runtime revision" >&2
	exit 1
fi
[[ ! -e "$work/wrong-runtime" ]]
grep -Fq "runtime revision $trial_runtime_version does not match expected $runtime_version" "$work/wrong-runtime.log"
echo 'PASS signed optional staging rejects both wrong recipe revisions'

stage_optional "$work/trial" "$work/opt-in-trial" --trial-revisions "$trial_app_release" "$trial_runtime_release"
[[ -s "$work/opt-in-trial/25.12/all/packages.adb" ]]
echo 'PASS signed optional staging accepts explicitly selected trial revisions'
