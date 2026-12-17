// SPDX-License-Identifier: Apache-2.0

const summary = ARGV[1];
if (length(ARGV) != 2 || !match(ARGV[0], /^[0-9]{1,4}$/))
	exit(1);
const lines = int(ARGV[0], 10);
const duplicate = [ARGV[0], ARGV[0]];
const wrongIndex = ARGV[2];
const dynamicIndex = ARGV[lines];
const wrongArity = length(ARGV) != 3;
const extraArgument = length(ARGV, 0) != 2;

function localLength(length) {
	return length(ARGV) != 2;
}
