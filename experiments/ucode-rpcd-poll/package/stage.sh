#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run in the pinned SDK container. Copy and modify only a new scratch package.
set -eu
umask 022

[ "$#" -eq 3 ] && [ "$1" = --disposable-qemu ] || {
	printf '%s\n' 'usage: stage.sh --disposable-qemu REPOSITORY NEW_PACKAGE_DIR' >&2
	exit 2
}
repo=$(realpath "$2")
package=$(realpath -m "$3")
[ "$package" != / ] && [ ! -e "$package" ] && [ ! -L "$3" ] || exit 1
case "$package/" in "$repo/"*) exit 1 ;; esac

# shellcheck disable=SC2016 # Match the literal SDK make expression.
grep -Fxq 'VERSION_NUMBER:=$(if $(VERSION_NUMBER),$(VERSION_NUMBER),25.12.5)' include/version.mk
# shellcheck source-path=SCRIPTDIR
. "$repo/experiments/ucode-rpcd-poll/package/sdk-target.sh"
lab_sdk_target "${FWLIVE_LAB_APK_TARGET:-x86-64}"
export STAGING_DIR="$PWD/staging_dir"
lab_sdk_compiler
lab="$repo/experiments/ucode-rpcd-poll"
original="$repo/openwrt-feed/luci-app-fwlive"
work=$(mktemp -d "$(dirname "$package")/.fwlive-package.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
cp -a "$original" "$work/package"
root="$work/package/root"
owner="$root/usr/libexec/fwlive-poll-lab"
install -d -m 0700 "$owner"
install -m 0600 "$lab/guest/admission.sh" "$owner/admission.sh"
install -m 0600 /dev/null "$owner/slot-one"
install -m 0600 /dev/null "$owner/slot-two"

# Leave the release script, status worker and helpers in their original places.
# The staged companion uses their absolute installed paths because it is relocated.
awk '
	/^LIBEXEC_DIR=/ {
		print "LIBEXEC_DIR=/usr/libexec"
		path++
		next
	}
	/^\tLC_ALL=C exec ucode -S "\$status_dir\/fwlive-logging-status-worker\.uc"$/ {
		print "\tLC_ALL=C exec ucode -S /usr/libexec/fwlive-logging-status-worker.uc"
		status++
		next
	}
	$0 == "\t\tubus -t 5 call log read \"{\\\"lines\\\":$3,\\\"stream\\\":false}\"" {
		print "\t\texec /usr/libexec/rpcd/fwlive collector \"$$\" \"$3\""
		read++
		next
	}
	$0 == "\tfetch_firewall_logs \"$_poll_args\"" {
		print "\tif ! command -v flock >/dev/null 2>&1; then"
		print "\t\tprintf '\''%s\\n'\'' '\''{\"log\":[],\"error\":\"poll_admission_unavailable\"}'\''"
		print "\t\treturn 0"
		print "\tfi"
		print "\t. /usr/libexec/fwlive-poll-lab/admission.sh"
		print "\tpoll_admitted_fetch /usr/libexec/fwlive-poll-lab \"$_poll_args\""
		admission++
		next
	}
	{ print }
	END { if (path != 1 || status != 1 || read != 1 || admission != 1) exit 1 }
' "$root/usr/libexec/rpcd/fwlive" >"$owner/fwlive.sh"
chmod 0700 "$owner/fwlive.sh"

# Use the reviewed experiment's guard and controller, substituting paths only.
awk '
	/^#define COMPANION "\/tmp\/fw1502-owner\/fwlive\.sh"$/ {
		print "#define COMPANION \"/usr/libexec/fwlive-poll-lab/fwlive.sh\""
		companion++
		next
	}
	/^#define COLLECTOR "\/tmp\/fw1502\/guarded-reply\.uc"$/ {
		print "#define COLLECTOR \"/usr/libexec/fwlive-poll-lab/guarded-reply.uc\""
		collector++
		next
	}
	{ print }
	END { if (companion != 1 || collector != 1) exit 1 }
' "$lab/owner/guard.c" >"$work/guard.c"
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror "$work/guard.c" -o "$root/usr/libexec/rpcd/fwlive"
chmod 0700 "$root/usr/libexec/rpcd/fwlive"
awk '
	$0 == "const guard = '\''/tmp/fw1502-owner/guard'\'';" {
		print "const guard = '\''/usr/libexec/rpcd/fwlive'\'';"
		guard++
		next
	}
	{ print }
	END { if (guard != 1) exit 1 }
' "$lab/guarded-reply.uc" >"$owner/guarded-reply.uc"
chmod 0600 "$owner/guarded-reply.uc"
install -m 0600 "$lab/reply-budget.uc" "$owner/reply-budget.uc"

# Keep this artifact outside the ordinary release numbering and filename.
awk -v arch="$lab_arch" '
	/^LUCI_PKGARCH:=all$/ { print "LUCI_PKGARCH:=" arch; replaced++; next }
	/^PKG_RELEASE:=2$/ { print "PKG_RELEASE:=1503"; release++; next }
	{ print }
	END { if (replaced != 1 || release != 1) exit 1 }
' "$work/package/Makefile" >"$work/Makefile"
mv "$work/Makefile" "$work/package/Makefile"
sh -n "$owner/fwlive.sh"
mv -T --no-clobber "$work/package" "$package"
[ ! -e "$work/package" ]
