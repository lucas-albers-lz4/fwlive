// SPDX-License-Identifier: Apache-2.0
'use strict';

import { cursor } from 'uci';
import { readfile, writefile } from 'fs';
import { projectedSize } from './projected-size.uc';

const dir = '/tmp/size-trial';
const path = dir + '/firewall';

function trial(previous, target, padding) {
	const raw = "config zone 'wide'\noption name wan\n" +
		(previous ? "option log '" + previous + "'\n" : '') +
		"config rule\nlist note \"l'été\"\nlist note 'café'\noption empty ''\noption pad " + padding + "\n";
	assert(writefile(path, raw) === length(raw));
	const writer = cursor(dir, dir + '/delta');
	assert(writer.load('firewall'));
	const predicted = projectedSize({ writer, previous, id: 'wide' }, target);
	function apply(mask) {
		assert(mask ? writer.set('firewall', 'wide', 'log', mask) : writer.delete('firewall', 'wide', 'log'));
		assert(writer.save('firewall') && writer.commit('firewall'));
		return length(readfile(path));
	}
	const committed = apply(target);
	const reverted = apply(previous);
	assert(predicted === (committed > reverted ? committed : reverted),
		sprintf('forecast %d commit %d rollback %d', predicted, committed, reverted));
	return predicted;
}

let pad = 'x';
while (length(pad) < 512 * 1024)
	pad += pad;

for (let row in [['2', '3'], ['', '1'], ['0002', '3'], ['3', '2'], ['1', '']]) {
	const limit = (row[1] === '3' || row[1] === '1' ? 256 : 512) * 1024;
	const base = trial(row[0], row[1], 'x');
	for (let offset in [-1, 0, 1]) {
		const n = limit + offset;
		assert(trial(row[0], row[1], substr(pad, 0, n - base + 1)) === n);
	}
	printf('PASS serializer %J to %J limit %d\n', row[0], row[1], limit);
}
