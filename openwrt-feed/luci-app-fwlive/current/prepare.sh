#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
root=$1
src="$root/usr/libexec/rpcd/fwlive"
mkdir -p "$root/usr/libexec/fwlive-poll"
# Keep a stock shell path for architectures without the optional runtime.
awk '
 /^LIBEXEC_DIR=/ { print "LIBEXEC_DIR=/usr/libexec"; path++; next }
 /^\tLC_ALL=C exec ucode -S "\$status_dir\/fwlive-logging-status-worker\.uc"$/ {
  print "\tLC_ALL=C exec ucode -S /usr/libexec/fwlive-logging-status-worker.uc"; status++; next
 }
 { print }
 END { if (path != 1 || status != 1) exit 1 }
' "$src" >"$root/usr/libexec/fwlive-poll/fwlive-stock.sh"
chmod 0700 "$root/usr/libexec/fwlive-poll/fwlive-stock.sh"
sh -n "$root/usr/libexec/fwlive-poll/fwlive-stock.sh"
awk '
 /^LIBEXEC_DIR=/ { print "LIBEXEC_DIR=/usr/libexec"; path++; next }
 /^\tLC_ALL=C exec ucode -S "\$status_dir\/fwlive-logging-status-worker\.uc"$/ {
  print "\tLC_ALL=C exec ucode -S /usr/libexec/fwlive-logging-status-worker.uc"; status++; next
 }
 $0 == "\t\tubus -t 5 call log read \"{\\\"lines\\\":$3,\\\"stream\\\":false}\"" {
  print "\t\texec /usr/libexec/fwlive-poll-runtime/guard collector \"$$\" \"$3\""; read++; next
 }
 $0 == "\tfetch_firewall_logs \"$_poll_args\"" {
  print "\tif ! command -v flock >/dev/null 2>&1; then"
  print "\t\tprintf '\''%s\\n'\'' '\''{\"log\":[],\"error\":\"poll_admission_unavailable\"}'\''"
  print "\t\treturn 0"
  print "\tfi"
  print "\t. /usr/libexec/fwlive-poll-runtime/admission.sh"
  print "\tpoll_admitted_fetch /usr/libexec/fwlive-poll-runtime \"$_poll_args\""
  admission++; next
 }
 { print }
 END { if (path != 1 || status != 1 || read != 1 || admission != 1) exit 1 }
' "$src" >"$root/usr/libexec/fwlive-poll/fwlive.sh"
chmod 0700 "$root/usr/libexec/fwlive-poll/fwlive.sh"
sh -n "$root/usr/libexec/fwlive-poll/fwlive.sh"
install -m 0700 ./current/fwlive-entry "$src"
