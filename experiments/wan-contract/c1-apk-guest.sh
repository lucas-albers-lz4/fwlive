#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Only run by c1-apk.py on a fresh networkless guest. Hooks run as root.
set -eu
[ "$#" = 3 ]
[ "$1" = --disposable-qemu ]
[ "$3" = wan-transitions ]
[ "$(id -u)" = 0 ]
[ "$(pwd -P)" = /mnt/fixture ]
arch=$2
case "$arch:$(uname -m):$(cat /tmp/sysinfo/board_name)" in
	x86_64:x86_64:qemu-standard-pc-q35-ich9-2009|aarch64_generic:aarch64:qemu-qemu-virtual-machine) ;;
	*) exit 2 ;;
esac
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
awk '$5 == "/mnt/fixture" && $6 ~ /(^|,)ro(,|$)/ { n++ } END { exit n != 1 }' /proc/self/mountinfo
for interface in /sys/class/net/*; do [ ! -e "$interface/device" ]; done
sha256sum -c SHA256SUMS
umask 077
work=$(mktemp -d /tmp/fwlive-wan.XXXXXX)
app=luci-app-fwlive
lib=luci-lib-fwlive
base=/mnt/fixture/base/packages.adb
zone='firewall.@zone[1]'
marker=/etc/fwlive/wan-log-baseline-v2
generation=/var/run/fwlive/wan-log-generation
intent=/var/run/fwlive/wan-log-reload-intent

pkg() { apk --no-progress --no-network --repositories-file /dev/null --keys-dir "$work/keys" "$@"; }
mkdir "$work/keys"
cp -a /etc/apk/keys/. "$work/keys/"
pkg verify "$base"
for feed in older newer; do
	if pkg verify "$feed/packages.adb" > "$work/refused" 2>&1; then exit 1; fi
	grep -F 'UNTRUSTED signature' "$work/refused"
	cp "$feed/fwlive-feed.rsa.pub" "$work/keys/$feed.rsa.pub"
	pkg verify "$feed/packages.adb"
done

inventory() {
	pkg list --installed > "$work/list"
	awk '{print $1, $2}' "$work/list" | sort > "$work/current"
}
registration() {
	/etc/init.d/rpcd restart
	for _ in $(seq 1 15); do
		if ubus list > "$work/objects" && grep -qx session "$work/objects" &&
			[ "$(grep -cx fwlive "$work/objects" || true)" = "$1" ]; then return; fi
		sleep 1
	done
	exit 1
}
# Check the complete simulated AND applied plans, including implicit removals.
check_plan() {
	awk '/^\([0-9]+\/[0-9]+\)/ { print $2, $3 }' "$1" | sort > "$work/actions"
	cmp "$work/plan" "$work/actions" || { cat "$1" >&2; exit 1; }
}
transaction() {
	pkg --simulate "$@" > "$work/simulated" 2>&1 || { cat "$work/simulated" >&2; exit 1; }
	check_plan "$work/simulated"
	pkg "$@" > "$work/applied" 2>&1 || { cat "$work/applied" >&2; exit 1; }
	cat "$work/applied"
	check_plan "$work/applied"
	inventory
}
install_pair() {
	echo "$1 $2"
	case "$1" in
		older) version=0.1.67-r1; revision=1-r6 ;;
		newer) version=0.1.68-r1; revision=1-r7 ;;
		*) exit 2 ;;
	esac
	index="/mnt/fixture/$1/packages.adb"
	hook=post-upgrade
	case "$2" in
		Installing)
			hook=post-install
			printf 'Installing %s\n' "$app" "$lib" ucode-mod-resolv > "$work/plan"
			;;
		Reinstalling) echo "Reinstalling $app" > "$work/plan" ;;
		Upgrading|Downgrading) printf "$2 %s\n" "$app" "$lib" > "$work/plan" ;;
		*) exit 2 ;;
	esac
	if [ "$2" = Reinstalling ]; then
		transaction -X "$index" -X "$base" add --force-reinstall "$app=$version"
	else
		transaction -X "$index" -X "$base" add "$app=$version" "$lib=$revision"
	fi
	grep -Fq "Executing $app-$version.$hook" "$work/applied"
	if grep -Fq '.pre-deinstall' "$work/applied"; then exit 1; fi
	{
		cat "$work/initial"
		echo "$app-$version noarch"
		echo "$lib-$revision $arch"
		echo "ucode-mod-resolv-2026.07.09~b885dd0f-r5 $arch"
	} | sort > "$work/want"
	cmp "$work/want" "$work/current"
	[ -r /usr/libexec/fwlive-wan-native/toggle.sh ]
	[ -s /usr/libexec/fwlive-wan-native/installed-entry.uc ]
	{ cat "$work/world"; echo "$app=$version"; echo "$lib=$revision"; } | sort > "$work/requested"
	sort /etc/apk/world > "$work/actual"
	cmp "$work/requested" "$work/actual"
	registration 1
}
absent() {
	[ ! -e "$1" ]
	[ ! -L "$1" ]
}
round=0
remove_pair() {
	round=$((round + 1))
	logger -t fwlive-test "removal $round"
	printf 'Purging %s\n' "$app" "$lib" ucode-mod-resolv > "$work/plan"
	transaction del "$app" "$lib"
	grep -Fq "Executing $app-$version.pre-deinstall" "$work/applied"
	cmp "$work/initial" "$work/current"
	sha256sum -c "$work/stock"
	for path in /usr/libexec/fwlive* /usr/libexec/rpcd/fwlive /usr/share/rpcd/acl.d/luci-app-fwlive.json; do
		absent "$path"
	done
	registration 0
	logread -e fwlive > "$work/events"
	awk -v round="$round" -v expected="${1:-0}" '
		index($0, "fwlive-test: removal " round) { found=1 }
		found && /WAN log baseline restore failed during uninstall/ { count++ }
		END { exit !found || count+0 != expected }
	' "$work/events"
}

wan() {
	# Compare live rule state independently of the UCI value.
	[ "$(uci get "$zone.log")" = "$1" ]
	uci changes firewall > "$work/delta"
	cmp "$work/pending" "$work/delta"
	if [ -s "$work/pending" ]; then cmp "$work/staged" /tmp/.uci/firewall; fi
	nft list chain inet fw4 forward_wan > "$work/rules"
	awk -v count="$2" 'index($0, "log prefix \"reject wan forward: \"") { n++ } END {exit n+0 != count}' "$work/rules"
	absent /etc/fwlive/wan-log-baseline
	echo "PASS mask $1, applied forward log count $2, expected staging"
}
restored() {
	wan 2 0
	absent "$marker"
	absent "$intent"
	sha256sum -c "$work/before"
}
toggle() {
	reply=$(ubus call fwlive "${1}_wan_logging")
	[ "$(jsonfilter -s "$reply" -e '@.ok')" = true ]
	[ "$(jsonfilter -s "$reply" -e '@.changed')" = true ]
}
enable_logging() {
	toggle enable
	cmp "$work/v2" "$marker"
	[ -s "$generation" ]
	sha256sum /etc/config/firewall "$marker" "$generation" > "$work/active"
	enabled
}
enabled() {
	sha256sum -c "$work/active"
	wan 3 1
	absent "$intent"
	status=$(ubus call fwlive logging_status)
	[ "$(jsonfilter -s "$status" -e '@.wan_zone')" = '@zone[1]' ]
	[ "$(jsonfilter -s "$status" -e '@.wan_log')" = true ]
}
stage() {
	uci set "$zone.fw1664=pending"
	uci changes firewall > "$work/pending"
	[ -s "$work/pending" ]
	cp /tmp/.uci/firewall "$work/staged"
}
unstage() {
	uci revert "$zone.fw1664"
	: > "$work/pending"
}
commit_mask() {
	uci set "$zone.log=$1"
	uci commit firewall
	fw4 check
	/etc/init.d/firewall reload
}

# The serial console and rpcd can both be ready before the first firewall start.
ubus -t 30 wait_for session
for _ in $(seq 1 40); do
	if nft list chain inet fw4 forward_wan >/dev/null 2>&1; then break; fi
	sleep 1
done
nft list chain inet fw4 forward_wan >/dev/null
inventory
cp "$work/current" "$work/initial"
if grep -E 'fwlive|^ucode-mod-resolv-' "$work/initial"; then exit 1; fi
pending=$(uci changes)
[ -z "$pending" ]
[ "$(uci get "$zone.name")" = wan ]
if uci -q get "$zone.fw1664" >/dev/null; then exit 1; fi
sha256sum /etc/apk/world /etc/config/network /etc/config/rpcd > "$work/stock"
cp /etc/apk/world "$work/world"
cp -p /etc/config/firewall "$work/firewall"
: > "$work/pending"
printf 'FWLIVE_WAN_LOG_BASELINE_V2\nwan\nwan wan6\n\n-\n2\n' > "$work/v2"
commit_mask 2
sha256sum /etc/config/firewall > "$work/before"
restored

install_pair older Installing
enable_logging
toggle disable
restored
enable_logging
stage
install_pair newer Upgrading
enabled
install_pair newer Reinstalling
enabled
install_pair older Downgrading
enabled
unstage
remove_pair
restored
echo 'PASS staged upgrade, reinstall and downgrade, then clean removal'

# Staging could itself prevent an erroneous restore. Repeat with no pending edit.
install_pair older Installing
enable_logging
install_pair newer Upgrading
enabled
install_pair newer Reinstalling
enabled
remove_pair
restored
install_pair newer Installing
enable_logging
install_pair older Downgrading
enabled
remove_pair
restored
echo 'PASS clean replacements and removal with the opposite revision baseline'

# Both refusals must leave the operator's choice and the recovery record intact.
install_pair newer Installing
enable_logging
stage
remove_pair 1
wan 3 1
sha256sum -c "$work/active"
absent "$intent"
unstage
install_pair newer Installing
enabled
commit_mask 7
sha256sum /etc/config/firewall "$marker" "$generation" > "$work/edited"
remove_pair 1
wan 7 1
sha256sum -c "$work/edited"
absent "$intent"
echo 'PASS removal with staged edit, then committed operator bits'

# Undo only our operator edit. Fail the reload, leaving the real APK hook intact.
commit_mask 3
install_pair newer Installing
enabled
prior=$(cat "$generation")
sha256sum /etc/init.d/firewall > "$work/init"
cat > "$work/fail" <<EOF
#!/bin/sh
echo "\$# \$*" >> "$work/calls"
exit 1
EOF
chmod 700 "$work/fail"
mount -o bind "$work/fail" /etc/init.d/firewall
remove_pair 1
umount /etc/init.d/firewall
sha256sum -c "$work/init"
echo '1 reload' | cmp - "$work/calls"
wan 2 1
sha256sum -c "$work/before"
cmp "$work/v2" "$marker"
[ "$(cat "$generation")" = "$((prior + 1))" ]
ucode -S -e 'import {stdin} from "fs"; let r=json(stdin);
	assert(r.action==="restore" && r.previous==="3" && r.target==="2" &&
	       r.baseline==="2" && r.generation===int(ARGV[0]));' "$(cat "$generation")" < "$intent"
echo 'PASS one failed reload, removed packages, restored mask, live rule and recovery records retained'
sha256sum "$marker" "$generation" "$intent" > "$work/retry"
install_pair newer Installing
sha256sum -c "$work/retry"
remove_pair
restored
[ "$(cat "$generation")" = "$((prior + 2))" ]
echo 'PASS explicit reinstall and removal reloaded the restored mask and retired recovery records'
cp -p "$work/firewall" /etc/config/firewall
/etc/init.d/firewall reload
cmp "$work/firewall" /etc/config/firewall
echo "PASS $arch C1 WAN package transitions"
