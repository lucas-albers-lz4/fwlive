// SPDX-License-Identifier: Apache-2.0

const DEFAULT_LINES = 50;
export const MAX_LINES = 2000;
const MAX_MESSAGE_BYTES = 1024;

export function poll_grants(sid) {
	if (type(sid) != 'string' || length(sid) != 32 ||
	    index(sid, chr(0)) >= 0 || !match(sid, /^[a-f0-9]+$/) || sid == '00000000000000000000000000000000')
		return null;

	return map([['fwlive', 'poll'], ['log', 'read']], (grant) => ({
		ubus_rpc_session: sid, scope: 'ubus', object: grant[0], 'function': grant[1]
	}));
};

export function authorize_poll(sid, check_access) {
	const grants = poll_grants(sid);
	if (!grants)
		return 'poll_access_denied';
	try {
		for (let grant in grants) {
			const reply = check_access(grant);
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

// Preserve received order. Validate every row before invoking the classifier.
export function select_rows(reply, lines, matches) {
	const rows = logd_rows(reply, lines);
	if (rows === null)
		return null;
	return {
		messages_received: length(rows),
		log: filter(rows, (row) => matches(row.msg))
	};
};

const MAX_BYTES = 4 * 1024 * 1024;

// Read one byte beyond the budget to distinguish exact-cap input from a
// stream with more data. Never parse or retain an over-limit response.
export function read_poll_bytes(stream, limit) {
	limit = limit ?? MAX_BYTES;
	if (type(limit) != 'int' || limit < 1 || limit > MAX_BYTES)
		return null;
	const chunks = [];
	let bytes = 0;
	try {
		while (true) {
			const part = stream.read(min(4096, limit - bytes + 1));
			if (part === '')
				return join('', chunks);
			if (type(part) != 'string' || length(part) > limit - bytes)
				return null;
			bytes += length(part);
			push(chunks, part);
		}
	} catch (e) {
		return null;
	}
};

// A malformed row rejects the entire batch: no partial result can masquerade
// as a complete snapshot. Unknown fields are stripped by logd_rows().
export function classifier_input(raw, lines) {
	if (type(raw) != 'string' || length(raw) > MAX_BYTES || index(raw, chr(0)) >= 0)
		return null;
	let reply;
	try { reply = json(raw); } catch (e) { return null; }
	const rows = logd_rows(reply, lines);
	if (rows === null)
		return null;
	const encoded = [];
	let size = 0;
	for (let row in rows) {
		const next = sprintf('%J\n', row);
		if (size + length(next) > MAX_BYTES)
			return null;
		size += length(next);
		push(encoded, next);
	}
	return join('', encoded);
};

// The classifier is trusted generated code. Accept only its success envelope.
export function classifier_reply(raw, expected) {
	if (type(raw) != 'string' || length(raw) > MAX_BYTES || index(raw, chr(0)) >= 0 ||
	    type(expected) != 'int' || expected < 0 || expected > MAX_LINES)
		return null;
	let reply;
	try { reply = json(raw); } catch (e) { return null; }
	if (type(reply) != 'object' || 'error' in reply || type(reply.log) != 'array' || length(reply.log) > expected ||
	    type(reply.messages_received) != 'int' || reply.messages_received < length(reply.log) ||
	    reply.messages_received != expected || ('summary' in reply && type(reply.summary) != 'object'))
		return null;
	return raw;
};
