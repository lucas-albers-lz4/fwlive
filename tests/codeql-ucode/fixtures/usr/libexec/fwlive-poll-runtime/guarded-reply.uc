// SPDX-License-Identifier: Apache-2.0

if (length(ARGV) != 1 || !match(ARGV[0], /^[0-9]{1,4}$/))
	exit(1);
const lines = int(ARGV[0]);

function localArgv(ARGV) {
	return length(ARGV) != 1 || ARGV[0] == '';
}
