// SPDX-License-Identifier: Apache-2.0
'use strict';

import { cursor } from 'uci';
import { readfile, rename } from 'fs';
import { toggleFixture } from './direct.uc';

const dir = ARGV[0], action = ARGV[1], scenario = ARGV[2];
assert(action == 'enable' || action == 'disable', 'unexpected action');
let injected = false;
function inject() {
	// Only reached after the adapter checks its fixture paths. A separate
	// cursor cannot see the staged log bit in the public view.
	const ctx = cursor(dir + '/config', dir + '/delta', dir + '/overrides');
	assert(ctx && ctx.load('firewall'), 'operator load failed');
	if (scenario == 'anon-reorder') {
		const expected = action == 'enable' ? '2' : '1';
		assert(ctx.get('firewall', '@zone[0]', 'log') === expected, 'private change leaked');
		assert(length(readfile(dir + '/writer/firewall')) > 0, 'callback before save');
		assert(rename(dir + '/replacement', dir + '/config/firewall'), 'cannot swap zones');
		injected = true;
		return;
	}
	const before = scenario == 'delete-pending' ? '1' : (action == 'enable' ? '2' : '3');
	assert(ctx.get('firewall', 'wide', 'log') === before, 'private change leaked');
	assert(length(readfile(dir + '/writer/firewall')) > 0, 'callback before save');
	switch (scenario) {
	case 'interleave':
		assert(ctx.set('firewall', 'local', 'input', 'REJECT') && ctx.save('firewall'), 'stage foreign option');
		break;
	case 'delete-pending':
	case 'same-option':
		assert(ctx.set('firewall', 'wide', 'log', '6') && ctx.save('firewall'), 'stage same option');
		break;
	case 'rebind':
		assert(ctx.set('firewall', 'wide', 'device', 'eth8') && ctx.commit('firewall'), 'replace device');
		break;
	case 'mask':
		assert(ctx.set('firewall', 'wide', 'log', '6') && ctx.commit('firewall'), 'replace mask');
		break;
	default:
		die('unknown injection');
	}
	injected = true;
}
const result = toggleFixture(dir, action == 'enable', scenario ? inject : null);
assert(!!scenario == injected, 'missed injection');
printf('%J\n', result);
