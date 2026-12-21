// SPDX-License-Identifier: Apache-2.0
'use strict';

// Fixture-only candidate, never a shipped RPC handler or package prerm.
// It cannot write the router firewall: the existing transaction enforces a
// generated private /tmp fixture and separate config, override and save dirs.
import { lstat, mkdtemp, open, readfile, rename, rmdir, unlink } from 'fs';
import { cursor } from 'uci';
import { inspectFixture } from './direct.uc';
import { transactFixture } from './lifecycle.uc';
import { installedReply } from './installed-map.uc';

function fail() { exit(1); }
const dir = ARGV[0], action = ARGV[1], mode = ARGV[2];
if (length(ARGV) != 3 || type(dir) != 'string' ||
    !match(dir, /^\/tmp\/fw1505\.[a-zA-Z0-9]{8}$/) ||
    index(['enable', 'disable', 'restore'], action) < 0 ||
    index(['ok', 'fail', 'applied', 'multi'], mode) < 0)
	fail();
// Even a root invocation is refused outside the disposable lab guest.
const board = readfile('/tmp/sysinfo/board_name');
const release = readfile('/etc/openwrt_release');
if (board !== 'qemu-standard-pc-q35-ich9-2009\n' ||
    type(release) != 'string' || !match(release, /(^|\n)DISTRIB_RELEASE='25\.12\.5'(\n|$)/))
	fail();
for (let suffix in ['', '/config', '/overrides', '/delta', '/writer']) {
	const entry = lstat(dir + suffix);
	if (entry?.type != 'directory' || entry.uid != 0 || (entry.mode & 0077))
		fail();
}
for (let suffix in ['/config/firewall', '/lock']) {
	const entry = lstat(dir + suffix);
	if (entry?.type != 'file' || entry.uid != 0 || entry.nlink != 1 || (entry.mode & 0077))
		fail();
}
// Restrict response mapping to the two-anonymous-zone fixture. Both checks
// occur before the transaction; concurrent mutations are not characterized.
const view = inspectFixture(dir);
if (view.error || view.binding.name !== 'wan' || view.binding.network !== 'wan wan6' ||
    view.binding.section !== '-')
	fail();
const ctx = cursor(dir + '/config', dir + '/delta', dir + '/overrides');
if (!ctx || !ctx.load('firewall')) fail();
const all = ctx.get_all('firewall');
if (type(all) != 'object') fail();
const zones = filter(map(keys(all), (key) => all[key]), (row) => row['.type'] == 'zone');
if (length(zones) != 2) fail();
const lan = filter(zones, (row) => row.name === 'lan' && row['.anonymous'] === true);
const wan = filter(zones, (row) => row.name === 'wan' && row['.anonymous'] === true);
if (length(lan) != 1 || length(wan) != 1 || lan[0]['.index'] >= wan[0]['.index'] ||
    wan[0]['.name'] !== view.id)
	fail();

// Single-flight lab rendezvous with the isolated fw4 worker. The worker
// publishes success only after checking the applied canary and WAN log rule.
function checkApplied(apply) {
	// The multi-writer lab variant uses a unique private directory for each
	// request and response; ordinary applied mode keeps its original files.
	const slot = mode == 'multi' ? mkdtemp(dir + '/apply.XXXXXX') : null;
	if (mode == 'multi' && !slot) return false;
	const request = slot ? slot + '/request' : dir + '/apply.request';
	const temporary = slot ? slot + '/request.new' : dir + '/apply.request.new';
	const response = slot ? slot + '/response' : dir + '/apply.response';
	if (lstat(request) || lstat(temporary) || lstat(response)) return false;
	const kind = apply ? 'apply' : 'verify';
	const file = open(temporary, 'w', 0600);
	if (!file) return false;
	const message = kind + ':' + action + '\n';
	const wrote = file.write(message) === length(message);
	const closed = file.close();
	if (!wrote || !closed || !rename(temporary, request)) return false;
	for (let i = 0; i < 1000; i++) {
		const info = lstat(response);
		if (info) {
			if (info.type != 'file' || info.uid != 0 || info.nlink != 1 || (info.mode & 0077))
				return false;
			const reply = readfile(response, 128);
			if (!unlink(response)) return false;
			if (slot && !rmdir(slot)) return false;
			return reply === 'ok:' + kind + ':' + action + '\n';
		}
		sleep(10);
	}
	return false;
}

function reloadFixture() {
	const path = dir + '/reloads';
	const info = lstat(path);
	if (info && (info.type != 'file' || info.uid != 0 || info.nlink != 1 || (info.mode & 0077)))
		return false;
	const file = open(path, 'a', 0600);
	if (!file) return false;
	const wrote = file.write('reload\n') === 7;
	const closed = file.close();
	if (!wrote || !closed) return false;
	if (mode == 'applied' || mode == 'multi') return checkApplied(true);
	return mode == 'ok';
}
let result = transactFixture(dir, action, reloadFixture);
// A no-change transaction skips reload, so independently verify the
// currently applied rule before returning a successful no-op response.
if ((mode == 'applied' || mode == 'multi') && !result?.error && result?.changed === false && !checkApplied(false))
	result = { error: 'firewall_reload_failed', changed: false };
const response = installedReply(action, result, '@zone[1]');
if (!response) fail();
if (response.body !== null)
	print(sprintf('%J', response.body));
exit(response.status);
