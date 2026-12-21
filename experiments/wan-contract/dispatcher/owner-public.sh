#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by the disposable 25.12.5 guest fixture.
# shellcheck shell=sh disable=SC2154
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] && [ "$3" = wan-transitions ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
legacy=fwlive-poll-runtime
version=0.1.69-r1
public=/mnt/fixture/public/packages.adb
private=/mnt/fixture/newer/packages.adb
cp public/fwlive-feed.rsa.pub "$work/keys/public.rsa.pub"
pkg verify "$public"
printf 'Installing %s\n' "$app" "$legacy" ucode-mod-resolv | sort > "$work/plan"
transaction -X "$public" -X "$base" add "$app=$version"
registration 1
enable_logging
stage
version=0.1.69-r2
printf '%s\n' "Installing $lib" "Purging $legacy" "Upgrading $app" > "$work/plan"
transaction -X "$private" -X "$base" add "$app=$version"
grep -Fq "Executing $app-$version.post-upgrade" "$work/applied"
grep -Fq "Executing $legacy-1-r7.pre-deinstall" "$work/applied"
if grep -Fq "Executing $app-0.1.69-r1.pre-deinstall" "$work/applied"; then exit 1; fi
{
	cat "$work/initial"
	echo "$app-$version noarch"
	echo "$lib-1-r9 $arch"
	echo "ucode-mod-resolv-2026.07.09~b885dd0f-r5 $arch"
} | sort > "$work/want"
cmp "$work/want" "$work/current"
absent /usr/libexec/fwlive-poll/fwlive-stock.sh
absent /usr/libexec/fwlive-poll/wan.sh
[ -s /usr/libexec/fwlive-wan-native/reload-owner.uc ]
registration 1
enabled
unstage
toggle disable
restored
enable_logging
remove_pair
restored
cp -p "$work/firewall" /etc/config/firewall
/etc/init.d/firewall reload
echo 'PASS public feed upgrade, staged edits, both toggles and uninstall'
