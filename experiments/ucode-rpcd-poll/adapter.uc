// SPDX-License-Identifier: Apache-2.0
'use strict';

import { authorize_poll, poll_lines, read_poll_bytes } from './poll-contract.uc';
import { planPoll } from './adaptive.uc';
import { renderSample } from './render.uc';

export const REQUEST_BYTES = 16384;

function readObject(stream, limit) {
	const raw = read_poll_bytes(stream, limit);
	if (raw === null || index(raw, chr(0)) >= 0)
		return null;
	try {
		const value = json(raw);
		if (type(value) == 'object')
			return value;
	} catch (e) {}
	return null;
}

// Only the caller supplies the trusted session. Ignore any body session.
// The caller owns both streams, the grant checker and the state snapshot.
// Keep the plan with the read, outside the reply, for eventual feedback.
export function pollOnce(input, trustedSid, checkAccess, openLog, classify, state, disabled) {
	const request = readObject(input, REQUEST_BYTES);
	if (!request)
		return { log: [], error: 'poll_invalid_request' };

	const error = authorize_poll(trustedSid, checkAccess);
	if (error)
		return { log: [], error };

	const plan = planPoll(disabled ? null : state, request.addresses);
	if (disabled)
		plan.disabled = true;
	plan.requested = poll_lines(request.addresses);
	try {
		const batch = readObject(openLog(plan));
		if (batch) {
			const sample = renderSample(batch, true, classify, plan);
			if (sample.error)
				return { log: [], error: sample.error };
			return sample;
		}
	} catch (e) {}
	return { log: [], error: 'poll_read_failed' };
};
