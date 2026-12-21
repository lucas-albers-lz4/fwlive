// SPDX-License-Identifier: Apache-2.0
'use strict';

// Lab observer, scoped to a single session on one boot. Time describes
// sampled evidence only. Nothing here grants admission or drives a write.
export function observeIntent(previous, now, generation, intent) {
	if (intent === null)
		return { evidence: 'absent' };
	if (generation !== intent.generation || generation <= 0)
		return { evidence: 'unknown' };

	const same = previous?.generation === generation &&
		previous.action === intent.action && previous.last <= now;
	const first = same ? previous.first : now;
	const seconds = now - first;
	return {
		evidence: 'unconfirmed', generation, action: intent.action,
		first, last: now, seconds,
		level: seconds >= 300 ? 'possibly_stalled' :
			seconds >= 120 ? 'prolonged' :
			seconds >= 30 ? 'delayed' : 'recent'
	};
};

export function sampleIntent(previous, readGeneration, readIntent) {
	try {
		const before = readGeneration();
		const intent = readIntent();
		if (before === readGeneration())
			return observeIntent(previous, clock(true)[0], before, intent);
	} catch (e) {
		// Concurrent replacement and unreadable evidence are inconclusive.
	}
	return { evidence: 'unknown' };
};
