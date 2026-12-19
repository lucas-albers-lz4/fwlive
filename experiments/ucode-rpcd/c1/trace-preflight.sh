#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Inspect tracing interfaces in a pinned, disposable stock guest.
set -eu
[ "$#" -eq 3 ] && [ "$1:$2:$3" = --disposable-qemu:x86_64:short-512 ] || exit 2
[ "$(id -u)" = 0 ] && [ "$(pwd -P)" = /mnt/fixture ] || exit 2
[ "$(uname -m)" = x86_64 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do [ ! -e "$interface/device" ]; done
sha256sum -c SHA256SUMS

uname -sr
for fs in tracefs debugfs; do
	if grep -q "[[:space:]]$fs\$" /proc/filesystems; then
		echo "filesystem $fs: registered"
	else
		echo "filesystem $fs: absent"
	fi
done
for path in /proc/config.gz /proc/sys/kernel/perf_event_paranoid; do
	if [ -r "$path" ]; then echo "$path: readable"; else echo "$path: absent"; fi
done
for tool in perf trace-cmd; do
	command -v "$tool" || echo "$tool: absent"
done

inspect_trace() {
	for path in events/sched/sched_process_fork/id events/sched/sched_process_exec/id \
		events/sched/sched_process_exit/id per_cpu/cpu0/stats per_cpu/cpu1/stats; do
		if [ -r "$1/$path" ]; then state=readable; else state=absent; fi
		echo "$2 $path: $state"
	done
}

umask 077
probe=$(mktemp -d /tmp/fwlive-trace.XXXXXX)
if mount -t tracefs -o ro tracefs "$probe"; then
	inspect_trace "$probe" tracefs
	umount "$probe"
else
	echo 'tracefs mount: unavailable'
fi
if mount -t debugfs -o ro debugfs "$probe"; then
	inspect_trace "$probe/tracing" debugfs
	umount "$probe"
else
	echo 'debugfs mount: unavailable'
fi
rmdir "$probe"
echo 'END trace interface preflight'
