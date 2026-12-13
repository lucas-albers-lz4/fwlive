// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host fixture only. Synthetic grants and local fixture data, never a live bus.
import { stdin, stderr, readfile, open } from 'fs';
import { centiseconds, elapsedMilliseconds } from './dispatch.uc';
import { sharedFeedback } from './shared-feedback.uc';
import { pollOnce } from './adapter.uc';
import { createClassifier } from '../ucode-rpcd/classifier.uc';

const spec = json(readfile(ARGV[0]));
// Only the host harness selects the state directory, timing and mode.
const mode = ARGV[2];
assert(length(ARGV) == 2 || (mode == '--disabled' && length(ARGV) == 3) ||
       (mode == '--shared' && length(ARGV) == 5 && match(ARGV[4], /^(measured|none|[0-9]{1,8})$/)),
       'invalid host fixture arguments');
const feedback = mode == '--shared' ? sharedFeedback(ARGV[3]) : null;
const measured = mode == '--shared' && ARGV[4] == 'measured';
let fixture, plan, started;
const fixtureSid = '11111111111111111111111111111111';
const result = pollOnce(stdin, fixtureSid,
	(grant) => ({ access: grant.ubus_rpc_session === fixtureSid }),
	(selected) => {
		plan = selected;
		if (measured)
			started = centiseconds();
		fixture = open(ARGV[1], 'r');
		return fixture;
	},
	(observe) => createClassifier(spec, observe), feedback ? feedback.snapshot() : null, mode == '--disabled');
// Include the renderer's serialized size check, exclude close and publication.
const ended = measured && !result.error ? centiseconds() : null;
if (fixture)
	fixture.close();
if (feedback && !result.error) {
	const elapsed = measured ? elapsedMilliseconds(started, ended) :
	                ARGV[4] == 'none' ? null : int(ARGV[4], 10);
	stderr.write(feedback.complete(plan, elapsed) + '\n');
}
printf('%J', result);
