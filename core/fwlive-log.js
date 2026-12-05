'use strict';

/**
 * Shared firewall log parsing and filtering (Node CLI + unit tests).
 * Single source for classification: CLASSIFY_SPEC. Regenerate via ./scripts/gen-all.sh.
 */

const CLASSIFY_SPEC = {
	/* Normalization: KV keys whose glued prefix needs a space (fwlive-pingIN=lo → fwlive-ping IN=lo) */
	glueKeys: ['IN', 'OUT', 'SRC', 'DST', 'PROTO', 'SPT', 'DPT', 'LEN', 'MAC', 'TYPE', 'CODE', 'TTL', 'TOS', 'PREC', 'DF'],

	/* Classify trim (not JS String#trim): ASCII space/tab/LF/CR + NBSP (U+00A0). */
	trimWhitespace: [' ', '\t', '\n', '\r', '\u00a0'],

	/* NON_FIREWALL_PREFIX daemon names (matched at message start) */
	nonFirewallPrefixes: ['dnsmasq', 'procd', 'ubusd', 'netifd', 'odhcpd', 'logd', 'dropbear', 'uhttpd', 'hostapd', 'wpad'],
	/* Hyphenated custom nft prefixes (wpad-drop) are firewall names, not daemon tags. */
	nonFirewallPrefixHyphenContinuation: true,

	/* FIREWALL_HINT words */
	firewallHints: ['fw4', 'nft', 'iptables', 'kernel', 'firewall'],

	/* detectAction words — positional layout (do not reorder without updating consumers):
	 *   [0..2] pass aliases → normalizeAction 'pass'
	 *   [3] DROP → 'drop'; [4] REJECT → 'reject'; [5..] DENY|BLOCK → 'block'
	 *   slice(3) = deny-class for DENY_ACTION / inferActionRaw */
	actionWords: ['ACCEPT', 'ALLOW', 'PASS', 'DROP', 'REJECT', 'DENY', 'BLOCK'],

	/* Decision tree — order matters, first match wins */
	rules: [
		{ or: [
			{ and: [ { kv: ['SRC'] }, { kv: ['DST'] } ] },
			{ and: [ { kvAny: ['IN', 'OUT'] }, { kvAny: ['SRC', 'DST', 'PROTO', 'SPT', 'DPT'] } ] },
			{ and: [ { action: 'known' }, { kvAny: ['IN', 'OUT', 'PROTO', 'SRC', 'DST'] } ] }
		]},
		{ and: [ { hint: true }, { action: 'known' } ] },
		{ and: [ { hint: true }, { kvAny: ['IN', 'OUT', 'SRC', 'DST', 'PROTO'] } ] }
	]
};

/* Static trusted configuration: fail once at load/build, never per log line. */
validateClassifySpec(CLASSIFY_SPEC);

/* Compile only the finite KV vocabulary from the validated static rules. */
const KV_HAS_PATTERNS = Object.create(null);

function compileKvHasPatterns(node) {
	const keys = Object.keys(node);
	const operator = keys[0];
	if (operator === 'and' || operator === 'or') {
		for (let i = 0; i < node[operator].length; i++)
			compileKvHasPatterns(node[operator][i]);
		return;
	}
	if (operator !== 'kv' && operator !== 'kvAny')
		return;

	const names = node[operator];
	for (let i = 0; i < names.length; i++) {
		const name = names[i];
		if (!Object.prototype.hasOwnProperty.call(KV_HAS_PATTERNS, name))
			KV_HAS_PATTERNS[name] = new RegExp('(^|[^A-Za-z0-9_])' + name + '=');
	}
}

for (let i = 0; i < CLASSIFY_SPEC.rules.length; i++)
	compileKvHasPatterns(CLASSIFY_SPEC.rules[i]);

function validateClassifySpec(spec) {
	const validateNode = function(node) {
		if (!node || typeof node !== 'object' || Array.isArray(node))
			throw new Error('CLASSIFY_SPEC node must be an object');
		const keys = Object.keys(node);
		if (keys.length !== 1)
			throw new Error('CLASSIFY_SPEC node must have exactly one key: ' + JSON.stringify(node));
		const key = keys[0];
		if (key === 'and' || key === 'or') {
			const children = node[key];
			if (!Array.isArray(children))
				throw new Error('CLASSIFY_SPEC ' + key + ' node must be an array');
			if (children.length === 0)
				throw new Error('CLASSIFY_SPEC ' + key + ' node must be a non-empty array');
			for (let i = 0; i < children.length; i++)
				validateNode(children[i]);
			return;
		}
		if (key === 'kv' || key === 'kvAny') {
			const values = node[key];
			let valid = Array.isArray(values) && values.length > 0;
			for (let i = 0; valid && i < values.length; i++) {
				if (typeof values[i] !== 'string' || values[i].trim().length === 0)
					valid = false;
			}
			if (!valid)
				throw new Error('CLASSIFY_SPEC ' + key + ' predicate must be a non-empty array of non-empty strings');
			for (let i = 0; i < values.length; i++) {
				if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(values[i]))
					throw new Error('CLASSIFY_SPEC ' + key + ' predicate contains an invalid KV name');
			}
			return;
		}
		if (key === 'action') {
			if (node.action !== 'known')
				throw new Error('CLASSIFY_SPEC action predicate must be "known"');
			return;
		}
		if (key === 'hint') {
			if (node.hint !== true)
				throw new Error('CLASSIFY_SPEC hint predicate must be true');
			return;
		}
		throw new Error('unrecognised CLASSIFY_SPEC predicate node: ' + JSON.stringify(node));
	};

	if (!Array.isArray(spec.rules) || spec.rules.length === 0)
		throw new Error('CLASSIFY_SPEC rules must be a non-empty array');
	for (let i = 0; i < spec.rules.length; i++)
		validateNode(spec.rules[i]);
}

function wordPattern(words) {
	const alt = words.join('|');
	return new RegExp('(^|[^A-Za-z0-9_])(' + alt + ')([^A-Za-z0-9_]|$)', 'i');
}

/** Presence of `K=` in the normalized message — matches shell `_has_kv`, empty values included. */
function kvHas(msg, key) {
	if (typeof key === 'string' && Object.prototype.hasOwnProperty.call(KV_HAS_PATTERNS, key))
		return KV_HAS_PATTERNS[key].test(msg);

	/* Preserve kvHas's public behavior for direct, non-spec callers without
	 * retaining arbitrary keys in a module-lifetime cache. */
	return new RegExp('(^|[^A-Za-z0-9_])' + key + '=').test(msg);
}

/* ---- spec-derived classification regexes (explicit boundaries, no \\b) ---- */
const NON_FIREWALL_PREFIX = new RegExp(
	'^(' + CLASSIFY_SPEC.nonFirewallPrefixes.join('|') + ')(' +
		(CLASSIFY_SPEC.nonFirewallPrefixHyphenContinuation ? '[^A-Za-z0-9_-]' : '[^A-Za-z0-9_]') + '|$)',
	'i'
);
const FIREWALL_HINT = wordPattern(CLASSIFY_SPEC.firewallHints);
const ACTION_RE = wordPattern(CLASSIFY_SPEC.actionWords);
const PASS_ACTION_WORDS = CLASSIFY_SPEC.actionWords.slice(0, 3); /* ACCEPT|ALLOW|PASS */
const DENY_CLASS_WORDS = CLASSIFY_SPEC.actionWords.slice(3); /* DROP|REJECT|DENY|BLOCK — pinned */
const DENY_ACTION = wordPattern(DENY_CLASS_WORDS);
/* Underscore is a word character, so ACTION_RE misses reject_from_wan and
 * wan_reject. Treat the deny word as an underscore-delimited segment. */
const DENY_ACTION_UNDERSCORE = new RegExp(
	'(?:^|[^A-Za-z0-9])(?:' + DENY_CLASS_WORDS.join('|') + ')(?:[^A-Za-z0-9]|$)',
	'i'
);
const MAX_DATE_SECONDS = 8640000000000;

/* Kernel nf_log may append trailer KVs such as WINDOW=… RES=0x00 URGP=0
 * and an OPT (...) dump after the TCP flag words. Match a standalone flag
 * run (not a hyphenated KV value such as IN=br-ACK) and allow the OPT
 * trailer. parseFlags strips KEY=value spans before applying this. */
const TCP_FLAG_TAIL = /(?:^|\s)((?:SYN|ACK|FIN|RST|PSH|URG|ECE|CWR)(?:\s+(?:SYN|ACK|FIN|RST|PSH|URG|ECE|CWR))*)(?:\s+OPT\s+\([^)]*\))?\s*$/i;
/* Glue only at the first KEY=. Exact-case glueKeys. */
const NETFILTER_KV_GLUE = /(IN|OUT|SRC|DST|PROTO|SPT|DPT|LEN|MAC|TYPE|CODE|TTL|TOS|PREC|DF)=/;
const KV_SPAN = /\b[A-Z][A-Z0-9_]*=[^\s]+/g;

/** Drop KEY=value spans so verdict/flag words inside interface names are ignored. */
function stripKvSpans(message) {
	return String(message).replace(KV_SPAN, '');
}

function isClassifyActionWord(token) {
	return CLASSIFY_SPEC.actionWords.indexOf((token || '').toUpperCase()) >= 0;
}

/** Drop parseRuleHint prefix so hyphenated UCI names (Allow-Ping) are not verdicts. */
function messageForDetectAction(message) {
	let msg = normalizeNetfilterMessage(message || '').trim();
	const nativeTimestamp = /^\[\s*[\d.]+\]\s*/.test(msg);
	msg = msg.replace(/^\[\s*[\d.]+\]\s*/, '');

	/* A native multiword nft prefix is a name unless it starts with a verdict. */
	if (nativeTimestamp) {
		const nativePrefix = msg.match(/^([A-Za-z0-9_.-]+)(?:[ \t]+[A-Za-z0-9_.-]+)+(?:[ \t]+|:+[ \t]*)(?=IN=|OUT=|SRC=|DST=|PROTO=)/);
		if (nativePrefix && !isClassifyActionWord(nativePrefix[1]))
			return msg.slice(nativePrefix[0].length);
	}

	if (/^fw4:\s*/i.test(msg))
		msg = msg.replace(/^fw4:\s*/i, '');

	const beforeKv = msg.match(/^([A-Za-z0-9_.-]+)(?::|\s+)(?=IN=|OUT=|SRC=|DST=|PROTO=)/);
	if (beforeKv && !isClassifyActionWord(beforeKv[1]))
		return msg.slice(beforeKv[0].length);

	const colon = msg.match(/^([A-Za-z0-9_.-]+):/);
	if (colon) {
		const tag = colon[1].toLowerCase();
		if (tag !== 'kernel' && tag !== 'iptables' && !isClassifyActionWord(colon[1]))
			return msg.slice(colon[0].length).replace(/^\s*/, '');
	}

	return msg;
}

/** nft log prefixes are concatenated with IN= in kernel lines (e.g. fwlive-pingIN=lo). */
function normalizeNetfilterMessage(message) {
	if (typeof message !== 'string')
		message = '';
	const match = NETFILTER_KV_GLUE.exec(message);
	if (!match)
		return message;
	const idx = match.index;
	if (idx === 0)
		return message;
	const prev = message.charAt(idx - 1);
	if (/\s/.test(prev))
		return message;
	return message.slice(0, idx) + ' ' + message.slice(idx);
}

function parseKeyValueLog(message) {
	const out = {};
	/* Non-empty values only — dual KV semantics vs presence-based classify (kvHas).
	 * First occurrence wins so outer SRC/DST/PROTO/LEN beat a quoted inner packet. */
	const re = /\b([A-Z]+)=([^\s]+)/g;
	const normalized = normalizeNetfilterMessage(message);
	let match;

	while ((match = re.exec(normalized)) !== null) {
		if (out[match[1]] === undefined)
			out[match[1]] = match[2];
	}

	return out;
}

/** Spec-derived action detection; m[2] is the word (group 1/3 are the boundaries). */
function detectAction(message) {
	const m = stripKvSpans(messageForDetectAction(message)).match(ACTION_RE);
	return m ? m[2].toUpperCase() : 'UNKNOWN';
}

function evaluateClassifySpec(message, actionRaw) {
	const msg = normalizeNetfilterMessage(message || '');
	const action = actionRaw === undefined ? detectAction(msg) : actionRaw;
	const has = function(key) { return kvHas(msg, key); };
	const hasAny = function(keys) {
		for (let i = 0; i < keys.length; i++) {
			if (has(keys[i]))
				return true;
		}
		return false;
	};

	const pred = {
		kv: function(c) {
			for (let i = 0; i < c.kv.length; i++) {
				if (!has(c.kv[i]))
					return false;
			}
			return true;
		},
		kvAny: function(c) { return hasAny(c.kvAny); },
		action: function(c) { return (c.action === 'known') ? action !== 'UNKNOWN' : true; },
		hint: function() { return FIREWALL_HINT.test(msg); }
	};

	const evalNode = function(node) {
		const keys = Object.keys(node);
		const key = keys[0];
		if (key === 'and') {
			for (let i = 0; i < node.and.length; i++) {
				if (!evalNode(node.and[i]))
					return false;
			}
			return true;
		}
		if (key === 'or') {
			for (let i = 0; i < node.or.length; i++) {
				if (evalNode(node.or[i]))
					return true;
			}
			return false;
		}
		return pred[key](node);
	};

	for (let i = 0; i < CLASSIFY_SPEC.rules.length; i++) {
		if (evalNode(CLASSIFY_SPEC.rules[i]))
			return true;
	}
	return false;
}

function normalizeAction(raw) {
	const a = (raw || '').toUpperCase();
	if (PASS_ACTION_WORDS.indexOf(a) >= 0)
		return 'pass';
	if (a === CLASSIFY_SPEC.actionWords[3]) /* DROP */
		return 'drop';
	if (a === CLASSIFY_SPEC.actionWords[4]) /* REJECT */
		return 'reject';
	if (DENY_CLASS_WORDS.indexOf(a) >= 0) /* DENY|BLOCK */
		return 'block';
	return 'unknown';
}

/* Stock fw4 zone log prefixes describe a zone verdict, without a named rule. */
const FW4_ZONE_LOG_PREFIX = /^((drop|reject) [A-Za-z0-9_.-]+ (in|out|forward)|drop [A-Za-z0-9_.-]+ invalid ct state):$/;

/** Extract nft/fw4 log prefix or tag (e.g. fwlive-ping, fwlive-test, fw4). */
function parseRuleHint(message) {
	let msg = normalizeNetfilterMessage(message || '').trim();
	const nativeTimestamp = /^\[\s*[\d.]+\]\s*/.test(msg);
	msg = msg.replace(/^\[\s*[\d.]+\]\s*/, '');

	if (/^fw4:\s*/i.test(msg))
		return 'fw4';

	/* Native kernel timestamps can precede nft prefixes containing spaces. */
	if (nativeTimestamp) {
		const nativePrefix = msg.match(/^([A-Za-z0-9_.-]+(?:[ \t]+[A-Za-z0-9_.-]+)+)(?:[ \t]+|:+[ \t]*)(?=IN=|OUT=|SRC=|DST=|PROTO=)/);
		if (nativePrefix)
			return FW4_ZONE_LOG_PREFIX.test(nativePrefix[0].trim()) ? '' : nativePrefix[1];
	}

	const beforeKv = msg.match(/^([A-Za-z0-9_.-]+)(?::|\s+)(?=IN=|OUT=|SRC=|DST=|PROTO=)/);
	if (beforeKv)
		return beforeKv[1];

	const colon = msg.match(/^([A-Za-z0-9_.-]+):/);
	if (colon) {
		const tag = colon[1].toLowerCase();
		if (tag !== 'kernel' && tag !== 'iptables')
			return colon[1];
	}

	return '';
}

/** Display label for rule_hint (UCI resolve deferred; cosmetic for now). */
function formatRuleLabel(hint) {
	if (!hint)
		return '';

	if (hint === 'fw4')
		return 'Firewall4';

	return hint.replace(/-/g, ' ');
}

/** Action is UNKNOWN unless a verdict word is present. nft `log` does not print the verdict. */
function inferActionRaw(_message, _kv, actionRaw) {
	if (actionRaw && actionRaw !== 'UNKNOWN')
		return actionRaw;

	return 'UNKNOWN';
}

function parseFlags(message, kv) {
	if (kv.TCPFLAGS)
		return kv.TCPFLAGS;
	if (kv.FLAGS)
		return kv.FLAGS;

	const m = stripKvSpans(message).match(TCP_FLAG_TAIL);
	if (!m)
		return '';

	return m[1].trim().toUpperCase().replace(/\s+/g, ',');
}

function parseLength(kv) {
	const len = kv.LEN || kv.LENGTH || '';
	if (!len)
		return null;

	const n = parseInt(len, 10);
	return Number.isFinite(n) ? n : null;
}

function timestampUnix(entry, timeUnit) {
	if (!entry || entry.time == null || entry.time === '')
		return null;

	if (typeof entry.time === 'string' && /^\d{4}-\d{2}-\d{2}[T ]/.test(entry.time)) {
		const ms = new Date(entry.time).getTime();
		if (Number.isFinite(ms)) {
			const unix = Math.floor(ms / 1000);
			return Math.abs(unix) <= MAX_DATE_SECONDS ? unix : null;
		}
	}

	const n = Number(entry.time);
	if (!Number.isFinite(n))
		return null;

	const unix = Math.floor(timeUnit === 'ms' || Math.abs(n) > 1e12 ? n / 1000 : n);
	return Math.abs(unix) <= MAX_DATE_SECONDS ? unix : null;
}

function formatTimestampDisplay(entry, timeUnit) {
	const unix = timestampUnix(entry, timeUnit);
	if (unix == null)
		return '';

	return new Date(unix * 1000).toISOString();
}

function classifyTrim(s) {
	const ws = CLASSIFY_SPEC.trimWhitespace;
	let start = 0;
	let end = s.length;
	while (start < end && ws.indexOf(s.charAt(start)) >= 0)
		start++;
	while (end > start && ws.indexOf(s.charAt(end - 1)) >= 0)
		end--;
	return s.slice(start, end);
}

function isFirewallEvent(entry) {
	const msg = classifyTrim(normalizeNetfilterMessage((entry && entry.msg) || ''));
	if (!msg)
		return false;

	/* Spec-derived prefix guard: explicit boundary + /i (matches shell case-insensitive). */
	if (NON_FIREWALL_PREFIX.test(msg))
		return false;

	return evaluateClassifySpec(msg);
}

function makeEntryId(entry, tsUnix, action, src, dst, sport, dport, proto, ifaceIn, ifaceOut) {
	if (entry && entry.id != null && entry.id !== '')
		return 'log:' + entry.id;

	return [tsUnix, action, src, dst, sport, dport, proto, ifaceIn, ifaceOut, entry.msg || ''].join('|');
}

function extractAddrs(kv) {
	return {
		src: kv.SRC || '',
		dst: kv.DST || '',
		sport: kv.SPT || '',
		dport: kv.DPT || ''
	};
}

function extractIfaces(kv) {
	const ifaceIn = kv.IN || '';
	const ifaceOut = kv.OUT || '';
	return {
		ifaceIn: ifaceIn,
		ifaceOut: ifaceOut,
		iface: ifaceIn || ifaceOut || '',
		dir: ifaceIn && ifaceOut ? 'forward' : (ifaceIn ? 'in' : (ifaceOut ? 'out' : 'unknown'))
	};
}

function normalizeEntry(entry, timeUnit) {
	const message = normalizeNetfilterMessage(entry.msg || '');
	const kv = parseKeyValueLog(message);
	const tsUnix = timestampUnix(entry, timeUnit);
	const tsDisplay = formatTimestampDisplay(entry, timeUnit);
	const proto = (kv.PROTO || '').toUpperCase();
	const actionRaw = inferActionRaw(message, kv, detectAction(message));
	const action = normalizeAction(actionRaw);
	const addrs = extractAddrs(kv);
	const ifs = extractIfaces(kv);
	const flags = parseFlags(message, kv);
	const length = parseLength(kv);
	const ruleHint = parseRuleHint(message);
	const ruleLabel = formatRuleLabel(ruleHint);

	return {
		id: makeEntryId(entry, tsUnix, action, addrs.src, addrs.dst, addrs.sport, addrs.dport, proto, ifs.ifaceIn, ifs.ifaceOut),
		log_id: entry && entry.id != null ? Number(entry.id) : null,
		timestamp: tsUnix,
		timestamp_display: tsDisplay,
		rule_hint: ruleHint,
		rule_label: ruleLabel,
		action: action,
		action_raw: actionRaw,
		interface: ifs.iface,
		interface_in: ifs.ifaceIn,
		interface_out: ifs.ifaceOut,
		direction: ifs.dir,
		proto: proto,
		src: addrs.src,
		sport: addrs.sport,
		dst: addrs.dst,
		dport: addrs.dport,
		flags: flags,
		length: length,
		message: entry.msg || ''
	};
}

/** Leading `!` negates the predicate (is not / not contains). */
function parseFilterValue(val) {
	const s = (val || '').trim();
	if (!s)
		return { negate: false, value: '' };

	if (s.charAt(0) === '!')
		return { negate: true, value: s.slice(1).trim() };

	return { negate: false, value: s };
}

function toggleFilterNegation(val) {
	const p = parseFilterValue(val);
	if (!p.value)
		return val;

	return p.negate ? p.value : '!' + p.value;
}

function formatFilterChipLabel(field, val) {
	const p = parseFilterValue(val);
	if (!p.value)
		return '';

	return field + ': ' + val;
}

function matchesTextField(haystack, spec) {
	const p = parseFilterValue(spec);
	if (!p.value)
		return true;

	const hit = (haystack || '').toLowerCase().indexOf(p.value.toLowerCase()) !== -1;
	return p.negate ? !hit : hit;
}

function matchesExactField(haystack, spec) {
	const p = parseFilterValue(spec);
	if (!p.value)
		return true;

	const want = p.value.toUpperCase();
	const got = (haystack || '').toUpperCase();
	const hit = got === want;
	return p.negate ? !hit : hit;
}

function matchesQueryField(row, spec) {
	const p = parseFilterValue(spec);
	if (!p.value)
		return true;

	const keys = Object.keys(row);
	const parts = [];
	for (let i = 0; i < keys.length; i++)
		parts.push(row[keys[i]]);
	const blob = parts.join(' ').toLowerCase();
	const hit = blob.indexOf(p.value.toLowerCase()) !== -1;
	return p.negate ? !hit : hit;
}

function matchesActionField(row, spec) {
	const p = parseFilterValue(spec);
	if (!p.value)
		return true;

	const want = p.value.toLowerCase();
	const hit = row.action === want
		|| (row.action_raw || '').toUpperCase() === p.value.toUpperCase();
	return p.negate ? !hit : hit;
}

function matchesInterfaceField(row, spec) {
	const p = parseFilterValue(spec);
	if (!p.value)
		return true;

	const iface = p.value;
	const hit = row.interface === iface
		|| row.interface_in === iface
		|| row.interface_out === iface;
	return p.negate ? !hit : hit;
}

function matchesFilter(row, filters) {
	if (filters.q && !matchesQueryField(row, filters.q))
		return false;
	if (filters.action && !matchesActionField(row, filters.action))
		return false;
	if (filters.interface && !matchesInterfaceField(row, filters.interface))
		return false;
	if (filters.proto && !matchesExactField(row.proto, filters.proto))
		return false;
	if (filters.src && !matchesTextField(row.src, filters.src))
		return false;
	if (filters.dst && !matchesTextField(row.dst, filters.dst))
		return false;
	if (filters.sport && !matchesExactField(row.sport, filters.sport))
		return false;
	if (filters.dport && !matchesExactField(row.dport, filters.dport))
		return false;
	return true;
}

function actionRowClass(action) {
	const a = (action || '').toLowerCase();
	if (a === 'drop' || a === 'reject' || a === 'block')
		return 'fwlive-action fwlive-deny';
	if (a === 'pass')
		return 'fwlive-action fwlive-pass';
	return 'fwlive-action fwlive-unknown';
}

function filterLogEntries(entries, options) {
	const opts = options || {};
	const list = Array.isArray(entries) ? entries : [];
	const out = [];
	const seen = {};

	for (let i = 0; i < list.length; i++) {
		const raw = list[i];
		if (!isFirewallEvent(raw))
			continue;

		const row = normalizeEntry(raw);
		if (seen[row.id])
			continue;
		seen[row.id] = true;
		out.push(row);
	}

	const max = opts.maxHistory || out.length;
	return out.slice(-max);
}

function statsLogEntries(entries) {
	const list = Array.isArray(entries) ? entries : [];
	let firewall = 0;
	let noise = 0;

	for (let i = 0; i < list.length; i++) {
		if (isFirewallEvent(list[i]))
			firewall++;
		else
			noise++;
	}

	return { total: list.length, firewall: firewall, noise: noise };
}

function readInputPayload(buffer) {
	const text = buffer.trim();
	if (!text)
		return { log: [] };

	const parsed = JSON.parse(text);
	if (Array.isArray(parsed))
		return { log: parsed };
	if (parsed && Array.isArray(parsed.log))
		return parsed;
	return { log: [] };
}

function cliMain(argv) {
	const cmd = argv[2] || 'filter';
	const fs = require('node:fs');

	function runOn(text) {
		const payload = readInputPayload(text);
		if (cmd === 'stats') {
			console.log(JSON.stringify(statsLogEntries(payload.log), null, 2));
			return;
		}
		const rows = filterLogEntries(payload.log);
		console.log(JSON.stringify(rows, null, 2));
	}

	const file = argv[3];
	if (file) {
		runOn(fs.readFileSync(file, 'utf8'));
		return;
	}

	if (process.stdin.isTTY) {
		console.error('usage: node core/fwlive-log.js <filter|stats> [file.json]');
		console.error('       ... | node core/fwlive-log.js filter');
		process.exit(1);
	}

	const chunks = [];
	process.stdin.setEncoding('utf8');
	process.stdin.on('data', (c) => chunks.push(c));
	process.stdin.on('end', () => runOn(chunks.join('')));
}

module.exports = {
	normalizeNetfilterMessage,
	parseKeyValueLog,
	parseRuleHint,
	formatRuleLabel,
	detectAction,
	messageForDetectAction,
	stripKvSpans,
	inferActionRaw,
	normalizeAction,
	parseFlags,
	parseLength,
	timestampUnix,
	formatTimestampDisplay,
	isFirewallEvent,
	evaluateClassifySpec,
	validateClassifySpec,
	wordPattern,
	kvHas,
	normalizeEntry,
	parseFilterValue,
	toggleFilterNegation,
	formatFilterChipLabel,
	matchesFilter,
	actionRowClass,
	filterLogEntries,
	statsLogEntries,
	readInputPayload,
	CLASSIFY_SPEC,
	NON_FIREWALL_PREFIX,
	FIREWALL_HINT,
	ACTION_RE,
	DENY_ACTION,
	DENY_ACTION_UNDERSCORE,
	FW4_ZONE_LOG_PREFIX,
	NETFILTER_KV_GLUE
};

if (require.main === module)
	cliMain(process.argv);
