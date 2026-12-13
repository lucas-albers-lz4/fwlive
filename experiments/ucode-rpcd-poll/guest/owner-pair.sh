#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Compare both fixed launchers against the same installed package and guest.
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] || exit 1
[ -f "$2" ] && [ -f "$3" ] || exit 1
if cmp -s "$2" "$3"; then
	echo 'The guarded and control launchers must differ' >&2
	exit 1
fi

sh owner-overlay.sh "$1" "$2"
sh owner-overlay.sh "$1" "$3" --expect-unguarded
echo 'PASS matched guarded and control owner-loss checks'
