// SPDX-License-Identifier: Apache-2.0
'use strict';

import { stdin, lstat, open } from 'fs';
import { MAX_LINES, read_poll_bytes, select_rows } from './poll-contract.uc';
import { createSummary } from './summary.uc';
import { createClassifier } from '../ucode-rpcd/classifier.uc';

// Match the filter DTO budget. The shell appends its adaptive envelope later.
const MAX_REPLY_BYTES = 4 * 1024 * 1024;

function readJson(stream) {
	const raw = read_poll_bytes(stream);
	if (raw !== null && index(raw, chr(0)) < 0) {
		try { return json(raw); } catch (e) {}
	}
	return null;
}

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

// Keep the shipped rpcd merger's exact delimiters. Use the ucode JSON
// encoder for each string or scalar, including quotes inside messages.
function compactJson(value) {
	if (type(value) == 'array')
		return '[' + join(',', map(value, compactJson)) + ']';
	if (type(value) == 'object')
		return '{' + join(',', map(keys(value), (key) => sprintf('%J:', key) + compactJson(value[key]))) + '}';
	return sprintf('%J', value);
}

function filterLogs(path, summaryMode) {
	if (type(path) != 'string' || (summaryMode != '0' && summaryMode != '1'))
		return null;
	const spec = readSpec(path);
	if (spec === null)
		return null;
	const summary = summaryMode == '1' ? createSummary() : null;
	const batch = select_rows(readJson(stdin), MAX_LINES, createClassifier(spec, summary?.add));
	if (batch === null)
		return null;
	const reply = { log: batch.log, messages_received: batch.messages_received };
	if (summary && length(batch.log))
		reply.summary = summary.finish();
	const body = compactJson(reply);
	return length(body) <= MAX_REPLY_BYTES ? body : null;
}

let body;
try {
	if (length(ARGV) == 1)
		body = filterLogs(ARGV[0], getenv('FWLIVE_SUMMARY'));
} catch (e) {}
if (body === null) {
	print('{"log":[],"error":"filter_failed"}');
	exit(1);
}
print(body);
