// SPDX-License-Identifier: Apache-2.0
'use strict';

// Run a fresh worker for every command, including downgrade controls.
import { transactFixture } from './lifecycle.uc';

let reloads = 0;
const result = transactFixture(ARGV[0], ARGV[1], () => {
	reloads++;
	return true;
});
print(sprintf('%J\n', { result, reloads }));
