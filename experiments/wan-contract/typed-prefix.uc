// SPDX-License-Identifier: Apache-2.0
'use strict';

// Private fixture only. Derive canonical bytes from live UCI, never parse
// the marker as instructions or infer a list from flattened CLI text.
export function typedPrefix(binding) {
	const fields = [binding.name, binding.section, binding.rawNetwork, binding.rawDevice];
	for (let value in fields) {
		if (value === null)
			continue;
		for (let part in type(value) === 'array' ? value : [value])
			assert(type(part) === 'string' && index(part, chr(0)) < 0 &&
			       !match(part, /[\r\n]/), 'unsupported binding');
	}
	const encoded = sprintf('%J', fields);
	const decoded = json(encoded);
	for (let i = 0; i < length(fields); i++) {
		const value = fields[i], copy = decoded[i];
		if (type(value) !== 'array') {
			assert(value === copy, 'lossy binding');
			continue;
		}
		assert(type(copy) === 'array' && length(copy) === length(value), 'lossy list');
		for (let j = 0; j < length(value); j++)
			assert(value[j] === copy[j], 'lossy element');
	}
	const prefix = 'FWLIVE_WAN_LOG_BASELINE_V3\n' + encoded + '\n';
	assert(length(prefix) + 11 <= 16384, 'oversized marker');
	return prefix;
};
