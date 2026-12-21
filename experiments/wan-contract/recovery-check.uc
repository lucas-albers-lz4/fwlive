// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host fixture only. Installed WAN modules are deliberately unavailable.
// The shell supplies a resolved section ID. Never select a zone from a file.
import { lstat, readfile } from 'fs';
import { cursor } from 'uci';
import { typedPrefix } from './typed-prefix.uc';

const dir = ARGV[0], id = ARGV[1];
assert(match(dir, /^\/tmp\/fw1505\.[a-zA-Z0-9]{8}$/) && match(id, /^[a-zA-Z0-9_]+$/));
const uid = lstat(dir)?.uid;
for (let path in ['', '/config', '/delta', '/writer', '/overrides']) {
	const st = lstat(dir + path);
	assert(st?.type === 'directory' && st.uid === uid && !(st.mode & 077));
}
function regular(path, limit) {
	const st = lstat(dir + path);
	assert(st?.type === 'file' && st.uid === uid && st.nlink === 1 &&
	       !(st.mode & 077) && st.size > 0 && st.size <= limit);
	return st.size;
}
regular('/config/firewall', 4096);
assert(!lstat('/tmp/.uci/firewall') && !lstat('/var/run/uci/firewall'));
for (let path in ['/baseline.legacy', '/reload-intent', '/overrides/firewall'])
	assert(!lstat(dir + path), 'conflicting recovery state');
const writer = lstat(dir + '/writer/firewall');
assert(!writer || (writer.type === 'file' && writer.uid === uid && writer.nlink === 1 && !writer.size));
// The resolver is also called with the shell's own staged log change.
// Require a clean observer on entry and at both post-reload marker reads.
const delta = lstat(dir + '/delta/firewall');
assert(ARGV[2] === 'read' || ARGV[2] === 'resolve');
assert(!delta || (delta.type === 'file' && delta.uid === uid && delta.nlink === 1 &&
                  (ARGV[2] === 'resolve' || !delta.size)));
const size = regular('/baseline', 16384);
const bytes = readfile(dir + '/baseline', size + 1);
assert(type(bytes) === 'string' && length(bytes) === size);

const ctx = cursor(dir + '/config', dir + '/delta', dir + '/overrides');
assert(ctx && ctx.load('firewall'));
const all = ctx.get_all('firewall'), zone = all[id];
assert(zone?.['.type'] === 'zone' && zone['.name'] === id && type(zone['.anonymous']) === 'bool');
// A one-element list can look like a scalar to the shell.
assert(!exists(zone, 'log') || (type(zone.log) === 'string' && match(zone.log, /^[0-9]{1,10}$/)));
const name = zone.name ?? (zone['.anonymous'] ? '' : id);
assert(type(name) === 'string' && length(name));
let matches = 0;
for (let key in keys(all)) {
	const row = all[key];
	if (row['.type'] === 'zone' && (row.name ?? (row['.anonymous'] ? '' : key)) === name)
		matches++;
}
assert(matches === 1);
const prefix = typedPrefix({
	name, section: zone['.anonymous'] ? '-' : id,
	rawNetwork: zone.network, rawDevice: zone.device
});
assert(length(bytes) > length(prefix));
const mask = substr(bytes, length(prefix), length(bytes) - length(prefix) - 1);
assert((mask === '' || match(mask, /^[0-9]{0,9}[02468]$/)) && index(mask, chr(0)) < 0);
assert(bytes === prefix + mask + '\n', 'marker mismatch');
// A nonempty first line distinguishes an unset mask from a failed probe.
// The remainder is a comparison token only, never shell source.
print('mask=' + mask + '\n' + prefix);
