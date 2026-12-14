// SPDX-License-Identifier: Apache-2.0
'use strict';

// Fixture-only candidate, never a shipped RPC handler or package prerm.
// It cannot write the router firewall: the existing transaction enforces a
// generated private /tmp fixture and separate config, override and save dirs.
import { lstat, open, readfile } from 'fs';
import { cursor } from 'uci';
import { inspectFixture } from './direct.uc';
import { transactFixture } from './lifecycle.uc';
import { installedReply } from './installed-map.uc';

function fail() { exit(1); }
const dir = ARGV[0], action = ARGV[1], mode = ARGV[2];
if (length(ARGV) != 3 || type(dir) != 'string' ||
    !match(dir, /^\/tmp\/fw1505\.[a-zA-Z0-9]{8}$/) ||
    index(['enable', 'disable', 'restore'], action) < 0 ||
    index(['ok', 'fail'], mode) < 0)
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

function reloadFixture() {
	const path = dir + '/reloads';
	const info = lstat(path);
	if (info && (info.type != 'file' || info.uid != 0 || info.nlink != 1 || (info.mode & 0077)))
		return false;
	const file = open(path, 'a', 0600);
	if (!file) return false;
	const wrote = file.write('reload\n') === 7;
	const closed = file.close();
	return wrote && closed && mode == 'ok';
}
const result = transactFixture(dir, action, reloadFixture);
const response = installedReply(action, result, '@zone[1]');
if (!response) fail();
if (response.body !== null)
	print(sprintf('%J', response.body));
exit(response.status);
