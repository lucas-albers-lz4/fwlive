// SPDX-License-Identifier: Apache-2.0
'use strict';

const V2 = 'FWLIVE_WAN_LOG_BASELINE_V2\n';
const V3 = 'FWLIVE_WAN_LOG_BASELINE_V3\n';

// Host fixture only. The lifecycle holds this binding across unlocked reload.
// Pin even when no marker exists, since a new Enable always publishes V2.
export function pinFormat(binding, data) {
	const typed = data !== null && index(data, V3) === 0;
	assert(data === null || typed || index(data, V2) === 0, 'unknown marker format');
	if (exists(binding, 'typedMarker'))
		assert(binding.typedMarker === typed, 'marker format changed');
	binding.typedMarker = typed;
};

// Preserve the original intent bytes for V2. A V3 operation needs to
// remember its format across a worker exit as well as across reload.
export function intentRecord(plan, fields) {
	if (plan.binding?.typedMarker || plan.markerVersion === 3)
		fields.markerVersion = 3;
	return fields;
};
