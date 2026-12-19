#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
here=$(CDPATH='' cd "$(dirname "$0")" && pwd)
# ucode can resolve relative search paths from the importing module.
case "${UCODE_MODULE_DIR:-}" in
	''|/*) ;;
	*) UCODE_MODULE_DIR="$PWD/$UCODE_MODULE_DIR" ;;
esac
run_ucode() {
	if [ -n "${UCODE_MODULE_DIR:-}" ]; then
		set -- -L "$UCODE_MODULE_DIR" "$@"
	fi
	"${UCODE_BIN:-ucode}" "$@"
}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '%064d\n' 1 > "$tmp/a"
cp "$tmp/a" "$tmp/b"
ln -s a "$tmp/link"
printf '%064d\n' 2 > "$tmp/c"
run_ucode -S "$here/test-policy.uc" "$here/../../../openwrt-feed/luci-app-fwlive/current/poll-window.uc" "$tmp/a" "$tmp/b" "$tmp/link" "$tmp/c" "$tmp/missing"
run_ucode -S "$here/dispatcher.uc" list > "$tmp/list"
jq -e '. == {rules:{},poll:{addresses:[]},resolve:{addresses:[]},logging_status:{},enable_wan_logging:{},disable_wan_logging:{}}' "$tmp/list"
rc=0
run_ucode -S "$here/dispatcher.uc" call unknown > "$tmp/unknown" || rc=$?
[ "$rc" = 1 ] && grep -Fx '{"error":"Method not found"}' "$tmp/unknown" || exit 1
printf '{' | run_ucode -S "$here/dispatcher.uc" call poll | jq -e '. == {log:[],error:"poll_auth_unavailable"}'
printf '{}' | run_ucode -S "$here/dispatcher.uc" call poll | jq -e '. == {log:[],error:"poll_access_denied"}'
