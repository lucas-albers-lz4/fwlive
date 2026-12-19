// SPDX-License-Identifier: Apache-2.0
import { authorizePoll, matchingFingerprint, REQUEST_LIMIT } from './policy.uc';

const window = loadfile(ARGV[0], { raw_mode: true })();
const sid = '1234567890abcdef1234567890abcdef';
const payload = sprintf('%J', { ubus_rpc_session: sid, addresses: [3000] });
let calls = [];
let connections = 0;
function check(raw, replies) {
	calls = [];
	connections = 0;
	const conn = {
		call: function(service, method, args) {
			push(calls, [service, method, args.ubus_rpc_session, args.scope, args.object, args['function']]);
			return shift(replies);
		}
	};
	return authorizePoll(raw, () => {
		connections++;
		return conn;
	}, window);
}
const yes = { access: true };
const no = { access: false };
assert(check(payload, [yes, yes]).lines === 2000);
assert(sprintf('%J', calls) == sprintf('%J', [
	['session', 'access', sid, 'ubus', 'fwlive', 'poll'],
	['session', 'access', sid, 'ubus', 'log', 'read']
]));
assert(check(payload, [no, yes]).error == 'poll_access_denied' && length(calls) == 1);
assert(check(payload, [yes, no]).error == 'poll_access_denied');
// Only boolean true authorizes. Stop at the first inconclusive grant.
for (let uncertain in [null, {}, true, { access: 1 }, { access: 'true' }]) {
	assert(check(payload, [uncertain, yes]).error == 'poll_auth_unavailable');
	assert(length(calls) == 1);
	assert(check(payload, [yes, uncertain]).error == 'poll_auth_unavailable');
	assert(length(calls) == 2);
}
assert(authorizePoll(payload, () => { die('offline'); }, window).error == 'poll_auth_unavailable');
for (let failAt in [1, 2]) {
	let count = 0;
	const broken = { call: () => {
		if (++count == failAt)
			die('timeout');
		return yes;
	} };
	assert(authorizePoll(payload, () => broken, window).error == 'poll_auth_unavailable');
	assert(count == failAt);
}
assert(authorizePoll(payload, () => null, window).error == 'poll_auth_unavailable');
assert(check('{', [yes, yes]).error == 'poll_auth_unavailable' && connections == 0);

// Both requests are valid JSON and would pass both grants without the size check.
let padding = ' ';
while (length(padding) < REQUEST_LIMIT)
	padding += padding;
const atLimit = payload + substr(padding, 0, REQUEST_LIMIT - length(payload));
const overLimit = atLimit + ' ';
assert(length(atLimit) === 131072 && length(overLimit) === 131073);
assert(check(atLimit, [yes, yes]).lines === 2000);
assert(connections == 1 && length(calls) == 2);
assert(check(overLimit, [yes, yes]).error == 'poll_auth_unavailable');
assert(connections == 0 && length(calls) == 0);

for (let bad in [null, 1, [], {}, '', '00000000000000000000000000000000', 'bad', uc(sid),
                 substr(sid, 1) + chr(0), substr(sid, 1) + '\n', '\n' + substr(sid, 1), substr(sid, 1) + 'g']) {
	assert(check(sprintf('%J', { ubus_rpc_session: bad }), [yes, yes]).error == 'poll_access_denied');
	assert(connections == 0);
}
assert(matchingFingerprint(ARGV[1], ARGV[2]));
for (let i = 3; i < length(ARGV); i++)
	assert(!matchingFingerprint(ARGV[1], ARGV[i]));
