// SPDX-License-Identifier: Apache-2.0
// Extractor-only controls. Calls are never executed.
import { popen } from 'fs';

function readLines(command, accept) {
	command = 'exec /bin/true';
	return popen(command, 'r');
}

readLines('exec nft list ruleset 2>/dev/null', (line) => line);
