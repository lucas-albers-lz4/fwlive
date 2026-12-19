#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
cd "$(dirname "$0")"
uc=${UCODE_BIN:-ucode}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '%064d\n' 1 > "$tmp/a"
cp "$tmp/a" "$tmp/b"
ln -s a "$tmp/link"
printf '%064d\n' 2 > "$tmp/c"
"$uc" -S test-policy.uc ../../../openwrt-feed/luci-app-fwlive/current/poll-window.uc "$tmp/a" "$tmp/b" "$tmp/link" "$tmp/c" "$tmp/missing"
"$uc" -S dispatcher.uc list > "$tmp/list"
jq -e '. == {rules:{},poll:{addresses:[]},resolve:{addresses:[]},logging_status:{},enable_wan_logging:{},disable_wan_logging:{}}' "$tmp/list"
rc=0
"$uc" -S dispatcher.uc call unknown > "$tmp/unknown" || rc=$?
[ "$rc" = 1 ] && grep -Fx '{"error":"Method not found"}' "$tmp/unknown" || exit 1
printf '{' | "$uc" -S dispatcher.uc call poll | jq -e '. == {log:[],error:"poll_auth_unavailable"}'
printf '{}' | "$uc" -S dispatcher.uc call poll | jq -e '. == {log:[],error:"poll_access_denied"}'
