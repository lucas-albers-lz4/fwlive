#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Print the r1504 guest fixture with read-only response capture added.
set -eu
[ "$#" -eq 1 ] || exit 2
awk '
	/^known=/ {
		print "trace() {"
		print "    ucode -S -e '\''import { readfile } from \"fs\"; printf(\"%s %s\\n\", ARGV[0], b64enc(readfile(ARGV[1])));'\'' \"$1\" \"$2\""
		print "}"
		print "trace RPC_JS_B64 /www/luci-static/resources/rpc.js"
		decoder++
	}
	{ print }
	/ >"\$work\/rules"$/ {print "trace RULES_SUCCESS_B64 \"$work/rules\""; ordinary++}
	/ >"\$work\/partial"$/ {print "trace RULES_PARTIAL_B64 \"$work/partial\""; partial++}
	/ >"\$work\/timeout"$/ {print "trace RULES_EXPIRY_B64 \"$work/timeout\""; expiry++}
	END { if (decoder != 1 || ordinary != 1 || partial != 1 || expiry != 1) exit 1 }
' "$1"
