// SPDX-License-Identifier: Apache-2.0
import { stdin } from 'fs';
import { read_poll_bytes, classifier_input } from './poll-contract.uc';

const encoded = classifier_input(read_poll_bytes(stdin), int(ARGV[0], 10));
assert(encoded !== null, 'invalid logd batch');
print(encoded);
