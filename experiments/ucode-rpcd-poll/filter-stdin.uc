// SPDX-License-Identifier: Apache-2.0
'use strict';

import { stdin, lstat, open } from 'fs';
import { MAX_LINES } from './poll-contract.uc';
import { filterLogs, readJson } from './poll-filter.uc';

// The installer supplies the trusted, root-owned spec from core.
function readSpec(path) {
	if (substr(path, 0, 1) != '/' || lstat(path)?.type != 'file')
		return null;
	const file = open(path, 'r');
	if (!file)
		return null;
	const spec = readJson(file);
	file.close();
	if (type(spec) != 'object' || type(spec.nonFirewallPrefixHyphenContinuation) != 'bool' ||
	    type(spec.rules) != 'array' || !length(spec.rules))
		return null;
	for (let key in ['glueKeys', 'trimWhitespace', 'nonFirewallPrefixes', 'firewallHints', 'actionWords'])
		if (type(spec[key]) != 'array' || !length(spec[key]) || length(filter(spec[key], (value) => type(value) != 'string')))
			return null;
	return spec;
}

let body;
try {
	const summary = getenv('FWLIVE_SUMMARY');
	const spec = length(ARGV) == 1 ? readSpec(ARGV[0]) : null;
	if (spec && (summary == '0' || summary == '1'))
		body = filterLogs(stdin, MAX_LINES, spec, summary, 1024);
} catch (e) {}
if (body === null) {
	print('{"log":[],"error":"filter_failed"}');
	exit(1);
}
print(body);
