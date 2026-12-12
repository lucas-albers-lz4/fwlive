// SPDX-License-Identifier: Apache-2.0

import { stdin } from 'fs';
import { authorize_poll, poll_lines, logd_rows, read_poll_bytes, classifier_input, classifier_reply } from './poll-contract.uc';

const sid = '0123456789abcdef0123456789abcdef';
const other_sid = 'fedcba9876543210fedcba9876543210';
const allowed = { access: true };
const denied = { access: false };

for (let test in [
	[null, 50], [[], 50], [{ '1': '12' }, 50], [[true], 50], [[{}], 50],
	[[12], 12], [[12.5], 50], [[-1], 50], [[0], 50], [[1], 1],
	[['-1'], 50], [['0'], 50], [['000'], 50], [['000120'], 120],
	[['008'], 8], [['2000'], 2000], [['2001'], 2000], [[900000], 2000],
	[['99999999999999999999999999999999'], 2000], [['１２'], 50],
	[['1e2'], 50], [['20' + chr(0) + '0'], 50], [['1\n'], 50], [[' 1'], 50], [['1', '999'], 1]
])
	assert(poll_lines(test[0]) === test[1], 'line clamp');

for (let invalid_sid in [null, 10, '', substr(sid, 1), 'a' + chr(0) + substr(sid, 2), uc(sid), '00000000000000000000000000000000']) {
	assert(authorize_poll(invalid_sid, () => die('invalid session reached access lookup')) ==
	       'poll_access_denied', 'invalid session');
}

function check_grants(session, poll_grant, log_grant, expected, expected_calls) {
	const calls = [];
	const actual = authorize_poll(session, expect => {
		push(calls, expect);
		return expect.object == 'fwlive' ? poll_grant : log_grant;
	});
	assert(actual === expected && length(calls) == expected_calls, 'ACL result or short circuit');
	for (let i = 0; i < length(calls); i++) {
		const request = calls[i];
		assert(request.ubus_rpc_session === session && request.scope === 'ubus' &&
		       request.object === ['fwlive', 'log'][i] &&
		       request['function'] === ['poll', 'read'][i], 'ACL query or session mismatch');
	}
}

check_grants(sid, allowed, allowed, null, 2);
check_grants(sid, allowed, denied, 'poll_access_denied', 2);
check_grants(other_sid, denied, allowed, 'poll_access_denied', 1);
check_grants(sid, denied, denied, 'poll_access_denied', 1);
for (let invalid_reply in [null, false, { access: 1 }, { access: 'true' }, {}]) {
	check_grants(sid, invalid_reply, allowed, 'poll_auth_unavailable', 1);
	check_grants(sid, allowed, invalid_reply, 'poll_auth_unavailable', 2);
}
assert(authorize_poll(sid, () => die('session transport unavailable')) === 'poll_auth_unavailable',
       'ACL transport exception');

for (let reply in [
	null, [], {}, {log:{}}, {log:'[]'}, {log:[null]}, {log:[42]}, {log:[['string']]},
	{log:[{msg:42}]}, {log:[{detail:{msg:'nested'}}]}, {log:[{msg:chr(0)}]},
	{log:[{msg:'ok', id:-1}]}, {log:[{msg:'ok', id:0x100000000}]},
	{log:[{msg:'ok', time:'123'}]}, {log:[{msg:'ok', source:false}]},
	{log:[{msg:'ok', priority:1.5}]}, {log:[{msg:'one'}, {msg:'two'}]}
])
	assert(logd_rows(reply, 1) === null, 'invalid logd reply');
assert(length(logd_rows({log:[]}, 1)) === 0, 'healthy empty');
assert(logd_rows({log:[]}, 2001) === null, 'limit over ceiling');
assert(logd_rows({log:[]}, 0) === null, 'limit below floor');
assert(logd_rows({log:[]}, '1') === null, 'untyped program limit');
assert(length(logd_rows({log:[{msg:sprintf('%01024d', 0)}]}, 1)) === 1, 'max message bytes');
assert(logd_rows({log:[{msg:sprintf('%01025d', 0)}]}, 1) === null, 'oversize message');
assert(logd_rows({log:[{msg:'a' + chr(0) + 'b'}]}, 1) === null, 'embedded NUL');

assert(classifier_input('{"log":[{"msg":"ok"},null]}', 2) === null, 'mixed batch rejected');
assert(classifier_input('{"log":[]}', 1) === '', 'empty classifier input');
assert(classifier_input('{', 1) === null, 'malformed input');
const input_at_cap = sprintf('%4194294s', '') + '{"log":[]}';
assert(length(input_at_cap) == 4194304 && classifier_input(input_at_cap, 1) === '', 'input at cap');
assert(classifier_input(input_at_cap + ' ', 1) === null, 'input over cap');
const empty_reply = '{"log":[],"messages_received":0}';
assert(classifier_reply(empty_reply, 0) !== null, 'valid empty reply');
const reply_at_cap = sprintf('%4194272s', '') + empty_reply;
assert(length(reply_at_cap) == 4194304 && classifier_reply(reply_at_cap, 0) !== null, 'reply at cap');
assert(classifier_reply(reply_at_cap + ' ', 0) === null, 'reply over cap');
assert(classifier_reply('{"log":[],"messages_received":0,"error":"filter_failed"}', 0) === null,
       'classifier error is not a healthy sample');

function bounded_read(data, expected) {
	let consumed = 0;
	const result = read_poll_bytes({read: function(size) {
		assert(size > 0 && size <= 4096, 'read chunk bound');
		const part = substr(data, consumed, size);
		consumed += length(part);
		return part;
	}});
	assert(result === expected && consumed <= 4194305, 'bounded read result');
}
bounded_read(input_at_cap, input_at_cap);
bounded_read(input_at_cap + ' more than one byte', null);
assert(read_poll_bytes({read: function() { die('read failed'); }}) === null, 'failed read');
let reads = ['{"log":[]}', null];
assert(read_poll_bytes({read: function() { return shift(reads); }}) === null,
       'native read error after a complete-looking prefix');
for (let bad in ['{', '{"log":[],"messages_received":2}', '{"log":[{}],"messages_received":0}',
                 '{"log":[],"messages_received":0,"summary":[]}', sprintf('%4194305s', 'x')])
	assert(classifier_reply(bad, 1) === null, 'invalid classifier reply');
const encoded = classifier_input(read_poll_bytes(stdin), 2000);
assert(encoded !== null, 'fixture was invalid');
print(encoded);
