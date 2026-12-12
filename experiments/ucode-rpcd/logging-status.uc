'use strict';

// SPDX-License-Identifier: Apache-2.0

import { readfile, stat } from 'fs';

const PROC_PATHS = {
	ipv4Log: '/proc/sys/net/netfilter/nf_log/2',
	ipv6Log: '/proc/sys/net/netfilter/nf_log/10',
	ipv6Addresses: '/proc/net/if_inet6',
	ipv4Tables: '/proc/net/ip_tables_names',
	ipv6Tables: '/proc/net/ip6_tables_names',
	meminfo: '/proc/meminfo',
	cpuinfo: '/proc/cpuinfo'
};

const BACKEND_BYTES = 256;
const TABLE_BYTES = 65536;
const MEMINFO_BYTES = 16384;
const CPUINFO_BYTES = 1024 * 1024;

function procText(path, limit) {
	if (stat(path)?.type != 'file')
		return '';
	return readfile(path, limit + 1) ?? '';
}

function loggerReady(path) {
	const raw = procText(path, BACKEND_BYTES);
	if (length(raw) > BACKEND_BYTES)
		return false;
	const value = replace(replace(raw, /^[[:space:]]+/, ''), /[[:space:]]+$/, '');
	return length(value) > 0 && lc(value) != 'none';
}

function hasContent(raw) {
	return !!match(raw, /[^[:space:]]/);
}

function weakDevice(paths) {
	const memory = procText(paths.meminfo, MEMINFO_BYTES);
	const processors = procText(paths.cpuinfo, CPUINFO_BYTES);
	if (length(memory) > MEMINFO_BYTES || length(processors) > CPUINFO_BYTES)
		return false;

	let memTotal = null;
	for (let line in split(memory, '\n')) {
		const found = match(line, /^MemTotal:[[:space:]]*([^[:space:]]*)/);
		if (found) {
			memTotal = found[1];
			break;
		}
	}
	if (!match(memTotal, /^[0-9]+$/))
		return false;

	let cores = 0;
	for (let line in split(processors, '\n')) {
		if (match(line, /^processor[[:space:]].*:/))
			cores++;
	}
	return cores > 0 && (int(memTotal, 10) < 262144 || cores == 1);
}

// Convert the typed value to the text returned by uci get. The CLI joins
// list elements with spaces and quotes list elements containing whitespace.
function legacyValue(value) {
	if (type(value) == 'array')
		value = join(' ', map(value, (item) => {
			if (match(item, /[ \t\r\n]/))
				return "'" + replace(item, /'/g, "'\\''") + "'";
			return item;
		}));
	return type(value) == 'string' ? rtrim(value, '\n') : '';
}

function wanSelection(config) {
	let zone = null;
	let section = null;
	let ordinal = 0;
	const candidates = [];

	config?.foreach('firewall', 'zone', (current) => {
		// libuci's @zone[N] indexes all zones, including named sections.
		const id = current['.anonymous'] ? '@zone[' + ordinal + ']' : current['.name'];
		ordinal++;
		const name = legacyValue(current.name) || id;
		const network = legacyValue(current.network) || name;
		push(candidates, name);
		if (name != 'wan' && !match(' ' + network + ' ', / wan6? /))
			return true;

		zone = id;
		section = current;
		return false;
	});

	return { zone, section, candidates };
}

export function loggingStatus(config, paths) {
	paths ??= PROC_PATHS;
	const selection = wanSelection(config);
	const log = legacyValue(selection.section?.log);
	const wanLog = length(log) <= 10 && !!match(log, /^[0-9]+$/) && (int(log, 10) & 1) == 1;
	const ipv4 = loggerReady(paths.ipv4Log);
	const addresses = procText(paths.ipv6Addresses, TABLE_BYTES);
	// Treat an oversized IPv6 inventory as possibly populated.
	const needsIpv6 = length(addresses) > TABLE_BYTES || hasContent(addresses);
	const ipv6 = !needsIpv6 || loggerReady(paths.ipv6Log);

	const blockers = [];
	if (selection.zone == null)
		push(blockers, 'no_wan_zone');
	if (!ipv4)
		push(blockers, 'nf_log_ipv4_missing');
	if (!ipv6)
		push(blockers, 'nf_log_ipv6_missing');

	const legacyTables = hasContent(procText(paths.ipv4Tables, TABLE_BYTES)) ||
		hasContent(procText(paths.ipv6Tables, TABLE_BYTES));

	return {
		wan_zone: selection.zone,
		wan_zone_candidates: selection.candidates,
		wan_log: wanLog,
		wan_log_limit: legacyValue(selection.section?.log_limit) || null,
		nf_log_ipv4: ipv4,
		nf_log_ipv6: ipv6,
		ready: selection.zone != null && wanLog && ipv4 && ipv6,
		weak_device: weakDevice(paths),
		blockers,
		warnings: legacyTables ? ['legacy_iptables_detected'] : []
	};
};
