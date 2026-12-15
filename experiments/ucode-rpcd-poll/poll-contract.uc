// SPDX-License-Identifier: Apache-2.0

import { MAX_LINES as ROWS_MAX_LINES, MAX_BYTES, read_poll_bytes as read_bytes, logd_rows as validate_rows, select_rows as classify_rows } from './poll-rows.uc';

export const MAX_LINES = ROWS_MAX_LINES;
export const read_poll_bytes = read_bytes;

const DEFAULT_LINES = 50;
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

export function logd_rows(reply, lines) {
	return validate_rows(reply, lines, MAX_MESSAGE_BYTES);
};

export function select_rows(reply, lines, matches) {
	return classify_rows(reply, lines, matches, MAX_MESSAGE_BYTES);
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
