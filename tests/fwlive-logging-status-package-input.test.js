'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { execFileSync } = require('./lib/child-process-timeout');
const { firewallBytes, deltaBytes } = require('./fixtures/fwlive-logging-status-large');

// The private pair has a larger read budget and returns both the stamp
// and the combined size. Keep the public contract as the default.
const owner = process.argv[2] === '--owner';
if (owner) assert.ok(process.env.FWLIVE_STATUS_PACKAGE_MODULE);
const [ucode = 'ucode', ...flags] = process.argv.slice(owner ? 3 : 2);
const source = path.resolve(process.env.FWLIVE_STATUS_PACKAGE_MODULE ??
	path.join(__dirname, '../openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging-status.uc'));
const LIMIT = (owner ? 512 : 256) * 1024;
const DELTA_BYTES = 8192;

function inputs(t, { base, overlay, delta } = {}) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'fwlive-status-package-input-'));
	t.after(() => fs.rmSync(work, { recursive: true, force: true }));
	const paths = {};
	for (const [name, value] of Object.entries({ base, overlay, delta })) {
		paths[name] = path.join(work, name);
		if (typeof value === 'string')
			fs.writeFileSync(paths[name], value);
	}
	const driver = path.join(work, 'check.uc');
	fs.writeFileSync(driver, `
import { stdin } from 'fs';
import { ${owner ? 'firewallInputSnapshot' : 'firewallInputStamp'} } from ${JSON.stringify(source)};
const paths = json(stdin.read('all'));
printf('%J\\n', ${owner ? 'firewallInputSnapshot(paths, 524288)' : 'firewallInputStamp(paths)'});
`);
	function stamp() {
		const value = JSON.parse(execFileSync(ucode, [...flags, driver], {
			input: JSON.stringify(paths),
			encoding: 'utf8',
			env: { ...process.env, LC_ALL: 'C' }
		}));
		if (!owner || value === null) return value;
		const effective = fs.existsSync(paths.overlay) ? paths.overlay : paths.base;
		const saved = fs.existsSync(paths.delta) ? fs.statSync(paths.delta).size : 0;
		assert.equal(value.bytes, fs.statSync(effective).size + saved);
		return value.stamp;
	}
	return { paths, stamp };
}

test(`effective base-plus-delta cap accepts exactly ${LIMIT / 1024} KiB and rejects one byte more`, t => {
	const { paths, stamp } = inputs(t, {
		base: firewallBytes(LIMIT - DELTA_BYTES),
		delta: deltaBytes(DELTA_BYTES)
	});
	const accepted = stamp();
	assert.equal(typeof accepted, 'string');
	assert.ok(accepted.length);
	assert.equal(stamp(), accepted, 'unchanged input stamp must be stable');
	fs.appendFileSync(paths.base, '\n');
	assert.equal(stamp(), null);
});

test('a preferred UCI overlay replaces base bytes in the cap', t => {
	const { paths, stamp } = inputs(t, {
		base: firewallBytes(LIMIT + 1),
		overlay: firewallBytes(LIMIT - DELTA_BYTES),
		delta: deltaBytes(DELTA_BYTES)
	});
	assert.equal(typeof stamp(), 'string');
	fs.appendFileSync(paths.delta, '\n');
	assert.equal(stamp(), null);
	fs.unlinkSync(paths.delta);
	assert.equal(typeof stamp(), 'string');
	fs.unlinkSync(paths.overlay);
	assert.equal(stamp(), null, 'oversized base must be rejected when the preferred overlay is absent');
});

test('missing sources and nonregular files cannot masquerade as a valid configuration', t => {
	const { paths, stamp } = inputs(t);
	assert.equal(stamp(), null);
	fs.writeFileSync(paths.overlay, firewallBytes(2048));
	assert.equal(typeof stamp(), 'string', 'a complete preferred overlay requires no base');
	fs.mkdirSync(paths.delta);
	assert.equal(stamp(), null, 'reject a nonregular saved delta');
	fs.rmdirSync(paths.delta);
	fs.unlinkSync(paths.overlay);
	fs.writeFileSync(paths.base, firewallBytes(2048));
	fs.mkdirSync(paths.overlay);
	assert.equal(stamp(), null, 'reject a nonregular preferred overlay rather than silently reading the base');
});

test('replacing an input with a same-size regular file changes its stamp', t => {
	const config = firewallBytes(2048);
	const { paths, stamp } = inputs(t, { base: config });
	const before = stamp();
	assert.equal(typeof before, 'string');
	const replacement = paths.base + '.replacement';
	fs.writeFileSync(replacement, config);
	fs.renameSync(replacement, paths.base);
	const after = stamp();
	assert.equal(typeof after, 'string');
	assert.notEqual(after, before);
});
