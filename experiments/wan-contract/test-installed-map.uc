// SPDX-License-Identifier: Apache-2.0
'use strict';
import { installedReply } from './installed-map.uc';
function equal(a, b) { assert(sprintf('%J', a) == sprintf('%J', b)); }
equal(installedReply('enable', { error: 'legacy_baseline_present' }, 'wan'),
	{ status: 0, body: { ok: false, changed: false, wan_zone: 'wan', error: 'legacy_baseline_present' } });
assert(installedReply('disable', { error: 'legacy_baseline_present' }, 'wan') === null);
assert(installedReply('enable', { error: 'legacy_baseline_present', changed: true }, 'wan') === null);
for (let action in ['enable', 'disable']) {
	for (let changed in [true, false])
		equal(installedReply(action, { changed }, '@zone[1]'),
			{ status: 0, body: { ok: true, changed, wan_zone: '@zone[1]' } });
	equal(installedReply(action, { error: 'firewall_reload_failed', rolledBack: true }, '@zone[1]'),
		{ status: 0, body: { ok: false, changed: false, wan_zone: '@zone[1]', error: 'firewall_reload_failed' } });
	equal(installedReply(action, { error: 'firewall_reload_failed', rolledBack: false }, '@zone[1]'),
		{ status: 0, body: { ok: false, changed: null, wan_zone: '@zone[1]', error: 'firewall_reload_failed' } });
	equal(installedReply(action, { error: 'firewall_reload_failed', changed: false }, '@zone[1]'),
		{ status: 0, body: { ok: false, changed: false, wan_zone: '@zone[1]', error: 'firewall_reload_failed' } });
	assert(installedReply(action, { error: 'firewall_reload_failed', changed: true }, 'wan') === null);
	equal(installedReply(action, { error: 'firewall_commit_raced' }, '@zone[1]'),
		{ status: 0, body: { ok: false, changed: false, wan_zone: '@zone[1]', error: 'firewall_commit_raced' } });
}
equal(installedReply('restore', { changed: false }, '@zone[1]'), { status: 0, body: null });
equal(installedReply('restore', { error: 'firewall_commit_raced' }, null), { status: 1, body: null });
equal(installedReply('restore', { error: 'firewall_reload_failed', rolledBack: false }, '@zone[1]'), { status: 1, body: null });
assert(installedReply('enable', { error: 'unsupported_fixture' }, '@zone[1]') === null);
equal(installedReply('disable', { changed: true, retained: true }, '@zone[1]'),
	{ status: 0, body: { ok: true, changed: true, wan_zone: '@zone[1]' } });
equal(installedReply('disable', { error: 'baseline_cleanup_failed', changed: true }, '@zone[1]'),
	{ status: 0, body: { ok: false, changed: true, wan_zone: '@zone[1]', error: 'baseline_cleanup_failed' } });
equal(installedReply('enable', { changed: true }, 'wan'),
	{ status: 0, body: { ok: true, changed: true, wan_zone: 'wan' } });
equal(installedReply('disable', { error: 'firewall_changes_pending' }, '@zone[15]'),
	{ status: 0, body: { ok: false, changed: false, wan_zone: '@zone[15]', error: 'firewall_changes_pending' } });
assert(installedReply('enable', { changed: true }, '@zone[-1]') === null);
print('PASS narrow fixture DTO mapping and unsupported-result refusal\n');
