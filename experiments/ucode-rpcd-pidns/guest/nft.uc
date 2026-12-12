#!/usr/bin/ucode
// SPDX-License-Identifier: Apache-2.0
import { popen } from 'fs';

// Leave the pipe full beyond both the short and long reader deadlines.
const child = popen('exec /tmp/fw1500/fixture', 'r');
if (!child) exit(1);
sleep(60000);
child.close();
