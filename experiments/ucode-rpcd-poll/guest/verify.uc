// SPDX-License-Identifier: Apache-2.0
'use strict';

import { stdin } from 'fs';

const role = ARGV[0];
const input = json(stdin.read(262144));

// Compare complete typed replies without writing guest logs to stdout.
function same(a, b) {
	if (type(a) != type(b))
		return false;
	if (type(a) == 'array') {
		if (length(a) != length(b))
			return false;
		for (let i = 0; i < length(a); i++)
			if (!same(a[i], b[i]))
				return false;
		return true;
	}
	if (type(a) == 'object') {
		if (length(keys(a)) != length(keys(b)))
			return false;
		for (let k, v in a)
			if (!(k in b) || !same(v, b[k]))
				return false;
		return true;
	}
	return a === b;
}

if (ARGV[1] == 'installed-filter') {
	const native = input[0], baseline = input[1];
	assert(native?.messages_received === 250 && length(native.log) === 2 &&
	       type(native.summary) == 'object' && same(native, baseline),
	       'expected matching compact filter replies for the captured window');
	exit(0);
}

if (ARGV[1] == 'installed-feedback') {
	assert(type(input?.duration_ms) == 'int' && input.duration_ms >= 0 &&
	       type(input.limit) == 'int' && input.limit >= 1 && input.limit <= 2000 &&
	       index(['cold', 'cool', 'warm', 'hot'], input.bucket) >= 0 &&
	       input.warm_halved === (input.bucket == 'warm' ? 1 : 0) &&
	       input.shed === (input.bucket == 'hot' ? 1 : 0) &&
	       input.completed_cs === 1 && type(input.recovery_limit) == 'int' &&
	       input.recovery_limit > 0 && input.recovery_limit <= 2000,
	       'poll did not publish valid adaptive feedback');
	exit(0);
}

if (ARGV[1] == 'installed-read-failed') {
	const result = input.result;
	assert(result?.[0] === 0 && result[1]?.error === 'log_read_failed' &&
	       result[1].messages_received === 0 && same(result[1].log, []),
	       'source failure must carry an empty installed poll reply');
	exit(0);
}

if (ARGV[1] == 'installed-poll') {
	if (role == 'both') {
		const reply = input[0], baseline = input[1];
		const result = reply?.result;
		assert(result?.[0] === 0 && result[1]?.messages_received === 250 &&
		       type(result[1]?.log) == 'array' && length(result[1].log) === 2,
		       'native filter returned an unexpected window');
		assert(result[1].adaptive === 1 && result[1].effective_limit === 250 &&
		       result[1].truncated === 1 && same(result[1].shed, { level: 'hot', limit: 250 }),
		       'installed poll did not use the seeded hot plan');
		assert(baseline?.result?.[0] === 0 && same(result, baseline.result),
		       'native filter differs from installed shell');
	} else if (role == 'app' || role == 'writer') {
		assert(input.result?.[0] === 0 &&
		       same(input.result[1], { log: [], error: 'poll_access_denied' }),
		       'application without System Log must receive an empty denial');
	} else {
		assert(input.error?.code === -32002, 'HTTP must deny a session without the app grant');
	}
	exit(0);
}

const sample = ARGV[1] == 'shared' || ARGV[1] == 'recovery' || ARGV[1] == 'sample' || ARGV[1] == 'parallel';
const result = sample ? input[0].result : input.result;
assert(result?.[0] === 0 && type(result[1]) == 'object', 'HTTP method did not succeed');
const data = result[1];

function fetchCentiseconds() {
	assert(match(ARGV[2], /^[0-9]+[.][0-9]{2}$/) && match(ARGV[3], /^[0-9]+[.][0-9]{2}$/), 'invalid uptime');
	const elapsed = int(replace(ARGV[3], '.', ''), 10) - int(replace(ARGV[2], '.', ''), 10);
	assert(elapsed >= 0, 'invalid fetch duration');
	return elapsed;
}

if (ARGV[1] == 'login' || ARGV[1] == 'installed-login') {
	const grants = data.acls?.ubus ?? {};
	function allows(object, method) {
		const methods = grants[object] ?? [];
		return index(methods, method) >= 0 || index(methods, '*') >= 0;
	}
	assert(allows('fw1502', 'count') == (ARGV[1] == 'login') &&
	       allows('fw1502', 'sample') == (ARGV[1] == 'login'), 'probe grant mismatch');
	assert(allows('fwlive', 'poll') == (role == 'app' || role == 'both' || role == 'writer'), 'poll scope');
	assert(allows('log', 'read') == (role == 'logs' || role == 'both'), 'stock System Log scope');
	for (let method in ['enable_wan_logging', 'disable_wan_logging'])
		assert(allows('fwlive', method) == (role == 'writer'), 'WAN scope');
} else if (ARGV[1] == 'deadline' && role == 'both') {
	assert(same(data, { error: 'poll_read_failed' }), 'expected explicit log read failure');
	const elapsed = fetchCentiseconds();
	assert(elapsed >= 90 && elapsed <= 300, 'outside the deferred read timeout window');
	printf('delayed logd read: %s fetch_ms=%d\n', data.error, elapsed * 10);
} else if (ARGV[1] == 'outage' && role == 'both') {
	assert(same(data, { error: 'poll_unavailable' }),
	       'expected a logd failure without partial data');
	printf('logd unavailable: %s\n', data.error);
} else if (ARGV[1] == 'forwarding' && role == 'both') {
	assert(!('error' in data) && type(data.log) == 'array' && type(data.messages_received) == 'int' &&
	       length(data.log) <= data.messages_received && data.messages_received <= 50, 'invalid moving window');
	assert(data.adaptive === 1 && data.effective_limit === 50, 'unexpected adaptive plan');
	const hot = 'shed' in data;
	if (hot)
		assert(data.shed?.level == 'hot' && data.shed.limit === 50, 'invalid shed');
	assert(data.truncated === (hot ? 1 : 0), 'unexpected truncation');
	assert(!length(data.log) || type(data.summary) == 'object', 'missing summary');
	let forwarded = 0;
	for (let row in data.log)
		if (index(row.msg, 'fwlive-slo IN=') >= 0)
			forwarded++;
	const elapsed = fetchCentiseconds();
	printf('sample received=%d selected=%d forwarding=%d hot=%d fetch_ms=%d\n',
	       data.messages_received, length(data.log), forwarded, hot ? 1 : 0, elapsed * 10);
} else if (ARGV[1] == 'recovery' && role == 'both') {
	const step = ARGV[2];
	if (step == 'failed' || step == 'malformed') {
		assert(same(data, { error: 'poll_read_failed' }), 'expected rejected sample');
	} else {
		const limit = step == 'hot' ? 250 : int(step);
		assert(input[1].messages_received == limit && length(input[1].log), 'incomplete recovery fixture');
		input[1].adaptive = 1;
		input[1].effective_limit = limit;
		input[1].truncated = limit < 500 ? 1 : 0;
		if (step == 'hot')
			input[1].shed = { level: 'hot', limit };
		assert(same(data, input[1]), 'unexpected recovery sample');
	}
	printf('PASS recovery %s\n', step);
} else if (sample && role == 'both') {
	if (ARGV[1] == 'parallel' && same(data, { error: 'poll_busy' })) {
		print('busy\n');
		exit(0);
	}
	assert(type(data.log) == 'array' && length(data.log) > 0 &&
	       length(data.log) < data.messages_received && data.messages_received <= 50, 'bad filtered window');
	input[1].adaptive = 1;
	if (ARGV[1] == 'shared') {
		assert(data.messages_received === 25, 'incomplete shared window');
		input[1].effective_limit = 25;
		input[1].truncated = 1;
		input[1].shed = { level: 'hot', limit: 25 };
	} else {
		input[1].effective_limit = 50;
		input[1].truncated = 0;
	}
	assert(type(data.summary) == 'object' && same(data, input[1]), 'sample differs from installed shell');
	if (ARGV[1] == 'parallel')
		print('match\n');
} else {
	assert(length(keys(data)) == (role == 'both' ? 2 : 1), 'unexpected response fields');
	if (role == 'both') {
		assert(type(data.count) == 'int' && data.count > 0 && data.count <= 50, 'expected bounded count');
		assert(type(data.firewall) == 'int' && data.firewall > 0 && data.firewall < data.count,
		       'expected firewall and non-firewall rows');
	} else
		assert(data.error === 'poll_access_denied', 'expected explicit denial');
}
