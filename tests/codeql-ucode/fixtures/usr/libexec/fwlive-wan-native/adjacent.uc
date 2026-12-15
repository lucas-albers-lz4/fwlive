// SPDX-License-Identifier: Apache-2.0
// A matching literal in an unrelated module is outside the contract.
system(['/bin/sh', '-c', 'exec /etc/init.d/firewall reload >&2']);
