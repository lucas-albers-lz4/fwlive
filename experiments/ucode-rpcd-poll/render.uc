// SPDX-License-Identifier: Apache-2.0
'use strict';

import { select_rows } from './poll-contract.uc';
import { createSummary } from './summary.uc';
import { WINDOW } from './dispatch.uc';

const MAX_REPLY_BYTES = 65536;

// The limit covers the JSON payload, excluding the outer RPC envelope.
// Never emit an incomplete batch as a successful poll.
export function renderSample(reply, full, classifier) {
	const summary = full ? createSummary() : null;
	const sample = select_rows(reply, WINDOW, classifier(summary?.add));
	if (sample === null)
		return { error: 'poll_read_failed' };
	if (!full)
		return { count: sample.messages_received, firewall: length(sample.log) };
	if (length(sample.log))
		sample.summary = summary.finish();
	if (length(sprintf('%J', sample)) > MAX_REPLY_BYTES)
		return { error: 'poll_reply_too_large' };
	return sample;
};
