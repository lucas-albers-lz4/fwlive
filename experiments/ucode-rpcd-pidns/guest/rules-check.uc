#!/usr/bin/ucode
// SPDX-License-Identifier: Apache-2.0
'use strict';

import { readfile } from 'fs';

const direct = json(readfile(ARGV[0]));
const rpc = json(readfile(ARGV[1]));
if (direct.backend != 'nft' || direct.error || direct.truncated ||
    !length(keys(direct.rules)) || !length(keys(direct.targets)))
	die('Expected nonempty rules and targets on a stock guest');
if (sprintf('%J', direct) != sprintf('%J', rpc))
	die('RPC changed the rules reply');
printf('PASS rules parity: %d labels, %d targets\n',
	length(keys(rpc.rules)), length(keys(rpc.targets)));
