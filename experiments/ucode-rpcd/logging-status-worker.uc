// SPDX-License-Identifier: Apache-2.0
'use strict';

import { cursor } from 'uci';
import { loggingStatus } from './logging-status.uc';

printf('%J\n', loggingStatus(cursor()));
