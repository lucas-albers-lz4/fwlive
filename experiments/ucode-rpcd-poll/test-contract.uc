// SPDX-License-Identifier: Apache-2.0

import { stdin } from 'fs';
import { authorize_poll, poll_lines, logd_rows } from './poll-contract.uc';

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

const input = json(stdin);
const rows = logd_rows(input, 2000);
assert(rows !== null, 'fixture was invalid');
for (let row in rows)
	printf('%J\n', row);
