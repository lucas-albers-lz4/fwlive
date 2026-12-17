// SPDX-License-Identifier: Apache-2.0
// Extractor fixtures only.
import { cursor } from 'uci';

const config = ready ? cursor() : null; cursor();
config?.load('firewall');
config?.load('network');
config?.load('firewall', extra);
config['load']('firewall');
other?.load('firewall');
cursor(extra);
function shadowed(cursor) {
	cursor();
}

function reversed() {
	const config = ready ? null : cursor();
	config?.load('firewall');
}
function unknownFallback() {
	const config = ready ? cursor() : {};
	config?.load('firewall');
}
