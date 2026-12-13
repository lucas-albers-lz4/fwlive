// SPDX-License-Identifier: Apache-2.0
import { captureReply, publishReply } from './reply-budget.uc';

if (length(ARGV) != 1 || !match(ARGV[0], /^[0-9]{1,4}$/))
	exit(1);
const lines = int(ARGV[0]);
if (lines < 1 || lines > 2000)
	exit(1);

const reply = captureReply([
	'/bin/ubus', '-t', '5', 'call', 'log', 'read',
	sprintf('%J', { lines, stream: false })
], 5500, false);
if (!reply || !publishReply(reply))
	exit(1);
