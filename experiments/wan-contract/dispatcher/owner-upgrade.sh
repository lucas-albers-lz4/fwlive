#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by the disposable, offline package test after board and image checks.
# shellcheck shell=sh disable=SC2154
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] && [ "$3" = wan-transitions ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
poll=/usr/libexec/fwlive-poll
native=/usr/libexec/fwlive-wan-native
install_pair older Installing
[ -x "$poll/wan.sh" ]
enable_logging
stage
install_pair newer Upgrading
absent "$poll/wan.sh"
absent "$native/preflight-entry.uc"
absent "$native/preflight.uc"
for module in native-owner reload-admission pending-stop projected-size; do
	[ -s "$native/$module.uc" ]
done
enabled
install_pair newer Reinstalling
enabled
unstage
toggle disable
restored
enable_logging
remove_pair
restored
cp -p "$work/firewall" /etc/config/firewall
/etc/init.d/firewall reload
echo 'PASS owner upgrade, staged changes, reinstall, Disable and removal'
