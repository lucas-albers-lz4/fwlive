// SPDX-License-Identifier: Apache-2.0
import { authorizePoll, matchingFingerprint, REQUEST_LIMIT } from './policy.uc';

const window = loadfile(ARGV[0], { raw_mode: true })();
const sid = '1234567890abcdef1234567890abcdef';
const payload = sprintf('%J', { ubus_rpc_session: sid, addresses: [3000] });
let calls = [];
function check(replies) {
	calls = [];
	return authorizePoll(payload, () => ({
		call: function(service, method, args) {
			push(calls, [service, method, args.ubus_rpc_session, args.scope, args.object, args['function']]);
			return shift(replies);
		}
	}), window);
}
const yes = { access: true };
const no = { access: false };
assert(check([yes, yes]).lines === 2000);
assert(sprintf('%J', calls) == sprintf('%J', [
	['session', 'access', sid, 'ubus', 'fwlive', 'poll'],
	['session', 'access', sid, 'ubus', 'log', 'read']
]));
assert(check([no, yes]).error == 'poll_access_denied' && length(calls) == 1);
assert(check([yes, no]).error == 'poll_access_denied');
assert(check([yes, { access: 1 }]).error == 'poll_auth_unavailable');
assert(authorizePoll(payload, () => null, window).error == 'poll_auth_unavailable');
for (let bad in ['{', sprintf('%*s', REQUEST_LIMIT + 1, ' ')])
	assert(authorizePoll(bad, () => null, window).error == 'poll_auth_unavailable');
for (let bad in ['', '00000000000000000000000000000000', 'bad', uc(sid)])
	assert(authorizePoll(sprintf('%J', { ubus_rpc_session: bad }), () => null, window).error == 'poll_access_denied');
assert(matchingFingerprint(ARGV[1], ARGV[2]));
for (let i = 3; i < length(ARGV); i++)
	assert(!matchingFingerprint(ARGV[1], ARGV[i]));
