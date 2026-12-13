// SPDX-License-Identifier: Apache-2.0
'use strict';

import { createDispatcher as createLive } from './dispatch.uc';
import { sharedFeedback } from './shared-feedback.uc';

// The harness supplies the private directory at installation.
export function createDispatcher(defer, render, ticks, window, _feedback, armDeadline) {
	return createLive(defer, render, ticks, window, sharedFeedback('@WORK@'), armDeadline);
};
