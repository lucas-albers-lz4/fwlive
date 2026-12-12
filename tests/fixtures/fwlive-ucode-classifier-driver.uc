'use strict';

// SPDX-License-Identifier: Apache-2.0

import { stdin } from 'fs';
import { createClassifier } from '../../experiments/ucode-rpcd/classifier.uc';

const input = json(stdin.read('all'));
const classify = createClassifier(input.spec);
printf('%J\n', map(input.messages, classify));
