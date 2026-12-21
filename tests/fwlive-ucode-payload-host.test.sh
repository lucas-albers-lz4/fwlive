#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Fast fixtures for the same verifier that inspects extracted SDK packages.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git archive HEAD openwrt-feed | tar -x -C "$work"
app="$work/openwrt-feed/luci-app-fwlive"
root="$work/payload"
lib="$root/usr/libexec"
check() {
	python3 -B tests/fwlive-ucode-payload.test.py "$1" "$root"
}
expect_count() {
	check "$1" | grep -Fx "$1 ucode payload matches Git ($2 modules)"
}

mkdir -p "$lib"
cp "$app/root/usr/libexec/"*.uc "$lib/"
cp "$app/legacy/fwlive-poll-legacy.uc" "$lib/"
expect_count 23.05 3
cp "$app/legacy/fwlive-log-file.uc" "$lib/"
expect_count 24.10 4
rm "$lib/fwlive-poll-legacy.uc" "$lib/fwlive-log-file.uc"
mkdir "$lib/fwlive-poll" "$lib/fwlive-wan-native"
cp "$app/current/poll-window.uc" "$lib/fwlive-poll/"
cp "$app/current/wan/"*.uc "$lib/fwlive-wan-native/"
expect_count 25.12-app 12

reject() {
	if check 25.12-app >"$work/result" 2>&1; then
		echo "Accepted invalid payload: $1" >&2
		exit 1
	fi
	grep -F "$1" "$work/result" >/dev/null || { cat "$work/result" >&2; exit 1; }
}
module="$lib/fwlive-poll/poll-window.uc"
cp "$module" "$root/extra.uc"
reject 'extra.uc'
rm "$root/extra.uc"
printf '\n' >> "$module"
reject 'payload differs from Git'
rm "$module"
reject 'usr/libexec/fwlive-poll/poll-window.uc'
ln -s "$app/current/poll-window.uc" "$module"
reject 'non-regular module'

mv "$root" "$work/app"
mkdir -p "$lib/fwlive-poll-runtime"
cp "$work/openwrt-feed/fwlive-poll-runtime/files/"*.uc "$lib/fwlive-poll-runtime/"
expect_count 25.12-runtime 14
echo 'PASS: extra, changed, missing and symlinked modules rejected'
