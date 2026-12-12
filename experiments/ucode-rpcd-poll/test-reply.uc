// SPDX-License-Identifier: Apache-2.0
import { stdin } from 'fs';
import { read_poll_bytes, classifier_reply } from './poll-contract.uc';
const raw = read_poll_bytes(stdin);
assert(classifier_reply(raw, int(ARGV[0], 10)) !== null, 'invalid classifier reply');
print(raw);
