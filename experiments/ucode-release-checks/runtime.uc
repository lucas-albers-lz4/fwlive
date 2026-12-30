'use strict';

// SPDX-License-Identifier: Apache-2.0

const value = { name: 'é🙂"\\', empty: {} };
const decoded = json(sprintf('%J\n', value));
assert(decoded.name == value.name, 'JSON must preserve UTF-8, quotes and backslashes');
assert(type(decoded.empty) == 'object' && length(keys(decoded.empty)) == 0,
	'JSON must preserve empty objects');
assert(length('é🙂') == 6, 'length() must count UTF-8 bytes for reply budgets');
assert(index('192.0.2.1\x00tail', chr(0)) == 9, 'NUL detection must see embedded bytes');
assert(match('192.0.2.1', /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/),
	'resolver address pattern must accept a dotted IPv4 address');
assert(!match('192.0.2.1x', /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/),
	'resolver address pattern must reject trailing characters');
print('ucode runtime checks passed\n');
