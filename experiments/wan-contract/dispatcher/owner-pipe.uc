// SPDX-License-Identifier: Apache-2.0
'use strict';

import { lstat, popen } from 'fs';

// Private experiment. Never retry after launch or use request text to
// construct a command. No new timeout or descendant supervision here.
return function(action) {
	if (action !== 'enable' && action !== 'disable')
		return { kind: 'failure', phase: 'request' };
	if (lstat('/usr/libexec/fwlive-wan-native/reload-owner.uc')?.type !== 'file')
		return { kind: 'failure', phase: 'capture' };
	const pipe = popen(action === 'enable'
		? 'exec /usr/bin/ucode -S /usr/libexec/fwlive-wan-native/reload-owner.uc enable'
		: 'exec /usr/bin/ucode -S /usr/libexec/fwlive-wan-native/reload-owner.uc disable', 'r');
	if (!pipe)
		return { kind: 'failure', phase: 'capture' };

	const unknown = { kind: 'failure', phase: 'transaction' };
	const limit = 4096;
	const text = pipe.read(limit + 1);
	const status = pipe.close();
	if (status !== 0 || !length(text) || length(text) > limit ||
	    index(text, '\t') !== length(text) - 1)
		return unknown;
	return json(text);
};
