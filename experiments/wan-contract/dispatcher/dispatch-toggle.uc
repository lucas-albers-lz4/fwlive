// SPDX-License-Identifier: Apache-2.0
'use strict';

// Host prototype. Use the installed interfaces inside the private namespace.
import { runToggle } from './native-owner.uc';
import { installedIdentity, transactInstalled } from './lifecycle.uc';

return function(action) {
	return runToggle(action, {
		config: '/etc/config', observer: '/tmp/.uci', overrides: '/var/run/uci'
	}, null, installedIdentity, (method, expected) =>
		transactInstalled(method, () =>
			system(['/bin/sh', '-c', 'exec /etc/init.d/firewall reload >&2']) === 0,
			expected));
};
