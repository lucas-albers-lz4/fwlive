// SPDX-License-Identifier: Apache-2.0
'use strict';

import { lstat, readfile } from 'fs';
import { cursor } from 'uci';
import { wanSelection, loggerReadiness } from '../fwlive-logging-status.uc';
import { validZoneSelector } from './installed-map.uc';

// The status stamp alone cannot detect a same-size in-place edit. Compare
// the full configuration around selection and the writer's independent read.
// Leave overrides and operator deltas to the existing capture and lock path.
function snapshot(paths) {
	const file = lstat(paths.config + '/firewall');
	const delta = lstat(paths.observer + '/firewall');
	if (lstat(paths.overrides + '/firewall') || (delta && (delta.type != 'file' || delta.size)) ||
	    file?.type != 'file' || file.size <= 0 || file.size > 256 * 1024)
		return null;
	const data = readfile(paths.config + '/firewall', file.size + 1);
	return type(data) == 'string' && length(data) === file.size && index(data, chr(0)) < 0 ? data : null;
}

export function captureToggle(action, paths, checkIdentity, proc) {
	const before = snapshot(paths);
	if (before === null)
		return null;
	const ctx = cursor(paths.config, paths.observer, paths.overrides);
	if (!ctx?.load('firewall'))
		return null;
	const selection = wanSelection(ctx, true);
	if (!selection)
		return null;
	const zone = selection.zone, section = selection.section;
	const failure = { ok: false, changed: false, wan_zone: zone };
	if (!section)
		return { body: { ...failure, error: 'no_wan_zone', wan_zone_candidates: selection.candidates } };
	if (!validZoneSelector(zone))
		return null;
	if (action === 'enable') {
		const ready = loggerReadiness(proc, true);
		if (!ready)
			return null;
		if (!ready.ipv4 || !ready.ipv6)
			return { body: { ...failure, error: 'nf_log_missing' } };
	}

	// The transaction reselects under lock. Pin all non-log fields but
	// allow a concurrent toggle to change the mask while this call waits.
	const id = section['.name'];
	const value = (v) => type(v) == 'array' ? join(' ', v) : (v ?? '');
	const expected = {
		id, name: section.name ?? zone, network: value(section.network),
		device: value(section.device), section: section['.anonymous'] ? '-' : id
	};
	delete section.log;
	const identity = checkIdentity(expected);
	if (snapshot(paths) !== before || (identity && identity !== sprintf('%J', section)))
		return { body: { ...failure, error: 'wan_zone_identity_changed' } };
	if (!identity || length(sprintf('%J', identity)) >= 16384)
		return null;
	return { zone, expected: { ...expected, identity } };
};
