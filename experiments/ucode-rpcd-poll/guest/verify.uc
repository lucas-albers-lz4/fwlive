// SPDX-License-Identifier: Apache-2.0
'use strict';

import { stdin } from 'fs';

const role = ARGV[0];
const result = json(stdin.read(65536)).result;
assert(result?.[0] === 0 && type(result[1]) == 'object', 'HTTP method did not succeed');
const data = result[1];

if (ARGV[1] == 'login') {
	const grants = data.acls.ubus;
	function allows(object, method) {
		const methods = grants[object] ?? [];
		return index(methods, method) >= 0 || index(methods, '*') >= 0;
	}
	assert(allows('fw1502', 'count'), 'probe grant missing');
	assert(allows('fwlive', 'poll') == (role == 'app' || role == 'both' || role == 'writer'), 'poll scope');
	assert(allows('log', 'read') == (role == 'logs' || role == 'both'), 'stock System Log scope');
	for (let method in ['enable_wan_logging', 'disable_wan_logging'])
		assert(allows('fwlive', method) == (role == 'writer'), 'WAN scope');
} else {
	assert(length(keys(data)) == 1, 'unexpected response fields');
	if (role == 'both')
		assert(type(data.count) == 'int' && data.count > 0 && data.count <= 50, 'expected bounded count');
	else
		assert(data.error === 'poll_access_denied', 'expected explicit denial');
}
