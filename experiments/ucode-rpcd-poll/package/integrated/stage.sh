#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Enhance the private r1503 copy inside the pinned SDK only.
set -eu
umask 022
[ "$#" -eq 3 ] && [ "$1" = --disposable-qemu ] || exit 2
repo=$(realpath "$2")
package=$(realpath "$3")
[ "$package" = "$PWD/package/luci-app-fwlive" ] || exit 1
# shellcheck source-path=SCRIPTDIR/..
. "$repo/experiments/ucode-rpcd-poll/package/sdk-target.sh"
lab_sdk_target "${FWLIVE_LAB_APK_TARGET:-x86-64}"
grep -Fxq 'PKG_RELEASE:=1503' "$package/Makefile"
grep -Fxq "LUCI_PKGARCH:=$lab_arch" "$package/Makefile"
export STAGING_DIR="$PWD/staging_dir"
lab_sdk_compiler
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
trap 'exit 1' HUP INT TERM
lab="$repo/experiments/ucode-rpcd-poll"
source="$repo/experiments/ucode-rpcd"
pidns="$repo/experiments/ucode-rpcd-pidns"
installed=/usr/libexec/fwlive-poll-lab
owner="$package/root$installed"
peers="$owner/peers"
install -d -m 0700 "$peers" "$peers/failure-bin"
install -m 0600 /dev/null "$peers/slot-one"
install -m 0600 /dev/null "$peers/slot-two"
install -m 0600 "$lab/package/integrated/dispatch.sh" "$peers/dispatch.sh"
install -m 0700 "$source/rules.uc" "$peers/rules.uc"
install -m 0600 "$source/resolve-stdin.uc" "$source/resolve.uc" "$peers/"
awk -v path="$installed/peers" '
	/^cd \/tmp\/fw1504$/ { print "cd " path; rewritten++; next }
	{ print }
	END { if (rewritten != 1) exit 1 }
' "$source/guest-resolve/worker" >"$peers/worker"
chmod 0700 "$peers/worker"
printf '%s\n' '#!/bin/sh' 'exit 1' >"$peers/failure-bin/nft"
chmod 0700 "$peers/failure-bin/nft"
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror -DDEADLINE_MS=5000 -DMAX_BYTES=65536 \
	"-DNFT_PATH=\"$installed/peers/rules.uc\"" "$pidns/read-nft.c" -o "$peers/reader-rules"
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror -DDEADLINE_MS=3000 -DMAX_BYTES=16384 \
	"-DNFT_PATH=\"$installed/peers/worker\"" "$pidns/read-nft.c" -o "$peers/reader-resolve"
chmod 0700 "$peers/reader-rules" "$peers/reader-resolve"

# The original executable still owns all six methods. Arm its direct owner
# on the two installed peer methods as well as the existing guarded poll.
awk '
	/^#define COMPANION "\/tmp\/fw1502-owner\/fwlive\.sh"$/ {
		print "#define COMPANION \"/usr/libexec/fwlive-poll-lab/fwlive.sh\""; companion++; next
	}
	/^#define COLLECTOR "\/tmp\/fw1502\/guarded-reply\.uc"$/ {
		print "#define COLLECTOR \"/usr/libexec/fwlive-poll-lab/guarded-reply.uc\""; collector++; next
	}
	$0 == "\t\tif (argc == 3 && !strcmp(argv[2], \"poll\") && !guard_parent(parent))" {
		print "\t\tif (argc == 3 && (!strcmp(argv[2], \"poll\") ||"
		print "\t\t    !strcmp(argv[2], \"rules\") || !strcmp(argv[2], \"resolve\")) && !guard_parent(parent))"
		peers++; next
	}
	{ print }
	END { if (companion != 1 || collector != 1 || peers != 1) exit 1 }
' "$lab/owner/guard.c" >"$work/guard.c"
"$cc" -std=c11 -Os -s -Wall -Wextra -Werror "$work/guard.c" -o "$package/root/usr/libexec/rpcd/fwlive"
chmod 0700 "$package/root/usr/libexec/rpcd/fwlive"
awk '
	$0 == "\t\t\t\tbuild_rules_map" {
		print "\t\t\t\t. /usr/libexec/fwlive-poll-lab/peers/dispatch.sh"
		print "\t\t\t\tlab_run_peer rules"; rules++; next
	}
	$0 == "\t\t\t\tresolve_addresses \"${3:-}\"" {
		print "\t\t\t\t. /usr/libexec/fwlive-poll-lab/peers/dispatch.sh"
		print "\t\t\t\tlab_run_peer resolve"; ptr++; next
	}
	{ print }
	END { if (rules != 1 || ptr != 1) exit 1 }
' "$owner/fwlive.sh" >"$work/companion.sh"
sh -n "$work/companion.sh"
install -m 0700 "$work/companion.sh" "$owner/fwlive.sh"

# Use the separately verified, Rules-only Luci option in this package copy.
view="$package/htdocs/luci-static/resources/view/status/fwlive.js"
awk '
	/^const callFwliveRules = rpc.declare\(\{$/ { rules++; in_rules=1; print; next }
	in_rules && $0 == "\tmethod: '\''rules'\''" {
		print $0 ","; print "\treject: true"; replaced++; next
	}
	/^\}\);$/ { in_rules=0 }
	{ print }
	END { if (rules != 1 || replaced != 1) exit 1 }
' "$view" >"$work/fwlive.js"
install -m 0644 "$work/fwlive.js" "$view"
sed -i 's/^PKG_RELEASE:=1503$/PKG_RELEASE:=1504/' "$package/Makefile"
