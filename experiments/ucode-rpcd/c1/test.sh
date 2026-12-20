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
run_ucode -S "$here/entry.uc" list > "$tmp/list"
jq -e '. == {rules:{},poll:{addresses:[]},resolve:{addresses:[]},logging_status:{},enable_wan_logging:{},disable_wan_logging:{}}' "$tmp/list"
rc=0
run_ucode -S "$here/entry.uc" call unknown > "$tmp/unknown" || rc=$?
[ "$rc" = 1 ] && grep -Fx '{"error":"Method not found"}' "$tmp/unknown" || exit 1
printf '{' | run_ucode -S "$here/dispatcher.uc" call poll | jq -e '. == {log:[],error:"poll_auth_unavailable"}'
printf '{}' | run_ucode -S "$here/dispatcher.uc" call poll | jq -e '. == {log:[],error:"poll_access_denied"}'

# Exercise the entry without modifying the installed or source tree.
cp "$here/entry.uc" "$tmp/"
for part in dispatcher.uc admission.uc policy.uc; do
	for action in list 'call rules'; do
		rc=0
		# shellcheck disable=SC2086 # Fixed discovery or two literal call arguments.
		run_ucode -S "$tmp/entry.uc" $action > "$tmp/output" || rc=$?
		[ "$rc" = 125 ]
		if [ "$action" = list ]; then
			printf '{}\n' | cmp - "$tmp/output"
		else
			[ ! -s "$tmp/output" ]
		fi
	done
	cp "$here/$part" "$tmp/"
done
run_ucode -S "$tmp/entry.uc" list | cmp - "$tmp/list"
# A syntactically valid module can still fail during initialization.
printf "\ndie('injected initialization failure');\n" >> "$tmp/policy.uc"
rc=0
run_ucode -S "$tmp/entry.uc" list > "$tmp/output" || rc=$?
[ "$rc" = 125 ]
printf '{}\n' | cmp - "$tmp/output"
# Empty or truncated code can return normally without producing a schema.
for code in '' 'return {};' 'return [];'; do
	printf %s "$code" > "$tmp/dispatcher.uc"
	rc=0
	run_ucode -S "$tmp/entry.uc" list > "$tmp/output" || rc=$?
	[ "$rc" = 125 ]
	printf '{}\n' | cmp - "$tmp/output"
done
