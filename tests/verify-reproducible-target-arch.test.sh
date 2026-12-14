#!/usr/bin/env bash
# Host proof: verify-reproducible-build.sh locates artifacts under the
# resolved SDK_MATRIX_PACKAGE_ARCH dir (issue #518) and fails closed when
# no artifact exists (issue #494). Docker is not required.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/verify-reproducible-build.sh
source "$REPO/scripts/verify-reproducible-build.sh"

fail=0
ok() { echo "ok: $*"; }
bad() { echo "FAIL: $*" >&2; fail=1; }

if grep -q 'out/x86_64' "$REPO/scripts/verify-reproducible-build.sh"; then
	bad "verify-reproducible-build.sh still hardcodes out/x86_64"
else
	ok "no hardcoded out/x86_64"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ROOT="$TMP"

label="$(sdk_matrix_version_label 24.10)"
mkdir -p "$TMP/out/x86_64/${label}/fwlive" "$TMP/out/aarch64_generic/${label}/fwlive"
printf 'x86-decoy\n' >"$TMP/out/x86_64/${label}/fwlive/luci-app-fwlive_0_all.ipk"
printf 'arm-real\n' >"$TMP/out/aarch64_generic/${label}/fwlive/luci-app-fwlive_0_all.ipk"

sdk_matrix_resolve armsr-armv8 24.10
got="$(artifact_sha "$label")" || {
	bad "artifact_sha failed for armsr-armv8"
	got=""
}
got_path="${got#* }"
if [[ "$got_path" == *"/out/aarch64_generic/"* && "$got_path" != *"/out/x86_64/"* ]]; then
	ok "armsr-armv8 looks under out/aarch64_generic/"
else
	bad "armsr-armv8 path: ${got_path:-<empty>}"
fi

want_hash="$(sha256sum "$TMP/out/aarch64_generic/${label}/fwlive/luci-app-fwlive_0_all.ipk" | awk '{print $1}')"
got_hash="${got%% *}"
if [[ -n "$got_hash" && "$got_hash" == "$want_hash" ]]; then
	ok "armsr-armv8 hashes aarch64_generic artifact (not x86_64 decoy)"
else
	bad "armsr-armv8 hash '${got_hash}' want '${want_hash}'"
fi

rm -rf "$TMP/out/aarch64_generic"
if artifact_sha "$label" >/dev/null 2>&1; then
	bad "artifact_sha succeeded with only x86_64 present after armsr resolve"
else
	ok "exist-guard: missing aarch64_generic dir fails closed"
fi

sdk_matrix_resolve x86-64 24.10
got="$(artifact_sha "$label")" || {
	bad "artifact_sha failed for x86-64"
	got=""
}
got_path="${got#* }"
if [[ "$got_path" == *"/out/x86_64/"* ]]; then
	ok "x86-64 looks under out/x86_64/"
else
	bad "x86-64 path: ${got_path:-<empty>}"
fi

# Issue #494: empty hashes must not compare equal — fail closed with no artifact.
rm -rf "$TMP/out"
mkdir -p "$TMP/out"
sdk_matrix_feeds_ready() { return 0; }
sdk_matrix_make() { :; }
sdk_matrix_copy_out() { :; }
sdk_matrix_clean_package() { :; }
empty_log="$TMP/empty.log"
if verify_one 24.10 >"$empty_log" 2>&1; then
	bad "verify_one succeeded with empty out/"
else
	ok "verify_one fails with empty out/"
fi
if grep -q '== OK:' "$empty_log"; then
	bad "verify_one printed reproducible OK with empty out/"
else
	ok "verify_one did not print OK with empty out/"
fi
if grep -q 'no artifact after pass 1' "$empty_log"; then
	ok "verify_one reported missing pass-1 artifact"
else
	bad "verify_one did not report missing pass-1 artifact"
fi

# Pass-2 disappearance: pass 1 hashes an artifact, then copy_out deletes it.
sdk_matrix_resolve x86-64 24.10
pass1="$TMP/out/${SDK_MATRIX_PACKAGE_ARCH}/${label}/fwlive/luci-app-fwlive_0_all.ipk"
mkdir -p "$(dirname "$pass1")"
printf 'pass1\n' >"$pass1"
copy_calls=0
sdk_matrix_copy_out() {
	copy_calls=$((copy_calls + 1))
	if [[ "$copy_calls" -ge 2 ]]; then
		rm -f "$pass1"
	fi
}
pass2_log="$TMP/pass2.log"
if verify_one 24.10 >"$pass2_log" 2>&1; then
	bad "verify_one succeeded when pass 2 had no artifact"
else
	ok "verify_one fails when pass 2 drops the artifact"
fi
if grep -q 'no artifact after pass 2' "$pass2_log"; then
	ok "verify_one reported missing pass-2 artifact"
else
	bad "verify_one did not report missing pass-2 artifact: $(tr '\n' ' ' <"$pass2_log")"
fi

if grep -q 'luci-app-fwlive-\*\.apk' "$REPO/scripts/verify-reproducible-build.sh" &&
	! grep -q 'sdk_matrix_out_package_candidates' "$REPO/scripts/verify-reproducible-build.sh"; then
	bad "artifact_sha still uses a drifted inline apk glob"
else
	ok "artifact_sha uses sdk_matrix_out_package_candidates"
fi

# Issue #1281: failed clean/make must not hash a leftover artifact twice.
sdk_matrix_resolve x86-64 24.10
leftover="$TMP/out/${SDK_MATRIX_PACKAGE_ARCH}/${label}/fwlive/luci-app-fwlive_0_all.ipk"
mkdir -p "$(dirname "$leftover")"
printf 'old-builder\n' >"$leftover"
sdk_matrix_feeds_ready() { return 0; }
sdk_matrix_make() {
	echo "INJECT: SDK package clean failed (rc=43); old builder artifact unchanged" >&2
	return 43
}
sdk_matrix_copy_out() { echo "INJECT: copy would reuse leftover" >&2; return 0; }
sdk_matrix_clean_package() {
	echo "INJECT: SDK package clean failed (rc=43); old builder artifact unchanged" >&2
	return 43
}
clean_log="$TMP/clean-fail.log"
if verify_one 24.10 >"$clean_log" 2>&1; then
	bad "verify_one succeeded after failed clean/make with leftover artifact"
else
	ok "verify_one fails after failed clean/make"
fi
if grep -q '== OK:' "$clean_log"; then
	bad "verify_one printed reproducible OK after failed clean/make"
else
	ok "verify_one did not print OK after failed clean/make"
fi
if grep -q 'make pass 1 failed' "$clean_log"; then
	ok "verify_one reported make pass 1 failure"
else
	bad "verify_one did not report make failure: $(tr '\n' ' ' <"$clean_log")"
fi

# Initial docker-sdk build failure with a leftover host artifact.
mkdir -p "$TMP/scripts"
cat >"$TMP/scripts/docker-sdk.sh" <<'EOF'
#!/bin/sh
echo "INJECT: docker-sdk build failed" >&2
exit 42
EOF
chmod +x "$TMP/scripts/docker-sdk.sh"
sdk_matrix_feeds_ready() { return 1; }
docker_log="$TMP/docker-fail.log"
if verify_one 24.10 >"$docker_log" 2>&1; then
	bad "verify_one succeeded after failed docker-sdk build with leftover artifact"
else
	ok "verify_one fails after failed docker-sdk build"
fi
if grep -q '== OK:' "$docker_log"; then
	bad "verify_one printed reproducible OK after failed docker-sdk build"
else
	ok "verify_one did not print OK after failed docker-sdk build"
fi
if grep -q 'initial docker-sdk build failed' "$docker_log"; then
	ok "verify_one reported docker-sdk build failure"
else
	bad "verify_one did not report docker-sdk failure: $(tr '\n' ' ' <"$docker_log")"
fi
sdk_matrix_feeds_ready() { return 0; }
sdk_matrix_make() { :; }
sdk_matrix_copy_out() { :; }
sdk_matrix_clean_package() { :; }

# Underscore-apk shape accepted by copy_out / feed staging (#807).
sdk_matrix_resolve x86-64 24.10
rm -rf "$TMP/out"
mkdir -p "$TMP/out/${SDK_MATRIX_PACKAGE_ARCH}/${label}/fwlive"
printf 'underscore-apk\n' >"$TMP/out/${SDK_MATRIX_PACKAGE_ARCH}/${label}/fwlive/luci-app-fwlive_0.1.46.apk"
got="$(artifact_sha "$label")" || {
	bad "artifact_sha missed luci-app-fwlive_*.apk"
	got=""
}
got_path="${got#* }"
if [[ "$got_path" == *luci-app-fwlive_0.1.46.apk ]]; then
	ok "underscore apk shape is found"
else
	bad "underscore apk path: ${got_path:-<empty>}"
fi
want_hash="$(sha256sum "$TMP/out/${SDK_MATRIX_PACKAGE_ARCH}/${label}/fwlive/luci-app-fwlive_0.1.46.apk" | awk '{print $1}')"
got_hash="${got%% *}"
if [[ -n "$got_hash" && "$got_hash" == "$want_hash" ]]; then
	ok "underscore apk hashes"
else
	bad "underscore apk hash '${got_hash}' want '${want_hash}'"
fi

rm -f "$TMP/out/${SDK_MATRIX_PACKAGE_ARCH}/${label}/fwlive/luci-app-fwlive_0.1.46.apk"
printf 'hyphen-apk\n' >"$TMP/out/${SDK_MATRIX_PACKAGE_ARCH}/${label}/fwlive/luci-app-fwlive-0.1.46.apk"
got="$(artifact_sha "$label")" || {
	bad "artifact_sha missed luci-app-fwlive-*.apk"
	got=""
}
got_path="${got#* }"
if [[ "$got_path" == *luci-app-fwlive-0.1.46.apk ]]; then
	ok "hyphen apk shape is found"
else
	bad "hyphen apk path: ${got_path:-<empty>}"
fi

# Matching noarch app alone must not mask a changed native runtime or a
# translation missing from either build pass.
mkdir -p "$TMP/openwrt-feed/"{luci-app-fwlive,fwlive-poll-runtime}
printf '%s\n' optional-install-if-v1 > "$TMP/openwrt-feed/luci-app-fwlive/apk-recipe-profile"
touch "$TMP/openwrt-feed/fwlive-poll-runtime/Makefile"
TARGET=armsr-armv8
sdk_matrix_root() { printf '%s' "$TMP"; }
optional_artifacts="$TMP/out/aarch64_generic/$(sdk_matrix_version_label 25.12)/fwlive"
mkdir -p "$optional_artifacts"
for name in luci-app-fwlive fwlive-poll-runtime luci-i18n-fwlive-{de,ru,zh-cn}; do
	printf '%s\n' "$name" > "$optional_artifacts/$name-1-r1.apk"
done
SDK_MATRIX_DIGEST_CACHE_DIR="$TMP/sdk-digests"
mkdir -p "$SDK_MATRIX_DIGEST_CACHE_DIR"
if verify_one 25.12 > "$TMP/optional-no-pin.log" 2>&1; then
	bad "reproducibility accepted a marked cell without an initial SDK digest"
fi
grep -q 'Missing or invalid build SDK digest' "$TMP/optional-no-pin.log" || bad "missing initial SDK digest was not diagnosed"
optional_pin="ghcr.io/openwrt/sdk@sha256:$(printf '1%.0s' {1..64})"
printf '%s\n' "$optional_pin" > "$SDK_MATRIX_DIGEST_CACHE_DIR/armsr-armv8_$(sdk_matrix_version_label 25.12)"
sdk_matrix_feeds_ready() { return 1; }
if verify_one 25.12 > "$TMP/optional-not-ready.log" 2>&1; then
	bad "reproducibility accepted a marked cell without prepared SDK state"
fi
grep -q 'Missing prepared build SDK state' "$TMP/optional-not-ready.log" || bad "missing prepared SDK state was not diagnosed"
sdk_matrix_feeds_ready() { :; }
sdk_matrix_make() { [[ "$SDK_MATRIX_IMAGE" == "$optional_pin" ]]; }
verify_one 25.12 > "$TMP/optional-stable.log" 2>&1 || bad "complete reproducible optional set failed"
copy_calls=0
sdk_matrix_copy_out() {
	copy_calls=$((copy_calls + 1))
	if [[ "$copy_calls" -eq 2 ]]; then
		printf 'changed runtime\n' > "$optional_artifacts/fwlive-poll-runtime-1-r1.apk"
	fi
}
if verify_one 25.12 > "$TMP/optional-changed.log" 2>&1; then
	bad "reproducibility accepted a changed native runtime"
fi
grep -q 'optional APKs differ' "$TMP/optional-changed.log" || bad "runtime mismatch was not diagnosed"
rm "$optional_artifacts/luci-i18n-fwlive-ru-1-r1.apk"
if verify_one 25.12 > "$TMP/optional-missing.log" 2>&1; then
	bad "reproducibility accepted a missing translation"
fi
grep -q 'reproducibility artifact: luci-i18n-fwlive-ru' "$TMP/optional-missing.log" || bad "missing translation was not diagnosed"
ok "optional reproducibility inventories the runtime and all three translations"

[ "$fail" = "0" ] || exit 1
echo "verify-reproducible-target-arch: ok"
