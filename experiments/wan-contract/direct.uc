// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host fixture only. Each transaction has exclusive use of the writer
// savedir. The operator savedir represents the normal shared staging area.
import { lstat, readfile } from 'fs';
import { cursor } from 'uci';

export function checkFixture(dir) {
	assert(type(dir) == 'string' && match(dir, /^\/tmp\/fw1505\.[a-zA-Z0-9]{8}$/), 'expected generated fixture');
	for (let suffix in ['', '/config', '/overrides', '/delta', '/writer']) {
		const info = lstat(dir + suffix);
		assert(info?.type == 'directory' && !(info.mode & 077), 'expected private directory');
	}
	// Some libuci builds keep their default delta path when a savedir is set.
	assert(!lstat('/tmp/.uci/firewall') && !lstat('/var/run/uci/firewall') &&
	       !lstat(dir + '/overrides/firewall'), 'unexpected default or override');
	const config = lstat(dir + '/config/firewall');
	assert(config?.type == 'file' && config.nlink == 1 && config.size > 0 && config.size <= 4096,
	       'expected small private firewall fixture');
	for (let suffix in ['/delta/firewall', '/writer/firewall']) {
		const info = lstat(dir + suffix);
		assert(!info || (info.type == 'file' && info.nlink == 1), 'unexpected delta path');
	}
};

function load(dir, savedir) {
	checkFixture(dir);
	const ctx = cursor(dir + '/config', dir + savedir, dir + '/overrides');
	assert(ctx && ctx.load('firewall'), 'cannot load private firewall');
	return ctx;
}

function pending(dir, ctx) {
	const changes = ctx.changes('firewall');
	// An unparsed delta must also block the request.
	return type(changes) != 'object' || length(keys(changes)) || lstat(dir + '/delta/firewall')?.size;
}

function mask(ctx) {
	const all = ctx.get_all('firewall');
	const wan = all?.wide, lan = all?.local;
	if (type(all) != 'object' || length(keys(all)) != 2 ||
	    wan?.['.type'] !== 'zone' || wan['.anonymous'] !== false || wan['.index'] !== 0 ||
	    wan.name !== 'wan' || wan.device !== 'eth9' || type(wan.network) != 'array' ||
	    length(wan.network) != 1 || wan.network[0] !== 'wan' ||
	    lan?.['.type'] !== 'zone' || lan['.anonymous'] !== false || lan['.index'] !== 1 ||
	    lan.name !== 'lan' || type(lan.network) != 'array' || length(lan.network) != 1 ||
	    lan.network[0] !== 'lan' || type(wan.log) != 'string' || !match(wan.log, /^[2-7]$/))
		return null;
	return int(wan.log, 10);
}

function configBytes(dir) {
	const raw = readfile(dir + '/config/firewall', 4097);
	assert(type(raw) == 'string' && length(raw) > 0 && length(raw) <= 4096 &&
	       index(raw, chr(0)) < 0, 'unexpected firewall data');
	return raw;
}

// No cursor escapes this synchronous transaction. Lifecycle callers
// re-read the fixture under the lock after an unlocked reload.
export function inspectFixture(dir) {
	const observer = load(dir, '/delta');
	if (pending(dir, observer))
		return { error: 'firewall_changes_pending' };
	const previous = mask(observer);
	if (previous === null)
		return { error: 'unsupported_fixture' };
	const original = configBytes(dir);
	const writer = load(dir, '/writer');
	const initial = writer.changes('firewall');
	if (lstat(dir + '/writer/firewall')?.size || type(initial) != 'object' || length(keys(initial)))
		return { error: 'writer_not_empty' };
	if (mask(writer) !== previous)
		return { error: 'wan_zone_identity_changed' };
	return { previous, original, writer };
};

// afterStage is a synchronous test callback. It receives no cursor or path.
export function toggleFixture(dir, enable, afterStage, expectedMask) {
	assert(type(enable) == 'bool', 'expected boolean toggle');
	const view = inspectFixture(dir);
	if (view.error)
		return view;
	const previous = view.previous, original = view.original, writer = view.writer;
	if (expectedMask != null && expectedMask !== previous)
		return { error: 'wan_zone_identity_changed' };
	const target = enable ? (previous | 1) : (previous & ~1);
	if (target == previous)
		return { changed: false };

	assert(writer.set('firewall', 'wide', 'log', '' + target) && writer.save('firewall'), 'stage failed');
	if (afterStage)
		afterStage();

	// Check the actual saved delta, not the writer's cached view. Never
	// revert or commit an ambiguous delta, even in the private savedir.
	const staged = load(dir, '/writer');
	const expected = { firewall: [['set', 'wide', 'log', '' + target]] };
	if (sprintf('%J', staged.changes('firewall')) !== sprintf('%J', expected) ||
	    readfile(dir + '/writer/firewall', 128) !== sprintf("firewall.wide.log='%d'\n", target))
		return { error: 'unexpected_writer_delta' };

	const fresh = load(dir, '/delta');
	let error;
	if (pending(dir, fresh))
		error = 'firewall_changes_pending';
	else if (mask(fresh) !== previous || mask(staged) !== target || configBytes(dir) !== original)
		error = 'wan_zone_identity_changed';
	if (error) {
		// Package-wide revert is confined to our exclusive scratch savedir.
		assert(staged.revert('firewall') && !lstat(dir + '/writer/firewall')?.size, 'discard failed');
		return { error };
	}

	// Libuci cannot make the last check and commit an atomic comparison.
	assert(staged.commit('firewall'), 'commit failed');
	const verified = load(dir, '/delta');
	if (pending(dir, verified) || mask(verified) !== target || lstat(dir + '/writer/firewall')?.size)
		return { error: 'commit_unverified' };
	return { changed: true };
};
