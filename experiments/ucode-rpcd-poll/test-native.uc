// SPDX-License-Identifier: Apache-2.0
'use strict';

import { createSummary } from './summary.uc';
import { stdin, readfile } from 'fs';
import { createClassifier } from '../ucode-rpcd/classifier.uc';
import { read_poll_bytes, select_rows } from './poll-contract.uc';

const summary = ARGV[1] == '--summary' ? createSummary() : null;
const matches = createClassifier(json(readfile(ARGV[0])), summary?.add);
const reply = select_rows(json(read_poll_bytes(stdin)), 2000, matches);
assert(reply !== null, 'invalid fixture');
if (summary && length(reply.log))
	reply.summary = summary.finish();
assert(select_rows({ log: [{ msg: 'ok' }, null] }, 50, () => die('classified partial batch')) === null,
       'reject malformed batch before classification');
assert(select_rows({ log: [{ msg: 'ok' }] }, 1, () => true).log[0].msg == 'ok', 'positive decision');
printf('%J\n', reply);
