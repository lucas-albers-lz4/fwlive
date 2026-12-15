#!/usr/bin/env bash
# From core/fwlive-log.js CLASSIFY_SPEC:
#   - regenerate the shell classifier (true codegen)
#   - regenerate the ucode specification and package fingerprints
#   - re-emit the LuCI wrapper into log.js (gen-luci-wrapper.js gate)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_shell="$(mktemp)"
tmp_awk="$(mktemp)"
tmp_ucode="$(mktemp)"
tmp_fingerprint="$(mktemp)"
tmp_luci="$(mktemp)"
trap 'rm -f "$tmp_shell" "$tmp_awk" "$tmp_ucode" "$tmp_fingerprint" "$tmp_luci"' EXIT
node "$ROOT/scripts/gen-shell-classifier.js" > "$tmp_shell"
node "$ROOT/scripts/gen-shell-classifier.js" --awk > "$tmp_awk"
node "$ROOT/scripts/gen-shell-classifier.js" --ucode-spec > "$tmp_ucode"
node -e 'console.log(require("node:crypto").createHash("sha256").update(require("node:fs").readFileSync(process.argv[1])).digest("hex"))' \
	"$tmp_ucode" > "$tmp_fingerprint"
node "$ROOT/scripts/gen-luci-wrapper.js" > "$tmp_luci"
chmod 0644 "$tmp_shell"
chmod 0644 "$tmp_awk"
chmod 0644 "$tmp_ucode"
chmod 0644 "$tmp_luci"
mv "$tmp_shell" "$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-is-firewall-event.sh"
mv "$tmp_awk" "$ROOT/openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-is-firewall-event.awk"
mv "$tmp_ucode" "$ROOT/openwrt-feed/fwlive-poll-runtime/files/classify-spec.uc"
install -m 0644 "$tmp_fingerprint" "$ROOT/openwrt-feed/luci-app-fwlive/current/poll-native-1"
install -m 0644 "$tmp_fingerprint" "$ROOT/openwrt-feed/fwlive-poll-runtime/files/poll-native-1"
mv "$tmp_luci" "$ROOT/openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js"
echo "Regenerated shell classifier, awk asset and ucode spec. Verified LuCI wrapper."
