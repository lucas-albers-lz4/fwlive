// SPDX-License-Identifier: Apache-2.0
'use strict';

import { readfile } from 'fs';
import { createClassifier } from '../ucode-rpcd/classifier.uc';
import { renderSample } from './render.uc';

const spec = json(readfile(ARGV[0]));
const classify = (observe) => createClassifier(spec, observe);
const packet = 'fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP ';
const sample = { log: [
	{ id: 3, msg: packet, extra: 'omit' },
	{ id: 4, msg: 'dnsmasq: unrelated', detail: { msg: packet } },
	{ id: 5, msg: packet }
] };
const counts = renderSample(sample, false, classify);
assert(length(keys(counts)) == 2 && counts.count == 3 && counts.firewall == 2, 'counts only');
for (let i = 0; i < 2; i++) {
	const full = renderSample(sample, true, classify);
	assert(full.messages_received == 3 && length(full.log) == 2, 'filtered window');
	assert(full.log[0].id == 3 && full.log[1].id == 5 && !('extra' in full.log[0]), 'ordered projection');
	assert(full.summary.top_drops[0].count == 2, 'summary state is per request');
}
const empty = renderSample({log:[]}, true, classify);
assert(empty.messages_received == 0 && !length(empty.log) && !('summary' in empty), 'healthy empty');
assert(renderSample({log:[{msg:packet}, null]}, true, classify).error == 'poll_read_failed', 'no partial batch');

// Quotes expand in JSON. Keep every message below the per-row limit and
// calculate the last padding field using the actual serialized response.
const rows = [];
const quotes = replace(sprintf('%0915d', 0), /0/g, '"');
for (let i = 0; i < 34; i++)
	push(rows, {msg:packet + quotes});
const last = {msg:packet};
push(rows, last);
const initial = renderSample({log:rows}, true, classify);
assert(!initial.error, 'padding fixture starts below reply cap');
let room = 65536 - length(sprintf('%J', initial));
assert(room > 0 && room + length(packet) < 1024, 'enough room to exercise both sides');
last.msg += substr(sprintf('%01024d', 0), 0, room);
assert(length(sprintf('%J', renderSample({log:rows}, true, classify))) == 65536, 'exact budget');
const plan = { lines: 50, requested: 50, shed: 0 };
assert(renderSample({log:rows}, true, classify, plan).error == 'poll_reply_too_large',
       'adaptive metadata is inside the budget');
last.msg += 'x';
assert(renderSample({log:rows}, true, classify).error == 'poll_reply_too_large', 'budget plus one');
while (length(rows) < 51)
	push(rows, {msg:packet});
assert(renderSample({log:rows}, false, classify).error == 'poll_read_failed', 'fixed 50-row limit');
print('PASS native full and count reply validation and byte limits\n');
