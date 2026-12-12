'use strict';

// SPDX-License-Identifier: Apache-2.0

import { stdin } from 'fs';
import { resolve } from '../../experiments/ucode-rpcd/resolve.uc';

let fixture = json(stdin.read('all'));
let queries = [];
let time = 0;
let reply = resolve(fixture.request, fixture.resolver_available, fixture.hot,
	(address, timeout) => {
		if (fixture.deadlines)
			assert(timeout == shift(fixture.deadlines), "PTR timeout");
		push(queries, address);
		time += fixture.lookup_cs;
		return fixture.lookups[address];
	},
	() => time);
if (fixture.check_wire)
	assert(length(sprintf('%J\n', reply)) <= 16384, 'wire reply limit');
printf('%J\n', { reply, queries });
