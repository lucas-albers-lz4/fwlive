#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Derive the private lab companion from the already checked installed APK.
set -eu
[ "$#" -eq 1 ] && [ "$PWD" = /tmp/fw1504 ] || exit 2
umask 077
awk '
	$0 == "\t\t\t\tbuild_rules_map" {
		print "\t\t\t\t. /tmp/fw1504/dispatch.sh"
		print "\t\t\t\tlab_run_peer rules"
		rules++
		next
	}
	$0 == "\t\t\t\tresolve_addresses \"${3:-}\"" {
		print "\t\t\t\t. /tmp/fw1504/dispatch.sh"
		print "\t\t\t\tlab_run_peer resolve"
		ptr++
		next
	}
	{ print }
	END { if (rules != 1 || ptr != 1) exit 1 }
' "$1" > companion.sh
chmod 700 companion.sh
sh -n companion.sh
