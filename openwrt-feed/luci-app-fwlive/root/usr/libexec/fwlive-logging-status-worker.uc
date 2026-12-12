// SPDX-License-Identifier: Apache-2.0
'use strict';

import { cursor } from 'uci';
import { firewallInputStamp, loggingStatus } from './fwlive-logging-status.uc';

const before = firewallInputStamp();
const config = before != null ? cursor() : null;
const loaded = config?.load('firewall') === true;
const result = loggingStatus(loaded ? config : null);
// Do not advertise a WAN zone when the input was refused or changed. Keep
// the established reply shape and independent procfs diagnostics.
printf('%J\n', loaded && before != firewallInputStamp() ? loggingStatus(null) : result);
