// SPDX-License-Identifier: Apache-2.0
'use strict';

// Run beside the copied view harness. The replies come from the private
// dispatcher test, including real commits with deliberately lost results.
const assert = require('node:assert/strict');
const { createFwliveView } = require('./lib/load-fwlive-view');

async function exercise(action, mode, reply, statusFails) {
	const enable = action === 'enable';
	const previous = !enable;
	const calls = [];
	const method = action + '_wan_logging';
	const h = createFwliveView({
		rpcMocks: {
			['fwlive.' + method]: async () => {
				calls.push(method);
				return reply;
			},
			'fwlive.logging_status': async () => {
				calls.push('status');
				if (statusFails) throw new Error('status unavailable');
				return { wan_log: mode === 'lost' ? enable : previous };
			}
		}
	});
	const view = h.view;
	view.loggingStatus = { wan_log: previous };
	view.updateBackendUi = view.updateEmptyStateUi = view.updateLoggingToolbarUi = () => {};
	if (enable) await view.handleEnableLogging();
	else await view.handleDisableLogging();

	const refused = mode === 'missing' || mode === 'capture';
	assert.equal(
		String(view.loggingNotice),
		refused
			? 'The router could not start the WAN logging change.'
			: 'WAN logging may have changed. Check the current logging status before trying again.'
	);
	assert.deepEqual(calls, [method, 'status']);
	assert.equal(view.loggingStatus.wan_log, !statusFails && mode === 'lost' ? enable : previous);
	assert.equal(view.loggingNoticeFail, true);
	assert.equal(view.loggingBusy, false);
	assert.equal(h.localStorage.getItem('fwlive-logging-consent-v1'), null);
}

async function main() {
	const cases = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));
	for (const action of ['enable', 'disable']) {
		cases.push([action, 'legacy', { ok: false, changed: false, error: 'rollback_tracking_failed' }]);
	}
	for (const [action, mode, reply] of cases) {
		await exercise(action, mode, reply, false);
		await exercise(action, mode, reply, true);
	}
	console.log('PASS LuCI notices, single refresh and no retry (' + cases.length * 2 + ' cases)');
}

main().catch(error => {
	console.error(error);
	process.exitCode = 1;
});
