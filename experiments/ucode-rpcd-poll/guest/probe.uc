// SPDX-License-Identifier: Apache-2.0
'use strict';

import { sharedFeedback } from './shared-feedback.uc';
import { planPoll } from './adaptive.uc';

const feedback = sharedFeedback(ARGV[0]);
const state = feedback.snapshot();
assert(state && state.duration_ms % 10 == 0, 'expected measured feedback');
if (ARGV[1] == 'seed') {
	const plan = planPoll(state, [25]);
	assert(plan.lines == 25 && feedback.complete(plan, 901) == 'published', 'seed failed');
	const hot = feedback.snapshot();
	assert(hot.duration_ms == 901 && hot.limit == 25 && hot.bucket == 'hot', 'missing hot state');
} else {
	assert(ARGV[1] == 'published' && state.limit <= 25, 'unexpected post-restart state');
	printf('Measured logd sample %d ms, next cap %d rows\n', state.duration_ms, state.limit);
}
