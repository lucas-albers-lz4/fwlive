#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by owner-budget.sh only inside the disposable guest.
# shellcheck shell=sh disable=SC2154
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] && [ "$3" = wan-transitions ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ -s "$native/projected-size.uc" ]
ceiling=$((2 * limit))
enable_logging

# Preserve the v2 marker and the applied mask while varying file size.
# A compact input may still expand beyond the allowance on Disable.
fixture 3 "$((ceiling+1))"
sha256sum "$config" "$marker" "$generation" >"$work/frozen"
measure disable_wan_logging expansion
refusal wan_logging_unavailable
sha256sum -c "$work/frozen"
absent "$intent"

fixture 3 "$ceiling"
# Use actual libuci output, retaining padding across both writes.
sed '1d' "$work/export" >"$config"
[ "$(wc -c <"$config")" = "$ceiling" ]
sha256sum "$config" "$marker" "$generation" >"$work/frozen"
measure logging_status recovery
[ "$(jsonfilter -i "$work/reply" -e '@.wan_log')" = true ]
[ "$(jsonfilter -i "$work/reply" -e '@.blockers[0]')" != wan_enable_size_limit ]
measure enable_wan_logging recovery
refusal wan_logging_unavailable
stage
measure disable_wan_logging combined
refusal wan_logging_unavailable
cmp "$work/staged" /tmp/.uci/firewall
unstage
sha256sum -c "$work/frozen"
absent "$intent"

printf '#!/bin/sh\necho failed >>%s/fault\nexit 1\n' "$work" >"$work/fail"
chmod 700 "$work/fail"
mount --bind "$work/fail" /etc/init.d/firewall
measure disable_wan_logging compensation
umount /etc/init.d/firewall
refusal firewall_reload_failed
[ "$(cat "$work/fault")" = failed ]
wan 3 1
[ "$(wc -c <"$config")" = "$ceiling" ]
cmp "$marker" "$work/v2"
[ -s "$intent" ]
# Interrupt before reload and separately after publishing a rollback.
# The packaged status reader and retry run without the fault injection.
lifecycle="$native/lifecycle.uc"
for phase in disable rollback; do
	if [ "$phase" = disable ]; then
		sed 's/const succeeded = reload() === true;/exit(1); const succeeded = reload() === true;/' "$lifecycle" >"$work/interrupt.uc"
	else
		cp -p "$work/clean" "$config"
		enable_logging
		fixture 3 "$ceiling"
		sed '1d' "$work/export" >"$config"
		sed 's/saveReloadIntent(state, rollback);/saveReloadIntent(state, rollback); exit(1);/' "$lifecycle" >"$work/interrupt.uc"
		mount --bind "$work/fail" /etc/init.d/firewall
	fi
	[ "$(grep -c 'exit(1);' "$work/interrupt.uc")" = 1 ]
	mount --bind "$work/interrupt.uc" "$lifecycle"
	measure disable_wan_logging "interrupted_$phase"
	umount "$lifecycle"
	if [ "$phase" = rollback ]; then umount /etc/init.d/firewall; fi
	[ "$(jsonfilter -i "$work/reply" -e '@.error')" = wan_logging_outcome_unknown ]
	wan 2 1
	[ "$(wc -c <"$config")" = "$ceiling" ]
	sha256sum "$config" "$marker" "$intent" "$generation" >"$work/pending-stop"
	measure logging_status interrupted
	[ "$(jsonfilter -i "$work/reply" -e '@.wan_log')" = false ]
	[ "$(jsonfilter -i "$work/reply" -e '@.blockers[0]')" = wan_disable_unconfirmed ]
	sha256sum -c "$work/pending-stop"
	measure disable_wan_logging retry_stop
	[ "$(jsonfilter -i "$work/reply" -e '@.ok')" = true ]
	[ "$(jsonfilter -i "$work/reply" -e '@.changed')" = false ]
	wan 2 0
	[ "$(wc -c <"$config")" = "$ceiling" ]
	absent "$marker"
	absent "$intent"
	echo "PASS explicit retry after interrupted 512 KiB $phase"
done
measure logging_status recovered
[ "$(jsonfilter -i "$work/reply" -e '@.wan_log')" = false ]
[ "$(jsonfilter -i "$work/reply" -e '@.wan_zone')" = '@zone[1]' ]
[ "$(jsonfilter -i "$work/reply" -e '@.blockers[0]')" = wan_enable_size_limit ]
measure enable_wan_logging recovered
refusal wan_logging_unavailable
echo 'PASS 512 KiB recovery, staged limit, compensation and retry'

# The service fails after an operator import. The new file has the same
# off mask and zone, but normalizing it for rollback exceeds the limit.
fixture 2 "$((ceiling+1))"
cp -p "$config" "$work/import"
cp -p "$work/clean" "$config"
enable_logging
printf '#!/bin/sh\ncp -p %s/import /etc/config/firewall\nexit 1\n' "$work" >"$work/grow"
chmod 700 "$work/grow"
mount --bind "$work/grow" /etc/init.d/firewall
measure disable_wan_logging rollback_growth
umount /etc/init.d/firewall
ucode -S -e '
	import { readfile } from "fs";
	const r = json(readfile(ARGV[0]));
	assert(r.ok === false && r.error === "firewall_reload_failed" &&
	       exists(r, "changed") && r.changed === null);
' "$work/reply"
cmp "$work/import" "$config"
cmp "$work/v2" "$marker"
[ -s "$intent" ]
wan 2 1
measure disable_wan_logging retry_growth
[ "$(jsonfilter -i "$work/reply" -e '@.ok')" = true ]
[ "$(jsonfilter -i "$work/reply" -e '@.changed')" = false ]
cmp "$work/import" "$config"
wan 2 0
absent "$marker"
absent "$intent"
echo 'PASS rollback growth refused and operator import preserved'

cp -p "$work/clean" "$config"
/etc/init.d/firewall reload
restored
enable_logging
fill=$((ceiling - $(wc -c <"$config")))
printf '#%*s\n' "$((fill-1))" '' >>"$config"
[ "$(wc -c <"$config")" = "$((ceiling+1))" ]
sha256sum "$config" "$marker" "$generation" >"$work/frozen"
measure logging_status over
[ "$(jsonfilter -i "$work/reply" -e '@.blockers[0]')" = wan_status_unavailable ]
measure disable_wan_logging over
refusal wan_logging_unavailable
sha256sum -c "$work/frozen"
absent "$intent"
remove_pair
restored
echo 'PASS independent removal after oversized refusal'
cp -p "$work/firewall" "$config"
/etc/init.d/firewall reload
