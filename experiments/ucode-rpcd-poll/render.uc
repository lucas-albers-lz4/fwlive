// SPDX-License-Identifier: Apache-2.0
'use strict';

import { select_rows } from './poll-contract.uc';
import { createSummary } from './summary.uc';
import { WINDOW } from './dispatch.uc';

const MAX_REPLY_BYTES = 65536;

// The limit covers the JSON payload, excluding the outer RPC envelope.
// Never emit an incomplete batch as a successful poll.
export function renderSample(reply, full, classifier, plan) {
	const summary = full ? createSummary() : null;
	const sample = select_rows(reply, plan ? plan.lines : WINDOW, classifier(summary?.add));
	if (sample === null)
		return { error: 'poll_read_failed' };
	if (!full)
		return { count: sample.messages_received, firewall: length(sample.log) };
	if (length(sample.log))
		sample.summary = summary.finish();
	// Include adaptive fields in the serialized budget.
	if (plan?.disabled)
		sample.adaptive = 0;
	else if (plan) {
		sample.adaptive = 1;
		sample.effective_limit = plan.lines;
		sample.truncated = plan.shed || plan.lines < plan.requested ? 1 : 0;
		if (plan.shed)
			sample.shed = { level: 'hot', limit: plan.lines };
	}
	if (length(sprintf('%J', sample)) > MAX_REPLY_BYTES)
		return { error: 'poll_reply_too_large' };
	return sample;
};
