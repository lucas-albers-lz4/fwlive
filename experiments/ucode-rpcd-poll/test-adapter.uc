// SPDX-License-Identifier: Apache-2.0
'use strict';

import { pollOnce, REQUEST_BYTES } from './adapter.uc';
import { createClassifier } from '../ucode-rpcd/classifier.uc';
import { readfile } from 'fs';

const spec = json(readfile(ARGV[0]));
const sid = '11111111111111111111111111111111';
const bodySid = '22222222222222222222222222222222';
const request = sprintf('%J', { ubus_rpc_session: bodySid, addresses: ['500'] });
const packet = 'fw4: DROP IN=wan SRC=192.0.2.1 DST=198.51.100.2 PROTO=TCP ';
const batch = { log: [{ msg: packet, id: 0 }, { msg: 'other' }] };
function stream(raw) {
	let offset = 0;
	return { read: function(n) {
		const part = substr(raw, offset, min(n, 997));
		offset += length(part);
		return part;
	} };
}

let checks, opened, saved;
function run(input, deny, data, state) {
	checks = [];
	opened = 0;
	saved = null;
	return pollOnce(input, sid, (grant) => {
		push(checks, grant);
		return { access: grant.object != deny };
	}, (plan) => {
		opened++;
		saved = plan;
		return data;
	}, (observe) => createClassifier(spec, observe), state);
}

for (let raw in ['', '[]', '{}{}', 'null', request + chr(0), request + sprintf('%016384d', 0)]) {
	const reply = run(stream(raw));
	assert(reply.error == 'poll_invalid_request' && !length(checks) && !opened, 'reject before access');
}
let parts = [request, null];
assert(run({read: () => shift(parts)}).error == 'poll_invalid_request' && !length(checks), 'failed request read');
let consumed = 0;
const oversized = run({read: function(n) {
	consumed += n;
	return substr(sprintf('%04096d', 0), 0, n);
}});
assert(oversized.error == 'poll_invalid_request' && consumed == REQUEST_BYTES + 1, 'one byte past request cap');
const missing = pollOnce(stream(request), null, () => { push(checks, 1); }, () => { opened++; });
assert(missing.error == 'poll_access_denied' && !length(checks) && !opened, 'body cannot supply a session');
const mismatch = pollOnce(stream(request), sid, (grant) => ({ access: grant.ubus_rpc_session === bodySid }),
                          () => { opened++; });
assert(mismatch.error == 'poll_access_denied' && !opened, 'body cannot override trusted session');
const unavailable = pollOnce(stream(request), sid, () => null, () => { opened++; });
assert(unavailable.error == 'poll_auth_unavailable' && !opened, 'missing permission answer');
for (let deny in ['fwlive', 'log']) {
	const reply = run(stream(request), deny);
	assert(reply.error == 'poll_access_denied' && !opened, 'deny before opening log');
	assert(length(checks) == (deny == 'log' ? 2 : 1), 'stop at first refusal');
}
const hot = { limit: 250, bucket: 'hot' };
const result = run(stream(request), null, stream(sprintf('%J', batch)), hot);
assert(length(checks) == 2 && checks[0].object == 'fwlive' && checks[0]['function'] == 'poll' &&
       checks[1].object == 'log' && checks[1]['function'] == 'read' &&
       checks[0].ubus_rpc_session === sid && checks[1].ubus_rpc_session === sid, 'two grants, one session');
assert(opened == 1 && saved.lines == 250 && saved.requested == 500 && saved.cap == 250, 'retain plan');
assert(result.shed.level == 'hot' && result.effective_limit == 250 && result.truncated == 1 &&
       result.messages_received == 2 && length(result.log) == 1 && result.log[0].id === 0 &&
       result.summary.top_drops[0].count == 1 && !('ubus_rpc_session' in result), 'bounded hot sample');
for (let data in [null, stream('{'), stream('{"log":[]}' + chr(0)), stream(sprintf('%J', {log:[{msg:packet},null]}))]) {
	const reply = run(stream(request), null, data, hot);
	assert(reply.error == 'poll_read_failed' && !length(reply.log) && !('messages_received' in reply),
	       'no partial results or feedback on bad reads');
}

print('PASS bounded poll request, authorization order, adaptive snapshot and read failures\n');
