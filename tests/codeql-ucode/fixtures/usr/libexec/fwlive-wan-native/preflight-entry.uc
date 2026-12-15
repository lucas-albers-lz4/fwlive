// SPDX-License-Identifier: Apache-2.0
// Extractor inputs only. The test does not execute these calls.
system(['/bin/sh', '-c', 'exec /etc/init.d/firewall reload >&2']);
system(['/bin/sh', '-c', 'exec /bin/true']);
const command = ['/bin/sh', '-c', 'exec /etc/init.d/firewall reload >&2'];
system(command);
system(['/bin/sh', '-c', 'exec /etc/init.d/firewall reload >&2\n']);
