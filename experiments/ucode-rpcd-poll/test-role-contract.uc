// SPDX-License-Identifier: Apache-2.0
'use strict';

import { readfile } from 'fs';
import { authorize_poll } from './poll-contract.uc';

// Synthetic role grants, not installed sessions. Every role has its own SID;
// unrelated WAN write access must not change the two read checks.
const roles = [
	{ sid: '11111111111111111111111111111111', poll: false, log: false },
	{ sid: '22222222222222222222222222222222', poll: true,  log: false },
	{ sid: '33333333333333333333333333333333', poll: false, log: true },
	{ sid: '44444444444444444444444444444444', poll: true,  log: true }
];
for (let write in [false, true]) {
	for (let role in roles) {
		let calls = [];
		let result = authorize_poll(role.sid, (request) => {
			push(calls, request);
			assert(request.ubus_rpc_session === role.sid && request.scope === 'ubus', 'same role session');
			if (request.object == 'fwlive' && request['function'] == 'poll') return { access: role.poll };
			if (request.object == 'log' && request['function'] == 'read') return { access: role.log };
			if (request.object == 'fwlive' && request['function'] == 'enable_wan_logging') return { access: write };
			die('unexpected authorization request');
		});
		assert(result === (role.poll && role.log ? null : 'poll_access_denied'), 'role matrix');
		assert(length(calls) == (role.poll ? 2 : 1), 'deny short circuit');
	}
}
const acl = json(readfile(ARGV[0]))['luci-app-fwlive'];
assert(acl.read.ubus.log == null && acl.write.ubus.log == null, 'no session log.read grant');
assert(index(acl.read.ubus.fwlive, 'poll') >= 0, 'poll is read scoped');
for (let method in ['enable_wan_logging', 'disable_wan_logging']) {
	assert(index(acl.write.ubus.fwlive, method) >= 0, 'WAN method in write scope');
	assert(index(acl.read.ubus.fwlive, method) < 0, 'WAN method absent from read scope');
}
print('PASS synthetic four-role same-session and read/write scope contract\n');
