# Run only after the networkless guest's original worker probes are unmounted.
# Compare device/inode, not just the names of the two permanent lock files.
cat > "$work/observe.uc" <<'OBSERVE'
import { glob, open, readfile, readlink, stat } from 'fs';

const phase = ARGV[0], pool = ARGV[1], rpcd = ARGV[2], record = ARGV[3];
const peer = pool == 'peer';
const dir = '/var/run/fwlive-' + pool + '-admission/';
const slots = [dir + 'slot-one', dir + 'slot-two'];
const runtime = '/usr/libexec/fwlive-poll-runtime/';

function identity(path) {
	const st = stat(path);
	return st && sprintf('%d:%d:%d', st.dev.major, st.dev.minor, st.inode);
}

function process(pid) {
	const raw = readfile('/proc/' + pid + '/stat', 512);
	if (!raw)
		return null;
	const fields = split(substr(raw, rindex(raw, ') ') + 2), ' ');
	return { pid, parent: fields[1], start: fields[19] };
}

function holds(pid, slot) {
	for (let fd in glob('/proc/' + pid + '/fd/*'))
		if (identity(fd) == slot)
			return true;
	return false;
}

function free(path) {
	const f = open(path, 'r');
	assert(f);
	const ok = f.lock('xn');
	f.close();
	return ok;
}

function chain(pid) {
	const leaf = process(pid);
	if (!leaf)
		return null;
	const parent = process(leaf.parent);
	if (!parent)
		return null;
	const owner = peer ? process(parent.parent) : parent;
	if (!owner || owner.parent !== rpcd ||
	    readlink('/proc/' + owner.pid + '/exe') != '/usr/bin/ucode')
		return null;
	const exe = readlink('/proc/' + pid + '/exe');
	let method = 'poll';
	let ns;
	if (peer) {
		const reader = readlink('/proc/' + parent.pid + '/exe');
		method = reader == runtime + 'reader-rules' ? 'rules' : 'resolve';
		if (reader != runtime + 'reader-' + method || exe != '/usr/bin/ucode')
			return null;
		ns = readlink('/proc/' + pid + '/ns/pid');
		if (!ns || ns == readlink('/proc/self/ns/pid') ||
		    !match(readfile('/proc/' + pid + '/status'), /\nNSpid:[^\n]*[ \t]1\n/))
			return null;
	}
	else if (exe != '/bin/ubus' ||
	         index(readfile('/proc/' + pid + '/cmdline'), 'log' + chr(0) + 'read' + chr(0)) < 0)
		return null;
	const slot = filter(map(slots, identity), id => holds(pid, id));
	assert(length(slot) == 1 && holds(parent.pid, slot[0]) && holds(owner.pid, slot[0]),
		'missing inherited slot');
	return { method, slot: slot[0], ns, processes: peer ? [owner, parent, leaf] : [owner, leaf] };
}

function same(p) {
	return process(p.pid)?.start === p.start;
}

const ids = map(slots, identity);
assert(ids[0] && ids[1] && ids[0] != ids[1]);
if (phase == 'start') {
	assert(readlink('/proc/' + rpcd + '/exe') == '/sbin/rpcd');
	assert(free(slots[0]) && free(slots[1]));
	printf('%J', { ids, daemon: process(rpcd) });
	exit(0);
}
const saved = json(readfile(record));
assert(ids[0] == saved.ids[0] && ids[1] == saved.ids[1]);
if (phase == 'gone') {
	if (same(saved.daemon))
		exit(2);
	for (let c in saved.chains) {
		if (length(filter(c.processes, same)))
			exit(2);
		if (peer)
			for (let path in glob('/proc/[0-9]*/ns/pid'))
				if (readlink(path) == c.ns)
					exit(2);
	}
	exit(free(slots[0]) && free(slots[1]) ? 0 : 2);
}
assert(same(saved.daemon));
if (phase == 'pin') {
	let chains = [];
	for (let path in glob('/proc/[0-9]*/stat')) {
		const c = chain(split(path, '/')[2]);
		if (c)
			push(chains, c);
	}
	if (length(chains) != 2)
		exit(2);
	assert(chains[0].slot != chains[1].slot);
	if (peer)
		assert(chains[0].method != chains[1].method && chains[0].ns != chains[1].ns);
	saved.chains = chains;
	printf('%J', saved);
}
else {
	for (let c in saved.chains) {
		for (let p in c.processes)
			assert(same(p) && holds(p.pid, c.slot));
	}
}
assert(!free(slots[0]) && !free(slots[1]));
OBSERVE

# Each concurrent request has its own private files. Never print its body.
start_call() {
	: > "$work/$3.out"
	printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["%s","fwlive","%s",{}]}' \
		"$1" "$2" > "$work/$3.in"
	uclient-fetch -T 15 -q -O "$work/$3.out" --header='Content-Type: application/json' \
		--post-file="$work/$3.in" http://127.0.0.1/ubus 8<&- 2>"$work/$3.err" &
	client=$!
}
interrupted() {
	code=0
	wait "$1" || code=$?
	if [ -s "$work/$2.out" ]; then
		ucode -S -e 'import {stdin} from "fs"; const r=json(stdin);
			assert(type(r) == "object" && exists(r, "error") != exists(r, "result"));
			if (exists(r, "error"))
				assert(type(r.error) == "object" && type(r.error.code) == "int");
			else
				assert(type(r.result) == "array" && type(r.result[0]) == "int" && r.result[0] != 0);' < "$work/$2.out"
	else
		[ "$code" != 0 ]
	fi
}
ticks() { awk '{printf "%.0f", $1 * 100}' /proc/uptime; }
observe() {
	ucode -S "$work/observe.uc" "$1" "$pool" "$daemon" "$work/snapshot"
}
await_state() {
	until observe "$1" > "$work/sample"; do
		[ "$?" = 2 ] || return 1
		[ "$(( $(ticks) - start ))" -lt "$budget" ] || {
			echo "Timed out checking $pool $1" >&2
			return 1
		}
	done
}
busy() {
	request "$reader" fwlive "$1" '{}'
	ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result;
		if (ARGV[0] == "rules")
			assert(r[0] === 5 && length(r) == 1);
		else if (ARGV[0] == "resolve")
			assert(r[0] === 0 && r[1].error === "resolve_unavailable" && type(r[1].names) == "object" && !length(r[1].names));
		else
			assert(r[0] === 0 && r[1].error === "poll_busy" && type(r[1].log) == "array" && !length(r[1].log));' "$1" < "$work/reply"
}
# Replace only the two namespace programs. The installed readers, deadlines,
# dispatcher, guard and rpcd are real. Both substitutes block on one lock.
: > "$work/block"
printf '#!/usr/bin/ucode -S\nimport {open} from "fs";\nassert(open("%s/block","r").lock("s"));\n' "$work" > "$work/held"
chmod 0700 "$work/held"
# One synthetic hot state suppresses lookup before admission. Restore
# the real poll state before exercising the readers.
state=/var/run/fwlive-state.json
[ -f "$state" ]
printf '%s\n' '{"bucket":"hot","duration_ms":900,"limit":50,"completed_cs":1}' > "$work/hot"
mount --bind "$work/hot" "$state"
request "$reader" fwlive resolve '{"addresses":["127.0.0.1"]}'
ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result;
	assert(r[0] === 0 && r[1].disabled === "load" && type(r[1].names) == "object" && !length(r[1].names));' < "$work/reply"
umount "$state"
echo 'PASS hot state suppressed PTR'

for pool in poll peer; do
	daemon=$(pidof rpcd)
	observe start > "$work/snapshot"
	exec 8< "$work/block"
	flock -n -x 8
	if [ "$pool" = poll ]; then
		logd=$(pidof logd)
		[ "$(readlink "/proc/$logd/exe")" = "$(readlink -f "$(command -v logd)")" ]
		log_birth=$(awk '{print $22}' "/proc/$logd/stat")
		kill -STOP "$logd"
		first=poll
		second=poll
		budget=450
	else
		mount --bind "$work/held" "$runtime/rules.uc"
		mount --bind "$work/held" "$runtime/resolve-peer"
		first=rules
		second=resolve
		budget=270
	fi
	start=$(ticks)
	start_call "$reader" "$first" first
	one=$client
	start_call "$reader" "$second" second
	two=$client
	await_state pin
	mv "$work/sample" "$work/snapshot"
	echo "PASS pinned $pool owners, workers and inherited slots"
	busy "$first"
	if [ "$pool" = peer ]; then
		busy resolve
	else
		# Saturating Poll must not consume the independent peer pool.
		request "$reader" fwlive rules '{}'
		[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	fi
	observe active
	/etc/init.d/rpcd stop
	await_state gone
	[ "$(( $(ticks) - start ))" -lt "$budget" ]
	echo "PASS $pool saturation, rpcd stop and original slot reuse before deadlines"
	if [ "$pool" = poll ]; then
		[ "$(pidof logd)" = "$logd" ]
		[ "$(awk '{print $22}' "/proc/$logd/stat")" = "$log_birth" ]
		[ "$(awk '{print $3}' "/proc/$logd/stat")" = T ]
		kill -CONT "$logd"
	else
		umount "$runtime/rules.uc"
		umount "$runtime/resolve-peer"
	fi
	exec 8<&-
	interrupted "$one" first
	interrupted "$two" second
	/etc/init.d/rpcd start
	reader=$(login reader)
	request "$reader" fwlive poll '{"addresses":["50"]}'
	ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result;
		assert(r[0] === 0 && !r[1].error && type(r[1].log) == "array");' < "$work/reply"
	request "$reader" fwlive rules '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	request "$reader" fwlive resolve '{"addresses":["127.0.0.1"]}'
	ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result;
		assert(r[0] === 0 && match(r[1].names["127.0.0.1"], /^localhost([.]lan)?$/));' < "$work/reply"
	echo "PASS $pool recovery with fresh session"
done

# The write is different. Hold reload after Enable commits and lose rpcd
# while the original transaction still owns its marker and reload intent.
writer=$(login writer)
intent=/var/run/fwlive/wan-log-reload-intent
clean_state
mkdir "$work/init"
cp -p /etc/init.d/firewall "$work/init/firewall"
{
	printf '#!/bin/sh\nset -eu\nwork=%s\n' "$work"
	cat <<'RELOAD'
[ "$1" = reload ]
echo "$PPID" >> "$work/reloads"
flock -s 9 9< "$work/block"
exec "$work/init/firewall" reload
RELOAD
} > "$work/reload"
chmod 0700 "$work/reload"
exec 8< "$work/block"
flock -n -x 8
mount --bind "$work/reload" /etc/init.d/firewall
start=$(ticks)
start_call "$writer" enable_wan_logging enable
until [ -s "$work/reloads" ]; do [ "$(( $(ticks) - start ))" -lt 500 ] || exit 1; done
worker=$(cat "$work/reloads")
[ "$(readlink "/proc/$worker/exe")" = /usr/bin/ucode ]
birth=$(awk '{print $22}' "/proc/$worker/stat")
[ -s "$marker" ]
[ -s "$intent" ]
[ "$(uci get 'firewall.@zone[1].log')" = 3 ]
[ -z "$(uci changes firewall)" ]
sha256sum /etc/config/firewall "$marker" "$intent" > "$work/committed"
/etc/init.d/rpcd stop
until [ -z "$(pidof rpcd || :)" ]; do [ "$(( $(ticks) - start ))" -lt 800 ] || exit 1; done
[ -n "$birth" ]
[ "$(awk '{print $22}' "/proc/$worker/stat")" = "$birth" ]
sha256sum -c "$work/committed"
exec 8<&-
until [ ! -e "$intent" ] && [ ! -d "/proc/$worker" ]; do
	[ "$(( $(ticks) - start ))" -lt 1200 ] || exit 1
done
umount /etc/init.d/firewall
[ "$(cat "$work/reloads")" = "$worker" ]
[ -s "$marker" ]
[ "$(uci get 'firewall.@zone[1].log')" = 3 ]
nft list chain inet fw4 forward_wan > "$work/active"
grep -Fq 'log prefix "reject wan forward: "' "$work/active"
interrupted "$client" enable
/etc/init.d/rpcd start
reader=$(login reader)
writer=$(login writer)
request "$writer" fwlive disable_wan_logging '{}'
ucode -S -e 'import {stdin} from "fs"; const r=json(stdin).result;
	assert(r[0] === 0 && r[1].ok === true && r[1].changed === true);' < "$work/reply"
[ "$(uci get 'firewall.@zone[1].log')" = 2 ]
[ -z "$(uci changes firewall)" ]
clean_state
nft list chain inet fw4 forward_wan > "$work/active"
if grep -Fq 'log prefix "reject wan forward: "' "$work/active"; then exit 1; fi
echo 'PASS committed Enable completed one reload after rpcd stop, fresh Disable restored mask and nft'
