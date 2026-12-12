// SPDX-License-Identifier: Apache-2.0
'use strict';

import { stdin } from 'fs';
import { cursor } from 'uci';
import { loggingStatus } from '../../openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-logging-status.uc';

const fixture = json(stdin.read('all'));
printf('%J\n', loggingStatus(cursor(fixture.config, fixture.savedir, fixture.overrides), fixture.paths));
