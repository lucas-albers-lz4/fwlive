// SPDX-License-Identifier: Apache-2.0
'use strict';

import { observeIntent, sampleIntent } from './observe-intent.uc';

const intent = { action: 'enable', generation: 3, identity: 'private' };
let seen = null;
for (let pair in [[0, 'recent'], [29, 'recent'], [30, 'delayed'],
	[119, 'delayed'], [120, 'prolonged'], [299, 'prolonged'],
	[300, 'possibly_stalled'], [3600, 'possibly_stalled']]) {
	seen = observeIntent(seen, 100 + pair[0], 3, intent);
	assert(seen.level === pair[1] && seen.seconds === pair[0]);
	assert(seen.evidence === 'unconfirmed' && !('identity' in seen));
}
assert(observeIntent(seen, 99, 3, intent).seconds === 0);
assert(observeIntent(seen, 3701, 3, { action: 'disable', generation: 3 }).seconds === 0);
assert(observeIntent(seen, 3701, 4, { action: 'enable', generation: 4 }).seconds === 0);
assert(observeIntent(seen, 3701, 4, intent).evidence === 'unknown');
const absent = sampleIntent(seen, () => 3, () => null);
assert(absent.evidence === 'absent' && !('level' in absent));
assert(sampleIntent(absent, () => 3, () => intent).seconds === 0);
let n = 3;
const raced = sampleIntent(seen, () => n++, () => intent);
assert(raced.evidence === 'unknown');
assert(sampleIntent(raced, () => 3, () => intent).seconds === 0);
assert(sampleIntent(seen, () => 3, () => die('read')).evidence === 'unknown');
print('PASS observation thresholds, reset, absence, concurrent and failed reads\n');
