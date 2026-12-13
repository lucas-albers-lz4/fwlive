// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host fixture only. Synthetic grants and local fixture data, never a live bus.
import { stdin, readfile, open } from 'fs';
import { pollOnce } from './adapter.uc';
import { createClassifier } from '../ucode-rpcd/classifier.uc';

const spec = json(readfile(ARGV[0]));
let fixture;
const fixtureSid = '11111111111111111111111111111111';
const result = pollOnce(stdin, fixtureSid,
	(grant) => ({ access: grant.ubus_rpc_session === fixtureSid }),
	() => { fixture = open(ARGV[1], 'r'); return fixture; },
	(observe) => createClassifier(spec, observe), null);
if (fixture)
	fixture.close();
printf('%J', result);
