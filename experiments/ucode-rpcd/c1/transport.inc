# Common #1662 probes, after login and before worker instrumentation.
companion=/usr/libexec/fwlive-poll/fwlive.sh
entry=/usr/libexec/rpcd/fwlive
schema() {
	ubus -v list fwlive > "$work/list"
	[ "$(grep -c "^'fwlive' @" "$work/list")" = 1 ]
	[ "$(sed -n 's/^[[:space:]]*"/"/p' "$work/list" | sort)" = '"disable_wan_logging":{}
"enable_wan_logging":{}
"logging_status":{}
"poll":{"addresses":"Array"}
"resolve":{"addresses":"Array"}
"rules":{}' ]
}
local_status() {
	rc=0
	ubus call fwlive "$1" "$2" > "$work/local" 2>/dev/null || rc=$?
	[ "$rc" = "$3" ]
	if [ "$rc" != 0 ]; then [ ! -s "$work/local" ]; fi
}
http_error() {
	request "$1" fwlive "$2" "$3"
	ucode -S -e 'import {stdin} from "fs";
		const r = json(stdin);
		assert(r.error.code === int(ARGV[0]) && !exists(r, "result"));' -- "$4" < "$work/reply"
}
check_body() {
	ucode -S -e 'import {stdin} from "fs";
		let r = json(stdin);
		if (ARGV[0] == "http") {
			assert(r.result[0] === 0 && !exists(r, "error"));
			r = r.result[1];
		}
		if (ARGV[2]) {
			assert(r.error === ARGV[2] && length(r) == 2);
		}
		else {
			assert(!exists(r, "error") && !exists(r, "disabled"));
		}
		if (ARGV[1] == "poll") {
			assert(type(r.log) == "array");
			if (ARGV[2])
				assert(!length(r.log));
			else
				assert(r.effective_limit === 50 && type(r.messages_received) == "int");
		}
		else {
			assert(type(r.names) == "object" && !length(r.names));
		}' "$1" "$2" "${3:-}"
}

schema
local_status unknown '{}' 253
http_error "$reader" unknown '{}' -32002
rc=0
"$companion" call unknown </dev/null > "$work/unknown" || rc=$?
[ "$rc" = 1 ]
[ "$(cat "$work/unknown")" = '{"error":"Method not found"}' ]
echo 'PASS six signatures and unknown method at three boundaries'

for method in poll resolve; do
	if [ "$method" = poll ]; then
		missing=poll_access_denied
		malformed=poll_auth_unavailable
	else
		missing=''
		malformed=invalid_input
	fi
	for args in '{}' '{"addresses":false}' '{"addresses":[]}'; do
		printf '%s' "$args" | "$companion" call "$method" > "$work/direct"
		check_body direct "$method" "$missing" < "$work/direct"
		local_status "$method" "$args" 0
		check_body local "$method" "$missing" < "$work/local"
		request "$reader" fwlive "$method" "$args"
		check_body http "$method" < "$work/reply"
	done
	printf '{' | "$companion" call "$method" > "$work/direct"
	check_body direct "$method" "$malformed" < "$work/direct"
	local_status "$method" '{' 244
	http_error "$reader" "$method" '{' -32700
	for sid in bad 00000000000000000000000000000000 ffffffffffffffffffffffffffffffff; do
		http_error "$sid" "$method" '{}' -32002
	done
	echo "PASS $method missing, wrong-type and empty addresses, malformed JSON and invalid HTTP sessions"
done

# rpcd filters unknown methods before exec. Redirect one known call in
# this guest only. exec keeps rpcd as the parent of the real guard.
cp -p "$entry" "$work/launcher"
# Pause just this guest's rpcd before exec so the parent cannot reap
# the child before we sample its Linux wait status (stat field 52).
daemon=$(pidof rpcd)
[ "$(readlink "/proc/$daemon/exe")" = /sbin/rpcd ]
{
	printf '#!/bin/sh\nset -eu\nwork=%s\ndaemon=%s\n' "$work" "$daemon"
	cat <<'REMAP'
[ "$PPID" = "$daemon" ]
echo "$$" > "$work/child"
kill -STOP "$daemon"
exec "$work/launcher" call unknown > "$work/guarded"
REMAP
} > "$work/remap"
chmod 0700 "$work/remap"
mount --bind "$work/remap" "$entry"
ubus -t 10 call fwlive logging_status '{}' > "$work/local" 2>/dev/null &
client=$!
status=0
ucode -S -e 'import {readfile} from "fs";
	const start = clock(true)[0];
	while (clock(true)[0] - start < 5) {
		const pid = trim(readfile(ARGV[0]) ?? "");
		if (match(pid, /^[1-9][0-9]*$/)) {
			const raw = readfile("/proc/" + pid + "/stat") ?? "";
			const fields = split(substr(raw, rindex(raw, ") ") + 2), " ");
			if (fields[0] == "Z" && fields[1] === ARGV[1]) {
				assert(int(fields[49]) === 256);
				exit(0);
			}
		}
		sleep(10);
	}
	exit(1);' "$work/child" "$daemon" || status=$?
kill -CONT "$daemon"
[ "$status" = 0 ]
rc=0
wait "$client" || rc=$?
[ "$rc" = 251 ]
[ ! -s "$work/local" ]
umount "$entry"
cmp "$work/guarded" "$work/unknown"
echo 'PASS guarded unknown body and exit 1 under rpcd'

for sid in "$app_only" "$logs_only" "$neither" 00000000000000000000000000000000 bad; do
	printf '{"ubus_rpc_session":"%s"}' "$sid" | "$companion" call poll > "$work/direct"
	check_body direct poll poll_access_denied < "$work/direct"
done
printf '{"ubus_rpc_session":"ffffffffffffffffffffffffffffffff"}' | "$companion" call poll > "$work/direct"
check_body direct poll poll_auth_unavailable < "$work/direct"

# Valid JSON at and beyond each reader limit. Keep session data off argv.
padded() {
	printf '{"ubus_rpc_session":"%s","addresses":[]}' "$reader" > "$work/input"
	bytes=$(( $1 - $(wc -c < "$work/input") ))
	awk -v n="$bytes" 'BEGIN { s=" "; while (length(s)<n) s=s s; printf "%s",substr(s,1,n) }' >> "$work/input"
	[ "$(wc -c < "$work/input")" = "$1" ]
}
# Observe entry without logging arguments. Positive controls exercise the
# same launcher and endpoint on both sides of each oversized request.
printf '#!/bin/sh\nwork=%s\necho hit >> "$work/hits"\nexec "$work/launcher" "$@"\n' "$work" > "$work/trace-entry"
chmod 0700 "$work/trace-entry"
for method in poll resolve; do
	case "$method" in
		poll) padded 131072; overflow=poll_auth_unavailable ;;
		resolve) padded 16384; overflow=invalid_input ;;
	esac
	"$companion" call "$method" < "$work/input" > "$work/direct"
	check_body direct "$method" < "$work/direct"
	printf ' ' >> "$work/input"
	"$companion" call "$method" < "$work/input" > "$work/direct"
	check_body direct "$method" "$overflow" < "$work/direct"

	# Use the local binding instead of exceeding the kernel argv limit.
	ucode -S -e 'import { connect } from "ubus";
		let text = "x";
		while (length(text) < 131072) text += text;
		const reply = connect().call("fwlive", ARGV[0], { addresses: [text] });
		assert(type(reply) == "object");
		printf("%J", reply);' "$method" > "$work/local"
	check_body local "$method" "$overflow" < "$work/local"

	mount --bind "$work/trace-entry" "$entry"
	: > "$work/hits"
	request "$reader" fwlive "$method" '{}'
	check_body http "$method" < "$work/reply"
	[ "$(cat "$work/hits")" = hit ]
	: > "$work/hits"
	# uhttpd may close during the upload. Distinguish a prompt connection
	# error from a timeout and check any response the client received.
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","%s",{"addresses":["%070000d"]}]}' \
		"$reader" "$method" 1 > "$work/request"
	[ "$(wc -c < "$work/request")" -gt 65536 ]
	rc=0
	start=$(cut -d. -f1 /proc/uptime)
	uclient-fetch -T 15 -O - --header='Content-Type: application/json' \
		--post-file="$work/request" http://127.0.0.1/ubus > "$work/big" 2> "$work/upload" || rc=$?
	[ "$(( $(cut -d. -f1 /proc/uptime) - start ))" -lt 5 ]
	[ ! -s "$work/hits" ]
	case "$rc" in 0|4) ;; *) echo "Unexpected upload status $rc" >&2; exit 1 ;; esac
	if [ -s "$work/big" ]; then
		ucode -S -e 'import {stdin} from "fs";
			const r = json(stdin);
			assert(r.error.code === -32700 && !exists(r, "result"));' < "$work/big"
		echo "PASS $method oversized HTTP parse error"
	else
		[ "$rc" = 4 ]
		grep -q 'Connection error: Connection failed' "$work/upload"
		echo "PASS $method oversized HTTP connection closed during upload"
	fi
	request "$reader" fwlive "$method" '{}'
	check_body http "$method" < "$work/reply"
	[ "$(cat "$work/hits")" = hit ]
	umount "$entry"
done
[ "$before" = "$(sha256sum /etc/config/firewall)" ]
[ -z "$(uci changes firewall)" ]
clean_state /var/run/fwlive/wan-writer
echo 'PASS session grants, request limits, unchanged WAN state'
