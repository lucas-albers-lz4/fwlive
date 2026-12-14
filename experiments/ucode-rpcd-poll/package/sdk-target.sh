#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Shared target selection for the private APK stages.

# shellcheck disable=SC2034 # The build entry point reads lab_image.
lab_sdk_target() {
	case "$1" in
		x86-64)
			lab_arch=x86_64
			lab_triplet=x86_64
			lab_config_target=CONFIG_TARGET_x86=y
			lab_config_subtarget=CONFIG_TARGET_x86_64=y
			lab_image=ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2
			;;
		armsr-armv8)
			lab_arch=aarch64_generic
			lab_triplet=aarch64
			lab_config_target=CONFIG_TARGET_armsr=y
			lab_config_subtarget=CONFIG_TARGET_armsr_armv8=y
			lab_image=ghcr.io/openwrt/sdk@sha256:2f787eb8673ca6bd5b408154486590ad60770f3ac4e8a85de929cf3f76dbe24d
			;;
		*) printf 'Unsupported private APK SDK target: %s\n' "$1" >&2; return 2 ;;
	esac
}

lab_sdk_check_config() {
	grep -qx "$lab_config_target" .config &&
		grep -qx "$lab_config_subtarget" .config &&
		grep -qx 'CONFIG_USE_APK=y' .config
}

lab_sdk_compiler() {
	cc="$STAGING_DIR/toolchain-${lab_arch}_gcc-14.3.0_musl/bin/$lab_triplet-openwrt-linux-musl-gcc"
	[ -x "$cc" ]
}
