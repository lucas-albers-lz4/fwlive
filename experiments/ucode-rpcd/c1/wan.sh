#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
# shellcheck disable=SC3040
(set -o pipefail) 2>/dev/null && set -o pipefail
case "${1:-}" in enable|disable) ;; *) exit 1 ;; esac
# shellcheck disable=SC1091
. /usr/libexec/fwlive-logging.sh
# shellcheck disable=SC1091
. /usr/libexec/fwlive-wan-native/toggle.sh
native_wan_toggle "$1"
