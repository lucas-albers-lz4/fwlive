// SPDX-License-Identifier: Apache-2.0
'use strict';

// Use the installed decoders directly. installedState() could create
// directories or a missing lock, so supply the read paths explicitly.
import { readGeneration, readReloadIntent } from '/usr/libexec/fwlive-wan-native/state.uc';
import { sampleIntent } from './observe-intent.uc';

const state = {
	uid: 0,
	generation: '/var/run/fwlive/wan-log-generation',
	intent: '/var/run/fwlive/wan-log-reload-intent'
};
const result = sampleIntent(null, () => readGeneration(state), () => readReloadIntent(state));
if (ARGV[0] === 'absent')
	assert(result.evidence === 'absent');
else
	assert(result.evidence === 'unconfirmed' && result.action === ARGV[0] &&
		result.seconds === 0 && result.level === 'recent');
printf('PASS observation %J\n', result);
