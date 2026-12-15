// SPDX-License-Identifier: Apache-2.0

import { poll_lines } from './poll-contract.uc';
import { planPoll as plan, recordPoll as record } from './adaptive-policy.uc';

export function planPoll(state, addresses) {
	return plan(state, poll_lines(addresses));
};

export const recordPoll = record;
