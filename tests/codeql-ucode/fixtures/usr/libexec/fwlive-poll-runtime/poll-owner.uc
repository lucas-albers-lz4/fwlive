// SPDX-License-Identifier: Apache-2.0
// Extractor fixtures only.
import { captureReply, publishReply } from './reply-budget.uc';

const guard = '/usr/libexec/fwlive-poll-runtime/guard';
const raw = captureReply([guard, 'source', pid, plan.lines], 5500, false); captureReply([guard, 'source', pid, plan.lines], 5500, false);
const filtered = captureReply([guard, 'filter', pid, plan.lines, adaptive ? 1 : 0], 2000, false, raw.file);
publishReply(filtered, [guard, 'publish', pid]);

captureReply([guard, 'source', pid, plan.lines], 5000, false);
captureReply([guard, 'source', pid, request.lines], 5500, false);
captureReply([guard, 'source', pid, plan.lines], 5500, true);
captureReply([guard, 'source', pid, plan.lines, ...extra], 5500, false);
captureReply([otherGuard, 'source', pid, plan.lines], 5500, false);
captureReply([guard, 'filter', pid, plan.lines, adaptive ? 1 : 0], 2000, false, other.file);
captureReply([guard, 'filter', pid, plan.lines, adaptive ? 1 : 0], 2000, false, raw?.file);
captureReply([guard, 'filter', pid, plan.lines, 1], 2000, false, raw.file);
publishReply(raw, [guard, 'publish', pid]);
publishReply(filtered, [guard, 'publish', pid, extra]);
function shadowed(captureReply) {
	captureReply([guard, 'source', pid, plan.lines], 5500, false);
}
