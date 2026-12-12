'use strict';

const BASE = `config zone 'lan'
	option name 'lan'
	list network 'lan'
config zone 'uplink'
	option name 'internet'
	list network 'wan6'
	option log '2'
`;

function firewallBytes(bytes) {
	if (!Number.isSafeInteger(bytes) || bytes < BASE.length)
		throw new RangeError('firewall fixture byte size is below the minimum');
	const lines = [BASE];
	let size = BASE.length;
	for (let i = 0; size < bytes; i++) {
		const rule = `config rule 'fixture_${i}'\n\toption name 'Fixture-${i}'\n\toption src 'lan'\n\toption target 'ACCEPT'\n`;
		if (size + rule.length > bytes)
			break;
		lines.push(rule);
		size += rule.length;
	}
	if (bytes > size) {
		const padding = bytes - size;
		lines.push(padding === 1 ? '\n' : '#' + ' '.repeat(padding - 2) + '\n');
	}
	return lines.join('');
}

function deltaBytes(bytes) {
	const log = "firewall.uplink.log='3'\n";
	const extra = "firewall.uplink.description='";
	const suffix = "'\n";
	const minimum = log.length + extra.length + suffix.length;
	if (bytes === log.length)
		return log;
	if (!Number.isSafeInteger(bytes) || bytes < minimum)
		throw new RangeError('delta fixture byte size is below the minimum');
	return log + extra + 'x'.repeat(bytes - minimum) + suffix;
}

module.exports = { firewallBytes, deltaBytes };
