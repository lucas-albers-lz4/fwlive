// SPDX-License-Identifier: Apache-2.0
// Lab replacement for the pinned legacy module's readAuthorized function.
function readAuthorized(series, lines, source) {
	if (type(lines) != 'int' || lines < 1 || lines > 2000)
		exit(1);
	const expected = sprintf('%J', source);
	if (!source || sprintf('%J', resolveAgain(series, source)) != expected)
		exit(1);

	const guard = '/tmp/fw1502-legacy-owner/guard';
	const pid = readlink('/proc/self');
	if (type(pid) != 'string' || !match(pid, /^[1-9][0-9]*$/))
		exit(1);
	const reply = source.kind == 'file'
		? captureReply([guard, 'file', pid, lines, source.dev.major, source.dev.minor, source.inode], 2000, true)
		: captureReply([guard, 'source', pid, lines], 5500, false);
	if (!reply)
		exit(1);
	if (sprintf('%J', resolveAgain(series, source)) != expected) {
		reply.file.close();
		exit(1);
	}
	if (!publishReply(reply, [guard, 'publish', pid]))
		exit(1);
	exit(reply.status);
}
