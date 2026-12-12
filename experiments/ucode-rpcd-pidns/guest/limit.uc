#!/usr/bin/ucode
// SPDX-License-Identifier: Apache-2.0
// Direct reader fixture only. No RPC method exposes it.
const block = sprintf('%4096s', 'x');
for (let i = 0; i < 1024; i++)
	print(block);
if (getenv('FW1500_EXTRA') == '1')
	print('x');
