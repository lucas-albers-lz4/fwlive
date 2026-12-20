// SPDX-License-Identifier: Apache-2.0
'use strict';

// Compare the selected zone's original list elements before authorizing
// a handoff. Never normalize or re-serialize the identity sent to the writer.
export function bindingKind(identity) {
	if (type(identity) !== 'string' || !length(identity) || length(sprintf('%J', identity)) >= 16384)
		return 'invalid';
	let zone;
	try {
		zone = json(identity);
	} catch (e) {
		return 'invalid';
	}
	if (type(zone) !== 'object' || zone['.type'] !== 'zone')
		return 'invalid';
	let ambiguous = false;
	for (let key in ['network', 'device']) {
		const value = zone[key];
		if (value === null || type(value) === 'string')
			continue;
		if (type(value) !== 'array')
			return 'invalid';
		for (let part in value) {
			if (type(part) !== 'string')
				return 'invalid';
			if (!length(part) || match(part, /[ \t\r\n]/))
				ambiguous = true;
		}
	}
	return ambiguous ? "ambiguous" : "compatible";
};
