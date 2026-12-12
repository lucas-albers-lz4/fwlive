// SPDX-License-Identifier: Apache-2.0
'use strict';

import { readfile } from 'fs';
const reply = json(readfile(ARGV[1]));
const names = reply.names;
assert(type(names) == 'object', 'expected name map');
switch (ARGV[0]) {
case 'missing':
	assert(reply.error == 'no_resolver' && !length(keys(names)), 'missing resolver');
	break;
case 'local':
	// Pin the resolver API independently of the worker's parsed reply.
	const owner = '1.0.0.127.in-addr.arpa';
	const records = require('resolv').query(owner, { type: ['PTR'], retries: 1, timeout: 1000 })?.[owner]?.PTR;
	assert(type(records) == 'array' && type(records[0]) == 'string', 'expected PTR string array');
	assert(!reply.error && !reply.truncated && length(keys(names)) == 2, 'deduplicated addresses');
	for (let key in ['127.0.0.1', '::1'])
		assert(match(names[key], /^localhost([.]lan)?$/), 'expected loopback PTR');
	break;
case 'hot':
	assert(reply.disabled == 'load' && !length(keys(names)), 'hot poll state');
	break;
case 'invalid':
	assert(reply.error == 'invalid_input' && !length(keys(names)), 'overlong address');
	break;
case 'slow':
	assert(reply.truncated === true && length(keys(names)) == 5, 'expected five admitted queries');
	for (let i = 1; i <= 5; i++)
		assert(names['192.0.2.' + i] === '', 'expected empty name');
	break;
default:
	die('unexpected mode');
}
printf('PASS %s resolver reply\n', ARGV[0]);
