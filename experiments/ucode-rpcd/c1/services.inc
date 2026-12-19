# Installed C1 only, after registration repair. Keep one rpcd and reader
# session throughout. All faults stay in this disposable networkless guest.
(
set -eu
[ "$#" = 3 ] && [ "$1:$3" = --disposable-qemu:optional ] || exit 2
[ "$(pwd -P)" = /mnt/fixture ] && [ -d "$work" ] && [ -n "$reader" ] || exit 2
daemon=$(pidof rpcd)
for pool in poll peer; do observe start > "$work/original-$pool"; done
idle() {
	[ "$(pidof rpcd)" = "$daemon" ]
	for pool in poll peer; do
		observe start > "$work/idle"
		cmp "$work/original-$pool" "$work/idle"
	done
}
paused=''
mounted=''
same_service() {
	[ "$(readlink "/proc/$pid/exe")" = "$exe" ] &&
		[ "$(awk '{print $22}' "/proc/$pid/stat")" = "$birth" ]
}
wait_service() {
	deadline=$(( $(ticks) + 100 ))
	while :; do
		same_service
		case "$1:$(awk '{print $3}' "/proc/$pid/stat")" in
			pause:T|resume:R|resume:S) return 0 ;;
		esac
		[ "$(ticks)" -lt "$deadline" ]
		ucode -e 'sleep(10)'
	done
}
trap 'if [ -n "$paused" ] && same_service; then kill -CONT "$pid"; fi
	if [ -n "$mounted" ]; then umount "$mounted"; fi' EXIT
pause_service() {
	# pidof also returns the dnsmasq jail supervisor. Never signal it.
	exe=$(readlink -f "$(command -v "$1")")
	pid=''
	for candidate in $(pidof "$1"); do
		if [ "$(readlink "/proc/$candidate/exe")" = "$exe" ]; then
			[ -z "$pid" ]
			pid=$candidate
		fi
	done
	[ -n "$pid" ]
	birth=$(awk '{print $22}' "/proc/$pid/stat")
	[ -n "$birth" ]
	same_service
	kill -STOP "$pid"
	paused=yes
	wait_service pause
}
resume_service() {
	same_service
	[ "$(awk '{print $3}' "/proc/$pid/stat")" = T ]
	kill -CONT "$pid"
	wait_service resume
	paused=''
}

echo 'CHECK partial nft dump with a failed exit'
nft=$(command -v nft)
sha256sum "$nft" > "$work/nft-before"
{
	printf '#!/bin/sh\nset -eu\nwork=%s\n' "$work"
	cat <<'NFT'
[ "$#" = 2 ] && [ "$1" = list ] && [ "$2" = ruleset ] || exit 2
echo called >> "$work/nft-calls"
echo 'log prefix "C1PARTIAL: " comment "!fw4: C1PARTIAL"'
exit 1
NFT
} > "$work/nft-failure"
chmod 0700 "$work/nft-failure"
mount --bind "$work/nft-failure" "$nft"
mounted=$nft
request "$reader" fwlive rules '{}'
[ "$(cat "$work/nft-calls")" = called ]
ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result, b=r[1];
	assert(r[0] === 0 && b.backend === "unknown" && b.error === "no_backend");
	assert(b.rules["Allow-Ping"] === "Allow-Ping");
	assert(!exists(b.rules, "C1PARTIAL") && !exists(b.rules, "c1partial"));' < "$work/reply"
umount "$nft"
mounted=''
sha256sum -c "$work/nft-before"
request "$reader" fwlive rules '{}'
ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result;
	assert(r[0] === 0 && r[1].backend === "nft" && !r[1].error);' < "$work/reply"
idle
echo 'PASS failed nft dump rejected, UCI labels retained and nft restored'

echo 'CHECK paused loopback DNS'
ptr_ok
pause_service dnsmasq
request "$reader" fwlive resolve '{"addresses":["127.0.0.1"]}'
ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result, b=r[1];
	assert(r[0] === 0 && !b.error && !b.disabled && !b.truncated);
	assert(length(b.names) === 1 && b.names["127.0.0.1"] === "");' < "$work/reply"
resume_service
ptr_ok
idle
echo 'PASS unanswered PTR returned an empty name and recovered'

echo 'CHECK delayed logd read generates hot feedback'
pause_service logd
start_call "$reader" poll slow
sleep 2
kill -0 "$client"
resume_service
wait "$client"
check_body http poll < "$work/slow.out"
ucode -S -e 'import {stdin} from "fs"; const s=json(stdin);
	assert(s.bucket === "hot" && s.shed === 1 && s.limit === 50);' < "$state"
sha256sum "$state" > "$work/after-slow"
request "$reader" fwlive resolve '{"addresses":["127.0.0.1"]}'
ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result;
	assert(r[0] === 0 && r[1].disabled === "load" && !r[1].error &&
		type(r[1].names) === "object" && !length(r[1].names));' < "$work/reply"
idle
echo 'PASS slow logd caused load shedding without synthetic feedback'

echo 'CHECK logd source timeout preserves hot feedback'
pause_service logd
request "$reader" fwlive poll '{"addresses":["2000"]}'
ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result, b=r[1];
	assert(r[0] === 0 && b.error === "log_read_failed" && type(b.log) === "array" && !length(b.log));
	assert(b.adaptive === 1 && b.shed.level === "hot" && b.shed.limit === 50);
	assert(b.messages_received === 0 && b.truncated === 0 && !exists(b, "effective_limit"));' < "$work/reply"
sha256sum -c "$work/after-slow"
idle
resume_service
echo 'PASS failed read kept hot feedback and released both slots'

logger -t fw4 'C1RECOVER: DROP IN=wan OUT= SRC=192.0.2.10 DST=198.51.100.10 PROTO=TCP SPT=12345 DPT=443 LEN=52'
sleep 1
for phase in shed probe expanded; do
	request "$reader" fwlive poll '{"addresses":["2000"]}'
	ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result, b=r[1];
		assert(r[0] === 0 && !b.error && b.adaptive === 1);
		assert(length(filter(b.log, (row) => index(row.msg, "C1RECOVER: DROP IN=wan") >= 0)));
		if (ARGV[0] === "shed")
			assert(b.shed.level === "hot" && b.shed.limit === 50 && b.effective_limit === 50);
		else
			assert(!exists(b, "shed") && (ARGV[0] === "probe" ? b.effective_limit === 50 : b.effective_limit > 50));' "$phase" < "$work/reply"
done
ptr_ok
idle
echo 'PASS logd recovery cleared shedding, raised the cap and restored PTR on the original session'
)
