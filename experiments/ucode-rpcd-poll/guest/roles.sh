#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Run only inside a throwaway, isolated, single-user OpenWrt QEMU guest.
set -eu
[ "${1:-}" = --disposable-qemu ] || exit 2
shared=0
installed_filter=0
installed_reply_budget=0
installed_cap_fixture=0
case "${2:-}" in
	--deadline|--shared) shared=1; measure='' ;;
	''|--parallel|--recovery|--logd-outage) measure='' ;;
	--installed-filter) installed_filter=1; measure='' ;;
	--installed-reply-budget) installed_filter=1; installed_reply_budget=1; measure='' ;;
	--installed-package-reply-cap) installed_filter=1; installed_reply_budget=1; installed_cap_fixture=1; measure='' ;;
	--forwarding) measure=native ;;
	--forwarding-shell) measure=shell ;;
	--measure) measure=count ;;
	--measure-full|--soak) measure=sample ;;
	*) exit 2 ;;
esac
[ "$(id -u)" = 0 ]
[ "$(cat /tmp/sysinfo/board_name)" = qemu-standard-pc-q35-ich9-2009 ]
grep -qx "DISTRIB_RELEASE='25.12.5'" /etc/openwrt_release
[ "$PWD" = /tmp/fw1502 ]
umask 077
plugin=/usr/share/rpcd/ucode/fw1502
modules=/usr/share/ucode/fw1502
acl=/usr/share/rpcd/acl.d/fw1502.json
for file in "$plugin" "$modules" "$acl"; do
	[ ! -e "$file" ] && [ ! -L "$file" ] || exit 1
done
changes=$(uci changes rpcd)
[ -z "$changes" ]
objects=$(ubus list)
if echo "$objects" | grep -qx fw1502; then exit 1; fi
config=$(uci show rpcd)
if echo "$config" | grep -q fw1502; then exit 1; fi
filter=/usr/libexec/fwlive-log-filter.sh
filter_hash=''
test_collector_id=''
test_collector=/usr/libexec/fwlive-poll-lab/guarded-reply.uc
filter_mount_id=''
adaptive_state=/var/run/fwlive-state.json
adaptive_seeded=0
filter_identity() {
	ucode -S -e '
		import { stat } from "fs";
		const info = stat(ARGV[0]);
		if (!info)
			exit(1);
		printf("%d:%d:%d", info.dev.major, info.dev.minor, info.inode);
	' "$1"
}
fwlive_signatures() {
	listing=$(ubus -v list fwlive) || return 1
	# The rpcd restart changes the object ID on the first line.
	printf '%s\n' "$listing" | sed -n '/^[[:space:]]/p'
}
if [ "$installed_filter" = 1 ]; then
	[ -f "$filter" ] && [ ! -L "$filter" ]
	# A clean guest has no mount specifically at the installed filter path.
	mount_count=$(awk -v path="$filter" '$5 == path { count++ } END { print count+0 }' /proc/self/mountinfo)
	[ "$mount_count" = 0 ]
	filter_hash=$(sha256sum "$filter")
	signatures=$(fwlive_signatures)
	[ "$(printf '%s\n' "$signatures" | wc -l)" -eq 6 ]
	for file in "$adaptive_state" "$adaptive_state.lock" /var/run/fwlive-adaptive-off; do
		if [ -e "$file" ] || [ -L "$file" ]; then
			echo "Adaptive fixture requires a fresh guest state: $file" >&2
			exit 1
		fi
	done
fi
work=$(mktemp -d /tmp/fw1502.XXXXXX)
cp -p /etc/config/rpcd "$work/original"
before=$(sha256sum /etc/config/rpcd /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json)
owned=''
created=0
restore_log=0
paused_log=''
# The disposable guest has one logd. Check the process start time as well
# as its name and PID before sending either signal.
logd_state() {
	[ "$(pidof logd)" = "$log_pid" ] || return 1
	awk -v start="$log_start" '$2 == "(logd)" && $22 == start { print $3 }' "/proc/$log_pid/stat"
}
resume_logd() {
	[ -n "$paused_log" ] || return 0
	case "$(logd_state)" in
		T) kill -CONT "$log_pid" || return 1 ;;
		R|S) ;; # Signal interrupted the harness before STOP or after CONT.
		*) return 1 ;;
	esac
	rm "$work/paused" || return 1
	paused_log=''
}
start_log() {
	/etc/init.d/log start || return 1
	for _ in 1 2 3 4 5; do
		sleep 1
		if ubus -t 1 call log read '{"lines":1,"stream":false}' >/dev/null 2>&1; then
			restore_log=0
			return 0
		fi
	done
	return 1
}
cleanup() {
	result=$?
	trap - EXIT
	trap '' HUP INT TERM
	failed=0
	if [ "$installed_filter" = 1 ]; then
		if [ -n "$filter_mount_id" ] && [ "$(filter_identity "$filter")" = "$filter_mount_id" ]; then
			umount "$filter" || failed=1
		fi
		[ "$(sha256sum "$filter")" = "$filter_hash" ] || failed=1
		if [ "$failed" = 0 ]; then
			for file in adaptive-seed log-window native-filter native-input native-output filter.calls adaptive-after; do
				rm -f "$work/$file" || failed=1
			done
		fi
		if [ "$adaptive_seeded" = 1 ]; then
			rm -f "$adaptive_state" "$adaptive_state.lock" || failed=1
		fi
	fi
	if [ -n "$test_collector_id" ]; then
		mounts=$(awk -v path="$test_collector" '$5 == path { n++ } END { print n+0 }' /proc/self/mountinfo) || failed=1
		case "$mounts" in
			0) ;;
			1)
				if [ "$(filter_identity "$test_collector")" = "$test_collector_id" ]; then
					umount "$test_collector" || failed=1
				else
					failed=1
				fi
				;;
			*) failed=1 ;;
		esac
	fi
	rm -f "$work/collector.uc" "$work/oversized-source" "$work/accepted" "$work/rejected" || failed=1
	resume_logd || failed=1
	if [ "$restore_log" = 1 ]; then start_log || failed=1; fi
	uci revert rpcd || failed=1
	cp -p "$work/original" /etc/config/rpcd || failed=1
	for file in $owned; do rm "$file" || failed=1; done
	if [ "$created" = 1 ]; then rmdir "$modules" || failed=1; fi
	/etc/init.d/rpcd restart || failed=1
	sleep 2
	after=$(sha256sum /etc/config/rpcd /etc/config/firewall /usr/share/rpcd/acl.d/luci-app-fwlive.json) || failed=1
	[ "$before" = "$after" ] || failed=1
	changes=$(uci changes rpcd) || failed=1
	[ -z "$changes" ] || failed=1
	objects=$(ubus list) || failed=1
	echo "$objects" | grep -qx session || failed=1
	echo "$objects" | grep -qx fwlive || failed=1
	if echo "$objects" | grep -qx fw1502; then failed=1; fi
	if [ "$installed_filter" = 1 ]; then
		[ "$(fwlive_signatures)" = "$signatures" ] || failed=1
	fi
	for file in "$work/state" "$work/lock" "$work/state.new" "$work/request" "$work"/status.*; do
		if [ -f "$file" ]; then rm "$file" || failed=1; fi
	done
	if [ "$failed" != 0 ]; then
		echo "Cleanup failed. Original rpcd config retained at $work/original. Discard the guest." >&2
		exit 1
	fi
	rm "$work/original"
	rmdir "$work"
	echo 'PASS restored rpcd, firewall and package ACL hashes'
	exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
install_file() {
	(set -C; : > "$1")
	owned="$owned $1"
	cat > "$1"
}
if [ "$installed_filter" = 0 ]; then
	mkdir "$modules"
	created=1
	for file in poll-contract.uc poll-rows.uc adaptive.uc adaptive-policy.uc dispatch.uc render.uc summary.uc classifier.uc spec.json; do
		install_file "$modules/$file" <"$file"
	done
	if [ "${2:-}" = --recovery ]; then
		install_file "$modules/recovery.uc" <recovery.uc
		install_file "$plugin" <recovery-count.uc
	elif [ "$shared" = 1 ]; then
		printf null >"$work/state"
		: >"$work/lock"
		install_file "$modules/shared-feedback.uc" <shared-feedback.uc
		# Keep install_file in the parent shell so cleanup sees both paths.
		wrapper=$(sed "s|@WORK@|$work|" shared.uc)
		entry=$(sed 's/fw1502[.]dispatch/fw1502.shared/' count.uc)
		install_file "$modules/shared.uc" <<EOF
$wrapper
EOF
		install_file "$plugin" <<EOF
$entry
EOF
	else
		install_file "$plugin" <count.uc
	fi
	install_file "$acl" <<'JSON'
{"fw1502":{"description":"Disposable poll probe","read":{"ubus":{"fw1502":["count","sample"]}}}}
JSON
fi
password=$(cat /proc/sys/kernel/random/uuid)
hash=$(uhttpd -m "$password")
for role in neither app logs both writer; do
	s=$(uci add rpcd login)
	uci set "rpcd.$s.username=fw1502-$role"
	uci set "rpcd.$s.password=$hash"
	if [ "$installed_filter" = 0 ]; then
		uci add_list "rpcd.$s.read=fw1502"
	fi
	case "$role" in app|both|writer) uci add_list "rpcd.$s.read=luci-app-fwlive" ;; esac
	case "$role" in logs|both) uci add_list "rpcd.$s.read=luci-mod-status-logs" ;; esac
	if [ "$role" = writer ]; then uci add_list "rpcd.$s.write=luci-app-fwlive"; fi
done
uci commit rpcd
/etc/init.d/rpcd restart
sleep 2
if [ "$installed_filter" = 0 ]; then ubus list fw1502 | grep -qx fw1502; fi
prepare_request() {
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","%s","%s",%s]}' "$1" "$2" "$3" "$4" >"$work/request"
}
fetch() {
	uclient-fetch -T 5 -q -O - --header='Content-Type: application/json' --post-file="$work/request" http://127.0.0.1/ubus
}
rpc() {
	prepare_request "$@"
	fetch
}
# All clients read the same immutable request. Only a status word is saved.
parallel_samples() {
	pids=''
	for n in 1 2 3 4 5 6 7 8; do
		(
			response=$(fetch) || exit 1
			printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc both parallel
		) >"$work/status.$n" &
		pids="$pids $!"
	done
	failed=0
	for job in $pids; do wait "$job" || failed=1; done
	[ "$failed" = 0 ] || return 1
	awk '/^match$/ { ok++ } /^busy$/ { busy++ }
		END {
			if (!ok || ok + busy != 8) exit 1
			printf "PASS concurrent requests: %d matched, %d busy\n", ok, busy
		}' "$work"/status.*
}
report_memory() {
	[ "$(pidof rpcd)" = "$daemon" ] || return 1
	awk -v calls="$1" '
		/^VmRSS:/ { rss=$2 }
		/^VmHWM:/ { peak=$2 }
		END {
			if (!rss || !peak) exit 1
			printf "calls=%d rss_kib=%d peak_kib=%d\n", calls, rss, peak
		}' "/proc/$daemon/status"
}
logd_outage() {
	# Run only after a successful authorized sample. Pin the sample call
	# explicitly and keep the same login throughout. Stopping logd discards this VM's log buffer.
	daemon=$(pidof rpcd)
	ubus -t 1 call log read '{"lines":1,"stream":false}' >/dev/null
	restore_log=1
	/etc/init.d/log stop
	sleep 1
	objects=$(ubus list)
	if echo "$objects" | grep -qx log; then return 1; fi
	# More failures than the two admission slots must still reach the reader.
	for _ in 1 2 3; do
		response=$(fetch)
		printf '%s' "$response" | ucode -S verify.uc both outage
	done
	objects=$(ubus list)
	if echo "$objects" | grep -qx log; then return 1; fi
	start_log
	logger -t fw1502 'after logd restart'
	logger -t fw4 'DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP'
	sleep 1
	response=$(fetch)
	expected=$(ubus call log read '{"lines":50,"stream":false}' | /usr/libexec/fwlive-log-filter.sh)
	printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc both sample
	[ "$(pidof rpcd)" = "$daemon" ]
	echo 'PASS three logd failures and same-session recovery without rpcd restart'
}
logd_deadline() {
	daemon=$(pidof rpcd)
	ucode -S probe.uc "$work" seed
	previous=$(cat "$work/state")
	ubus -t 1 call log read '{"lines":1,"stream":false}' >/dev/null
	log_pid=$(pidof logd)
	case "$log_pid" in ''|*[!0-9]*|0|1) return 1 ;; esac
	log_start=$(awk '{print $22}' "/proc/$log_pid/stat")
	case "$(logd_state)" in R|S) ;; *) return 1 ;; esac

	# Keep the object registered but prevent replies to deferred log reads.
	# Cleanup resumes logd first on failure. The backup ignores SSH hangup
	# and terminal signals. Only the parent removes the armed marker.
	: >"$work/paused"
	paused_log=1
	(
		trap - EXIT
		trap '' HUP INT TERM
		left=15
		while [ "$left" -gt 0 ]; do
			sleep 1
			[ -f "$work/paused" ] || exit 0
			left=$((left - 1))
		done
		if [ "$(logd_state)" = T ] && [ -f "$work/paused" ]; then
			kill -CONT "$log_pid"
		fi
	) </dev/null >/dev/null 2>&1 &
	guard=$!
	kill -STOP "$log_pid"
	[ "$(logd_state)" = T ]
	ubus list log | grep -qx log
	for _ in 1 2 3; do
		read -r start _ </proc/uptime
		response=$(fetch)
		read -r end _ </proc/uptime
		printf '%s' "$response" | ucode -S verify.uc both deadline "$start" "$end"
		[ "$(logd_state)" = T ]
		[ "$(cat "$work/state")" = "$previous" ]
	done
	resume_logd
	wait "$guard"
	# Let the queued reads drain before checking for stale feedback.
	ubus -t 2 call log read '{"lines":1,"stream":false}' >/dev/null
	awk 'BEGIN { for (i=1; i<=30; i++) print "idle", i }' | logger -t fw1502
	logger -t fw4 'DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP'
	sleep 1
	[ "$(cat "$work/state")" = "$previous" ]
	expected=$(ubus call log read '{"lines":25,"stream":false}' | /usr/libexec/fwlive-log-filter.sh)
	response=$(fetch)
	printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc both shared
	ucode -S probe.uc "$work" published
	[ "$(pidof rpcd)" = "$daemon" ]
	case "$(logd_state)" in R|S) ;; *) return 1 ;; esac
	echo 'PASS three delayed log reads and same-session recovery with retained hot feedback'
}
check_packaged_reply_cap() {
	[ -f "$test_collector" ] && [ ! -L "$test_collector" ] || exit 1
	[ "$(awk -v path="$test_collector" '$5 == path { n++ } END { print n+0 }' /proc/self/mountinfo)" = 0 ]
	collector_hash=$(sha256sum "$test_collector")
	dd if=/dev/zero of="$work/oversized-source" bs=1024 count=4096 2>/dev/null
	[ "$(wc -c <"$work/oversized-source")" = 4194304 ]
	awk -v fixture="$work/oversized-source" '
		/^const reply = captureReply/ {
			printf("const reply = captureReply([\"/bin/busybox\", \"cat\", \"%s\"], 5500, false);\n", fixture)
			n++
			next
		}
		{ print }
		END { if (n != 1) exit 1 }
	' "$test_collector" >"$work/collector.uc"
	test_collector_id=$(filter_identity "$work/collector.uc")
	mount -o bind "$work/collector.uc" "$test_collector"
	[ "$(filter_identity "$test_collector")" = "$test_collector_id" ]
	ucode -S "$test_collector" 50 >"$work/accepted"
	cmp -s "$work/oversized-source" "$work/accepted"
	echo 'PASS installed collector published the exact synthetic cap byte-for-byte'
	rm "$work/accepted"
	printf X >>"$work/oversized-source"
	[ "$(wc -c <"$work/oversized-source")" = 4194305 ]
	rejected=0
	ucode -S "$test_collector" 50 >"$work/rejected" || rejected=$?
	[ "$rejected" = 1 ]
	[ ! -s "$work/rejected" ]
	fetch | ucode -S verify.uc both installed-read-failed
	cmp -s "$adaptive_state" "$work/adaptive-after"
	[ "$(cat "$work/filter.calls")" = invoked ]
	umount "$test_collector"
	test_collector_id=''
	[ "$(sha256sum "$test_collector")" = "$collector_hash" ]
	echo 'PASS installed collector rejected fixed synthetic source one byte over cap, before filter and feedback'
}
if [ "$installed_filter" = 1 ]; then
	# Seed the hot plan for both lanes. Only this idle fixture uses the state
	# paths, which were absent when the harness started.
	printf '%s\n' '{"duration_ms":900,"limit":250,"bucket":"hot","warm_halved":0,"shed":1,"completed_cs":1,"recovery_limit":0}' >"$work/adaptive-seed"
	for role in both neither app logs writer; do
		login=$(rpc 00000000000000000000000000000000 session login "{\"username\":\"fw1502-$role\",\"password\":\"$password\"}")
		printf '%s' "$login" | ucode -S verify.uc "$role" installed-login
		sid=$(printf '%s' "$login" | jsonfilter -e '@.result[1].ubus_rpc_session')
		[ "${#sid}" = 32 ]
		prepare_request "$sid" fwlive poll '{"addresses":["500"]}'
		if [ "$role" = both ]; then
			awk 'BEGIN { for (i=1; i<=260; i++) print "idle", i }' | logger -t fw1502
			logger -t fw4 'DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP SPT=12345 DPT=443'
			logger -t fw4 'REJECT IN=wan OUT= SRC=192.0.2.2 DST=198.51.100.2 PROTO=UDP SPT=23456 DPT=53'
			sleep 1
			window=$(ubus -t 2 call log read '{"lines":250,"stream":false}')
			printf '%s' "$window" >"$work/log-window"
			expected_filter=$(FWLIVE_SUMMARY=1 "$filter" /tmp <"$work/log-window")
			adaptive_seeded=1
			cp "$work/adaptive-seed" "$adaptive_state"
			expected=$(fetch)
			ucode -S verify.uc both installed-feedback <"$adaptive_state"
			[ "$(ubus -t 2 call log read '{"lines":250,"stream":false}')" = "$window" ]
			cat >"$work/native-filter" <<EOF
#!/bin/sh
set -eu
printf '%s\n' invoked >>'$work/filter.calls'
cat >'$work/native-input'
status=0
ucode -S /tmp/fw1502/ucode-rpcd-poll/filter-stdin.uc /tmp/fw1502/spec.json \
	<'$work/native-input' >'$work/native-output' || status=\$?
cat '$work/native-output'
exit "\$status"
EOF
			chmod 700 "$work/native-filter"
			filter_mount_id=$(filter_identity "$work/native-filter")
			mount -o bind "$work/native-filter" "$filter"
			[ "$(filter_identity "$filter")" = "$filter_mount_id" ]
			cp "$work/adaptive-seed" "$adaptive_state"
			response=$(fetch)
			ucode -S verify.uc both installed-feedback <"$adaptive_state"
			cp "$adaptive_state" "$work/adaptive-after"
			cmp -s "$work/log-window" "$work/native-input"
			printf '[%s,%s]' "$(cat "$work/native-output")" "$expected_filter" | ucode -S verify.uc both installed-filter
			printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc both installed-poll
			sha256sum "$work/adaptive-seed" "$work/log-window"
			echo 'PASS matched adaptive seed, captured log window, compact filter and full HTTP reply'
			if [ "$installed_reply_budget" = 1 ]; then

				if [ "$installed_cap_fixture" = 1 ]; then check_packaged_reply_cap; fi
				restore_log=1
				/etc/init.d/log stop
				fetch | ucode -S verify.uc both installed-read-failed
				cmp -s "$adaptive_state" "$work/adaptive-after"
				[ "$(cat "$work/filter.calls")" = invoked ]
				start_log
				echo 'PASS installed poll source failure preserved feedback and did not invoke the filter'
			fi
		else
			fetch | ucode -S verify.uc "$role" installed-poll
		fi
		cmp -s "$adaptive_state" "$work/adaptive-after"
		[ "$(cat "$work/filter.calls")" = invoked ]
		echo "PASS $role installed poll and WAN scope"
	done
	[ "$(fwlive_signatures)" = "$signatures" ]
	echo 'PASS same installed fwlive RPC owner, signatures and one authorized native filter call'
	exit 0
fi

for role in neither app logs both writer; do
	echo "Checking $role"
	login=$(rpc 00000000000000000000000000000000 session login "{\"username\":\"fw1502-$role\",\"password\":\"$password\"}")
	printf '%s' "$login" | ucode -S verify.uc "$role" login
	sid=$(printf '%s' "$login" | jsonfilter -e '@.result[1].ubus_rpc_session')
	[ "${#sid}" = 32 ]
	expected=null
	if [ "$role" = both ]; then
		if [ "${2:-}" = --recovery ]; then
			# Fill the window with small, non-selected rows before the pair.
			awk 'BEGIN { for (i=1; i<=510; i++) print "idle", i }' | logger -t fw1502
			sleep 1
		fi
		pairs=1
		if [ -n "$measure" ]; then pairs=25; fi
		while [ "$pairs" -gt 0 ]; do
			logger -t fw1502 'guest count test'
			logger -t fw4 'DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP'
			pairs=$((pairs - 1))
		done
		# Use an idle guest. A changing log window fails this comparison.
		expected=$(ubus call log read '{"lines":50,"stream":false}' | /usr/libexec/fwlive-log-filter.sh)
	fi
	for method in count sample; do
		if [ "$shared" = 1 ]; then previous=$(cat "$work/state"); fi
		prepare_request "$sid" fw1502 "$method" '{}'
		if [ "${2:-}" = --recovery ] && [ "$role" = both ] && [ "$method" = sample ]; then
			for step in 500 failed malformed hot 277 500; do
				response=$(fetch)
				case "$step" in
					failed|malformed) expected=null ;;
					*)
						lines=$step
						if [ "$step" = hot ]; then lines=250; fi
						expected=$(ubus call log read "{\"lines\":$lines,\"stream\":false}" | /usr/libexec/fwlive-log-filter.sh) ;;
				esac
				printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc both recovery "$step"
			done
			continue
		fi
		calls=1
		if [ "$role" = both ] && [ "$measure" = "$method" ]; then
			calls=100
			if [ "${2:-}" = --soak ]; then calls=500; fi
			daemon=$(pidof rpcd)
			report_memory 0
		fi
		i=0
		while [ "$i" -lt "$calls" ]; do
			response=$(fetch)
			if [ "$method" = sample ]; then
				printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc "$role" sample
			else
				printf '%s' "$response" | ucode -S verify.uc "$role" count
			fi
			i=$((i + 1))
			if [ "$shared" = 1 ] && { [ "$method" = count ] || [ "$role" != both ]; }; then
				[ "$(cat "$work/state")" = "$previous" ]
			fi
			if [ "$calls" -gt 1 ]; then
				case "$i" in 1|10|50|100|200|300|400|500) report_memory "$i" ;; esac
			fi
		done
	done
	if [ "$role" = both ] && [ "${2:-}" = --deadline ]; then
		prepare_request "$sid" fw1502 sample '{}'
		logd_deadline
	fi
	if [ "$role" = both ] && [ "${2:-}" = --logd-outage ]; then
		prepare_request "$sid" fw1502 sample '{}'
		logd_outage
	fi
	if [ "$role" = both ] && [ "${2:-}" = --parallel ]; then
		parallel_samples
		response=$(fetch)
		printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc "$role" sample
	fi
	if [ "$role" = both ] && { [ "$measure" = native ] || [ "$measure" = shell ]; }; then
		# Use the same login, window and verifier in both lanes.
		if [ "$measure" = shell ]; then
			prepare_request "$sid" fwlive poll '{"addresses":["50"]}'
		else
			prepare_request "$sid" fw1502 sample '{}'
		fi
		daemon=$(pidof rpcd)
		report_memory 0
		echo "READY forwarding $measure"
		i=0
		while [ "$i" -lt 20 ]; do
			read -r start _ </proc/uptime
			response=$(fetch)
			read -r end _ </proc/uptime
			printf '%s' "$response" | ucode -S verify.uc both forwarding "$start" "$end"
			i=$((i + 1))
			sleep 1
		done
		report_memory "$i"
	fi
	echo "PASS $role count, sample and WAN scope"
done

if [ "${2:-}" = --shared ]; then
	# An independent process observes the first sample and publishes a hot plan.
	ucode -S probe.uc "$work" seed
	old_pid=$(pidof rpcd)
	/etc/init.d/rpcd restart
	sleep 2
	ubus list fw1502 | grep -qx fw1502
	[ "$(pidof rpcd)" != "$old_pid" ]
	login=$(rpc 00000000000000000000000000000000 session login "{\"username\":\"fw1502-both\",\"password\":\"$password\"}")
	printf '%s' "$login" | ucode -S verify.uc both login
	sid=$(printf '%s' "$login" | jsonfilter -e '@.result[1].ubus_rpc_session')
	[ "${#sid}" = 32 ]
	prepare_request "$sid" fw1502 sample '{}'
	awk 'BEGIN { for (i=1; i<=30; i++) print "idle", i }' | logger -t fw1502
	logger -t fw4 'DROP IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP'
	expected=$(ubus call log read '{"lines":25,"stream":false}' | /usr/libexec/fwlive-log-filter.sh)
	previous=$(cat "$work/state")
	(
		flock -n 8
		response=$(fetch)
		printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc both shared
		[ "$(cat "$work/state")" = "$previous" ]
	) 8<>"$work/lock"
	response=$(fetch)
	printf '[%s,%s]' "$response" "$expected" | ucode -S verify.uc both shared
	ucode -S probe.uc "$work" published
	echo 'PASS shared hot cap after rpcd restart, contention and measured feedback'
fi
