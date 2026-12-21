// SPDX-License-Identifier: Apache-2.0
'use strict';

// Private experiment. Complete the transaction before touching the reply
// pipe. The reader may have disappeared during firewall reload.
if (length(ARGV) != 1 || (ARGV[0] != 'enable' && ARGV[0] != 'disable'))
	exit(2);

let run;
try {
	run = loadfile('/usr/libexec/fwlive-wan-native/dispatch-toggle.uc',
		{ raw_mode: true })();
}
catch (e) {
	// Only loading is covered. Once invoked, an exception is inconclusive.
}
const result = type(run) === 'function'
	? run(ARGV[0]) : { kind: 'failure', phase: 'capture' };
printf('%J\t', result);
