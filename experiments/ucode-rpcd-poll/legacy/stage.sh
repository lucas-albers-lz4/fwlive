#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Prepare a private copy of the previously hash-checked installed inputs.
set -eu
[ "$#" -eq 1 ] && [ "$PWD" = /tmp/fw1502 ] || exit 2
owner=/tmp/fw1502-legacy-owner
[ -d "$owner" ] && [ ! -L "$owner" ] && [ -f "$1" ] && [ ! -L "$1" ] || exit 1
cp "$1" "$owner/guard"
chmod 700 "$owner/guard"
cp reply-budget.uc "$owner/reply-budget.uc"
awk '
	/^LIBEXEC_DIR=/ { print "LIBEXEC_DIR=/usr/libexec"; path++; next }
	$0 == "\t\tprintf '\''%s'\'' \"$2\" | ucode -S \"$LIBEXEC_DIR/fwlive-poll-legacy.uc\" read \"$LEGACY_POLL_SERIES\" \"$3\"" {
		print "\t\texec /tmp/fw1502-legacy-owner/guard collector \"$$\" \"$3\" <<FWLIVE_LEGACY_SOURCE"
		print "$2"
		print "FWLIVE_LEGACY_SOURCE"
		reader++
		next
	}
	{ print }
	END { if (path != 1 || reader != 1) exit 1 }
' /usr/libexec/rpcd/fwlive >"$owner/fwlive.sh"
chmod 700 "$owner/fwlive.sh"
sh -n "$owner/fwlive.sh"

awk '
	NR == FNR { reader = reader $0 "\n"; next }
	/^import .* from "uci";$/ {
		print
		print "import { readlink } from \"fs\";"
		print "import { captureReply, publishReply } from \"./reply-budget.uc\";"
		imports++
		next
	}
	/^function readAuthorized\(series, lines, source\) \{$/ {
		printf "%s", reader
		replace++
		skip=1
		next
	}
	skip && /^}$/ { skip=0; end++; next }
	!skip { print }
	END { if (!reader || imports != 1 || replace != 1 || end != 1 || skip) exit 1 }
' read-authorized.uc /usr/libexec/fwlive-poll-legacy.uc >"$owner/guarded-legacy.uc"
