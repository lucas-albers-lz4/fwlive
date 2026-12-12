// SPDX-License-Identifier: Apache-2.0
'use strict';

// Disposable guest only. No messages or session identifiers in replies.
import { poll_grants, logd_rows } from 'fw1502_contract';
import { connect } from 'ubus';

const bus = connect();
function count(request) {
	const grants = poll_grants(request.args.ubus_rpc_session);
	if (!grants)
		return { error: 'poll_access_denied' };

	// session.access runs in this same daemon. Yield before asking it to reply.
	function next() {
		const grant = shift(grants);
		if (grant)
			return bus.defer('session', 'access', grant, function(code, reply) {
				if (code != 0 || type(reply?.access) != 'bool')
					request.reply({ error: 'poll_auth_unavailable' });
				else if (!reply.access)
					request.reply({ error: 'poll_access_denied' });
				else if (!next())
					request.reply({ error: 'poll_unavailable' });
			});
		return bus.defer('log', 'read', { lines: 50, stream: false }, function(code, reply) {
			const rows = code == 0 ? logd_rows(reply, 50) : null;
			request.reply(rows === null ? { error: 'poll_read_failed' } : { count: length(rows) });
		});
	}
	return next() || { error: 'poll_unavailable' };
}

return { fw1502: { count: { args: { ubus_rpc_session: '' }, call: count } } };
