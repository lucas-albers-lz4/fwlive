#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Local authorized session; disposable 25.12.5 Q35 guest only.
set -eu
[ "$#" = 1 ] && [ "$1" = --disposable-qemu ] || exit 2
[ "$(id -u)" = 0 ] && [ "$PWD" = /tmp/fw1502 ] || exit 2
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release || exit 2
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ] || exit 1
for f in /var/run/fwlive-state.json /var/run/fwlive-state.json.lock; do [ ! -e "$f" ] && [ ! -L "$f" ] || exit 1; done
sid=$(ubus call session create '{"timeout":90}' | jsonfilter -e '@.ubus_rpc_session')
case "$sid" in ''|*[!0-9a-f]*) exit 1;; esac
[ "${#sid}" = 32 ]
ubus call session grant "{\"ubus_rpc_session\":\"$sid\",\"scope\":\"ubus\",\"objects\":[[\"fwlive\",\"poll\"],[\"log\",\"read\"]]}" >/dev/null
pid=$(pidof logd)
start=$(awk '{print $22}' "/proc/$pid/stat")
[ -n "$start" ] && awk '$2 == "(logd)" { ok=1 } END { exit !ok }' "/proc/$pid/stat"
child=''
cleanup() {
 result=$?
 trap - EXIT
 if [ "$(pidof logd)" = "$pid" ] && [ "$(awk '{print $22}' "/proc/$pid/stat" 2>/dev/null || :)" = "$start" ]; then kill -CONT "$pid" 2>/dev/null || :; fi
 if [ -n "$child" ]; then wait "$child" 2>/dev/null || :; fi
 ubus call session destroy "{\"ubus_rpc_session\":\"$sid\"}" >/dev/null 2>&1 || :
 rm -f /var/run/fwlive-state.json /var/run/fwlive-state.json.lock
 exit "$result"
}
trap cleanup EXIT
kill -STOP "$pid"
ubus -t 8 call fwlive poll "{\"ubus_rpc_session\":\"$sid\",\"addresses\":[\"50\"]}" > /tmp/fw1502/native-pin.reply &
child=$!
found=0
# shellcheck disable=SC2034 # Bounded sampling attempts.
for attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
 for proc in /proc/[0-9]*; do
  [ "$(readlink "$proc/exe" 2>/dev/null || :)" = /usr/bin/ucode ] || continue
  if tr '\000' '\n' <"$proc/cmdline" 2>/dev/null | grep -Fxq /usr/libexec/fwlive-poll-runtime/guarded-reply.uc; then found=1; break; fi
 done
 [ "$found" = 0 ] || break
 ucode -e 'sleep(50)'
done
[ "$found" = 1 ] || exit 1
kill -CONT "$pid"
wait "$child"
child=''
ucode -S -e 'import { stdin } from "fs"; let r=json(stdin); assert(type(r?.log) == "array" && !r.error);' </tmp/fw1502/native-pin.reply
echo 'PASS authorized Poll observed installed guarded collector and recovered'
