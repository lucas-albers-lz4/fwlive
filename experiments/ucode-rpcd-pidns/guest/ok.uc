#!/usr/bin/ucode
// SPDX-License-Identifier: Apache-2.0
import { popen } from 'fs';

const child = popen('exec /usr/sbin/nft list ruleset', 'r');
if (!child) exit(1);
const data = child.read(65537);
if (child.close() != 0 || !length(data) || length(data) > 65536) exit(1);
printf('%J\n', { bytes: length(data) });
