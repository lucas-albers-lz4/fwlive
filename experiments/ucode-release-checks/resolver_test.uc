'use strict';

// SPDX-License-Identifier: Apache-2.0

import { assert, gen, prop } from 'utest';
import { resolve } from '../ucode-rpcd/resolve.uc';

const WIRE_LIMIT = 16384;

function repeated(text, count) {
	let result = '';
	for (let i = 0; i < count; i++)
		result += text;
	return result;
}

prop('resolver reply keeps the longest complete prefix within its wire budget',
	gen.tuple(gen.int(29, 32), gen.int(475, 506), gen.int(0, 8)),
	(input, ctx) => {
		const count = input[0];
		const escapedBytes = input[1];
		const utf8Pairs = input[2];
		const addresses = [];
		const names = {};
		for (let i = 0; i < count; i++) {
			const address = '192.0.2.' + (i + 1);
			// Alternate escape characters and exchange some for UTF-8 bytes.
			// Bias sizes toward the cutoff while respecting the 253-byte name cap.
			const pairs = i % 2 ? utf8Pairs : 0;
			const name = repeated(i % 2 ? '\\' : '"', int(escapedBytes / 2) - pairs * 2)
				+ repeated('é', pairs);
			push(addresses, address);
			names[address] = name;
		}

		const reply = resolve({ addresses }, true, false,
			address => 'name = ' + names[address], () => 0);
		const retained = keys(reply.names);
		const wireBytes = length(sprintf('%J\n', reply));
		ctx.classify('truncated', !!reply.truncated);
		ctx.classify('complete', !reply.truncated);
		assert.match(true, wireBytes <= WIRE_LIMIT, 'serialized reply exceeds 16 KiB');
		assert.match(slice(addresses, 0, length(retained)), retained, 'entries must retain request order');
		for (let address in retained)
			assert.match(names[address], reply.names[address], 'retained names must be complete');

		const omitted = length(retained) < count;
		assert.match(omitted, !!reply.truncated, 'truncation flag must match omitted entries');
		if (omitted) {
			const next = addresses[length(retained)];
			const extended = { names: { ...reply.names, [next]: names[next] }, truncated: true };
			assert.match(true, length(sprintf('%J\n', extended)) > WIRE_LIMIT,
				'next complete entry still fits with the reserved truncation flag');
		}
	}, { runs: 200, persist: false });
