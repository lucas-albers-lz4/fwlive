#!/usr/bin/ucode
// SPDX-License-Identifier: Apache-2.0
import { popen } from 'fs';

const child = popen('exec nslookup -type=ptr 192.0.2.1 127.0.0.2', 'r');
if (!child) exit(1);
child.read(4096);
child.close();
