// SPDX-License-Identifier: GPL-2.0-only
// Poll from a root SSH lab with a disposable session. The package does not ship this helper.
import { connect } from 'ubus';

const conn = connect(null, 5);
const session = conn?.call('session', 'create', { timeout: 15 });
const sid = session?.ubus_rpc_session;
if (!sid)
	exit(1);

let reply;
try {
	conn.call('session', 'grant', {
		ubus_rpc_session: sid,
		scope: 'ubus',
		objects: [['fwlive', 'poll'], ['log', 'read']]
	});
	reply = conn.call('fwlive', 'poll', {
		ubus_rpc_session: sid,
		addresses: [sprintf('%d', lines)]
	});
}
catch (e) {
	reply = null;
}
conn.call('session', 'destroy', { ubus_rpc_session: sid });
if (!reply)
	exit(1);
print(sprintf('%J', reply));
if (reply.error)
	exit(1);
