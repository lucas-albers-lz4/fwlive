// SPDX-License-Identifier: Apache-2.0
// Mirror the nested reload callback in both shipped entry modules.
const result = transactInstalled(action, () =>
	system(['/bin/sh', '-c', 'exec /etc/init.d/firewall reload >&2']) === 0,
	expected);
