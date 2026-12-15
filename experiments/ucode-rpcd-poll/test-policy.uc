// SPDX-License-Identifier: Apache-2.0
'use strict';

import { readfile } from 'fs';
import { planPoll, recordPoll } from './adaptive.uc';

// Older summaries can have no estimated recovery size until the next
// representative sample. A missing estimate must still allow growth.
const initial = { duration_ms: 900, limit: 250, bucket: 'hot', shed: 1, completed_cs: 1, recovery_limit: 0 };
assert(recordPoll(initial, planPoll(initial, [2000]), 50).limit === 500);

// Replay the same start/completion order independently of the shell.
// Compare every intermediate state, even if a later poll resets the cap.
let state = null, pending;
for (let line in split(trim(readfile(ARGV[0])), '\n')) {
	const args = split(line, ' ');
	if (args[0] == 'reset') {
		state = null;
		pending = null;
	} else if (args[0] == 'finish') {
		assert(pending != null);
		state = recordPoll(state, pending, int(args[1]));
		pending = null;
	} else {
		const plan = planPoll(state, [int(args[0])]);
		printf('%d %d %d\n', plan.lines, plan.shed, plan.cap);
		if (args[1] == 'defer') {
			assert(pending == null);
			pending = plan;
		} else {
			state = recordPoll(state, plan, args[1] == 'fail' ? null : int(args[1]));
		}
	}
	printf('%J\n', state);
}
assert(pending == null);
