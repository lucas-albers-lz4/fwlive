// SPDX-License-Identifier: Apache-2.0
// Extractor-only controls. Calls are never executed.
import { popen } from 'fs';

function readLines(command, accept) {
	const pipe = popen(command, 'r');
	popen('exec /bin/true', 'r');
	popen(command, 'w');
	popen(command, 'r', 1);
	return pipe;
}

readLines('exec uci -q show firewall 2>/dev/null', (line) => line);
readLines('exec nft list ruleset 2>/dev/null', (line) => line);
readLines('exec nft list tables 2>/dev/null', (line) => line);
const command = 'exec nft list ruleset 2>/dev/null';
readLines(command, (line) => line);
