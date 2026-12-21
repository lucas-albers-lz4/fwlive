#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Sourced only after test-owner-guest.py verifies the disposable guest.
# shellcheck shell=sh disable=SC2154
set -eu
[ "$#" = 3 ] && [ "$1" = --disposable-qemu ] && [ "$3" = wan-transitions ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] || exit 2
install_pair newer Installing
[ -s /usr/libexec/fwlive-wan-native/reload-admission.uc ]
ucode -S ./test-observe-intent.uc
mkdir /tmp/order
cp -p /usr/sbin/nft /tmp/order/nft
cat >/tmp/order/delay <<'WRAP'
#!/bin/sh
if [ "$1" = /etc/init.d/firewall ] && [ "$2" = reload ]; then
	for slot in first second; do
		mkdir "/tmp/order/$slot" 2>/dev/null || continue
		echo $$ >"/tmp/order/$slot/pid"
		for _ in $(seq 1 120); do [ ! -f "/tmp/order/$slot/go" ] || break; sleep 1; done
		[ -f "/tmp/order/$slot/go" ] || exit 51
		break
	done
fi
WRAP
cat /etc/rc.common >>/tmp/order/delay
cat >/tmp/order/capture <<'WRAP'
#!/bin/sh
set -eu
if [ "$1" != -f ]; then exec /tmp/order/nft "$@"; fi
file=/tmp/order/latest
[ ! -f /tmp/order/second/go ] || file=/tmp/order/second/input
[ ! -f /tmp/order/first/go ] || file=/tmp/order/first/input
cat > "$file"
if [ -e /tmp/order/control ]; then
	touch /tmp/order/rendered
	for _ in $(seq 1 60); do [ ! -e /tmp/order/apply ] || break; sleep 1; done
	[ -e /tmp/order/apply ] || exit 52
fi
exec /tmp/order/nft "$@" <"$file"
WRAP
chmod 700 /tmp/order/delay /tmp/order/capture

interrupt_owner() {
	ubus -t 55 call fwlive "${action}_wan_logging" >"$work/result" &
	caller=$!
	for _ in $(seq 1 20); do [ ! -s "/tmp/order/$1/pid" ] || break; sleep 1; done
	node=$(cat "/tmp/order/$1/pid")
	while [ "$node" -gt 1 ]; do
		command=$(tr '\000' ' ' <"/proc/$node/cmdline")
		if [ "$command" = "/usr/bin/ucode -S /usr/libexec/fwlive-wan-native/reload-owner.uc $action " ]; then break; fi
		node=$(awk '/^PPid:/ {print $2}' "/proc/$node/status")
	done
	[ "$node" -gt 1 ]
	flock -n /var/run/fw4.lock true
	sha256sum /etc/config/firewall "$marker" "$intent" "$generation" >"$work/prekill"
	ucode -S ./guest-observe.uc "$action"
	kill -KILL "$node"
	wait "$caller"
	[ "$(jsonfilter -i "$work/result" -e '@.error')" = wan_logging_outcome_unknown ]
	ucode -S ./guest-observe.uc "$action"
	sha256sum -c "$work/prekill"
	[ -s "$intent" ]
	cmp "$marker" "$work/v2"
}

drain_reload() {
	delayed=$(cat "/tmp/order/$1/pid")
	kill -0 "$delayed"
	touch "/tmp/order/$1/go"
	for _ in $(seq 1 20); do kill -0 "$delayed" 2>/dev/null || break; sleep 1; done
	[ ! -d "/proc/$delayed" ]
	[ -s "/tmp/order/$1/input" ]
	sha256sum -c "$work/check"
	absent "$intent"
}

for action in enable disable; do
	if [ "$action" = disable ]; then enable_logging; opposite=enable; else restored; opposite=disable; fi
	mount --bind /tmp/order/delay /etc/rc.common
	mount --bind /tmp/order/capture /usr/sbin/nft
	if [ "${reorder_recovery:-0}" = 1 ] && [ "$action" = disable ]; then
		# Padding is discarded by the first commit. The interrupted
		# reload therefore leaves an in-budget file for the next owner.
		fill=$((524288 - $(wc -c </etc/config/firewall)))
		printf '#%*s\n' "$((fill-2))" '' >>/etc/config/firewall
		[ "$(wc -c </etc/config/firewall)" = 524288 ]
	fi
	interrupt_owner first
	if [ "${reorder_recovery:-0}" = 1 ] && [ "$action" = disable ]; then
		[ "$(wc -c </etc/config/firewall)" -lt 262144 ]
		echo 'PASS interrupted Disable committed from 512 KiB'
	fi
	original=$(cat "$generation")
	interrupt_owner second
	[ "$(cat "$generation")" = "$((original+1))" ]
	sha256sum /etc/config/firewall "$marker" "$intent" "$generation" >"$work/frozen"
	stage
	ubus call fwlive "${opposite}_wan_logging" >"$work/refused"
	[ "$(jsonfilter -i "$work/refused" -e '@.error')" = firewall_changes_pending ]
	cmp "$work/staged" /tmp/.uci/firewall
	sha256sum -c "$work/frozen"
	unstage
	toggle "$opposite"
	[ "$(cat "$generation")" = "$((original+2))" ]
	absent "$intent"
	ucode -S ./guest-observe.uc absent
	[ -s /tmp/order/latest ]
	sha256sum /etc/config/firewall "$generation" >"$work/check"
	stage
	drain_reload second
	cmp /tmp/order/latest /tmp/order/second/input
	if [ "$opposite" = enable ]; then wan 3 1; else wan 2 0; fi
	unstage
	# A later committed operator edit must govern the oldest reload.
	cp -p /etc/config/firewall "$work/newest"
	if [ "$opposite" = enable ]; then mask=2; else mask=3; fi
	# The mask alone repeats the first request. A new, visible rule
	# distinguishes a fresh render from replay of that earlier snapshot.
	operator_rule=fw1726_operator
	if uci -q get "firewall.$operator_rule" >/dev/null; then exit 1; fi
	nft list chain inet fw4 input_wan >"$work/prior"
	if grep -Fq 'fw1726-operator' "$work/prior"; then exit 1; fi
	uci set "firewall.$operator_rule=rule"
	uci set "firewall.$operator_rule.name=fw1726-operator"
	uci set "firewall.$operator_rule.src=wan"
	uci set "firewall.$operator_rule.proto=tcp"
	uci set "firewall.$operator_rule.dest_port=45672"
	uci set "firewall.$operator_rule.target=DROP"
	uci set "$zone.log=$mask"
	uci commit firewall
	sha256sum /etc/config/firewall "$generation" >"$work/check"
	drain_reload first
	grep -Fq 'fw1726-operator' /tmp/order/first/input
	nft list chain inet fw4 input_wan >"$work/applied-rules"
	grep -Fq 'fw1726-operator' "$work/applied-rules"
	wan "$mask" "$((mask & 1))"
	if [ "$opposite" = enable ]; then cmp "$marker" "$work/v2"; else absent "$marker"; fi
	umount /usr/sbin/nft
	umount /etc/rc.common
	cp -p "$work/newest" /etc/config/firewall
	/etc/init.d/firewall reload
	if [ "$opposite" = enable ]; then toggle disable; fi
	restored
	mv /tmp/order/first "$work/$action-first"
	mv /tmp/order/second "$work/$action-second"
	rm /tmp/order/latest
	echo "PASS two interrupted $action owners, $opposite, staged and committed edits"
done
remove_pair
restored
# Stock control after package removal. A commit after rendering cannot
# change the bytes already handed to nft. An explicit reload reconciles.
touch /tmp/order/control
mount --bind /tmp/order/capture /usr/sbin/nft
/etc/init.d/firewall reload &
reload_pid=$!
for _ in $(seq 1 20); do [ ! -e /tmp/order/rendered ] || break; sleep 1; done
[ -e /tmp/order/rendered ]
[ -s /tmp/order/latest ]
uci set "$zone.log=3"
uci commit firewall
touch /tmp/order/apply
wait "$reload_pid"
umount /usr/sbin/nft
wan 3 0
/etc/init.d/firewall reload
wan 3 1
echo "PASS stock commit after rendering, explicit reload reconciled"
cp -p "$work/firewall" /etc/config/firewall
/etc/init.d/firewall reload
