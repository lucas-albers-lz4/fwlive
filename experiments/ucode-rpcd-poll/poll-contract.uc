// SPDX-License-Identifier: Apache-2.0

const DEFAULT_LINES = 50;
const MAX_LINES = 2000;
const MAX_MESSAGE_BYTES = 1024;

export function authorize_poll(sid, check_access) {
	if (type(sid) != 'string' || length(sid) != 32 ||
	    index(sid, chr(0)) >= 0 || !match(sid, /^[a-f0-9]+$/) || sid == '00000000000000000000000000000000')
		return 'poll_access_denied';

	try {
		for (let grant in [['fwlive', 'poll'], ['log', 'read']]) {
			const reply = check_access({
				ubus_rpc_session: sid,
				scope: 'ubus',
				object: grant[0],
				'function': grant[1]
			});
			if (reply?.access === false)
				return 'poll_access_denied';
			if (reply?.access !== true)
				return 'poll_auth_unavailable';
		}
	} catch (e) {
		return 'poll_auth_unavailable';
	}

	return null;
};

export function poll_lines(addresses) {
	const first = type(addresses) == 'array' ? addresses[0] : null;
	if (type(first) == 'int')
		return first > 0 ? min(first, MAX_LINES) : DEFAULT_LINES;
	if (type(first) != 'string' || index(first, chr(0)) >= 0 || !match(first, /^[0-9]+$/))
		return DEFAULT_LINES;

	const digits = replace(first, /^0+/, '');
	if (!length(digits))
		return DEFAULT_LINES;
	// Compare lengths before coercing to keep long digit strings from overflowing.
	if (length(digits) > 4)
		return MAX_LINES;
	return min(int(digits, 10), MAX_LINES);
};

// Internal classifier input only. All native logd fields are scalars. Rebuild
// each object so arbitrary nested "msg" keys cannot be seen by the AWK scanner.
export function logd_rows(reply, lines) {
	if (type(lines) != 'int' || lines < 1 || lines > MAX_LINES ||
	    type(reply) != 'object' || type(reply.log) != 'array' ||
	    length(reply.log) > lines)
		return null;

	const rows = [];
	for (let entry in reply.log) {
		if (type(entry) != 'object' || type(entry.msg) != 'string' ||
		    length(entry.msg) > MAX_MESSAGE_BYTES || index(entry.msg, chr(0)) >= 0)
			return null;

		const row = { msg: entry.msg };
		for (let key in ['id', 'priority', 'source', 'time']) {
			if (!(key in entry))
				continue;
			if (type(entry[key]) != 'int' || entry[key] < 0 ||
			    (key != 'time' && entry[key] > 0xffffffff))
				return null;
			row[key] = entry[key];
		}
		push(rows, row);
	}

	return rows;
};
