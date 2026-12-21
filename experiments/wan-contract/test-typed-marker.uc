// SPDX-License-Identifier: Apache-2.0
'use strict';

// Run a fresh worker for every command, including downgrade controls.
import { rename } from 'fs';
import { transactFixture } from './lifecycle.uc';

let reloads = 0;
const result = transactFixture(ARGV[0], ARGV[1], () => {
	reloads++;
	if (ARGV[2] === 'swap')
		assert(rename(ARGV[0] + '/replacement', ARGV[0] + '/baseline'));
	return ARGV[2] !== 'fail';
});
print(sprintf('%J\n', { result, reloads }));
