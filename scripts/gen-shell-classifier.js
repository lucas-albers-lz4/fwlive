#!/usr/bin/env node
'use strict';

/**
 * Emit the POSIX shell wrapper and standalone awk program used by
 * fwlive-is-firewall-event.sh from core CLASSIFY_SPEC.
 * Usage: node scripts/gen-shell-classifier.js > path/to/fwlive-is-firewall-event.sh
 *        node scripts/gen-shell-classifier.js --awk > path/to/fwlive-is-firewall-event.awk
 *
 * The generated classifier is one BusyBox-awk program (constant process
 * count per poll, not O(entries)). is_firewall_event_msg stays as the
 * single-message API for tests / z3; the filter uses MODE=json_reply and keeps
 * MODE=json as a comma-joined record fragment (no array wrapper or newline).
 */

const path = require('node:path');
const core = require(path.join(__dirname, '..', 'core', 'fwlive-log.js'));
const SPEC = core.CLASSIFY_SPEC;

/**
 * Pull token/lookahead atoms from parseRuleHint() so awk summary_rule cannot
 * list a prefix the table Rule column would leave blank. POSIX awk has no
 * lookahead; match the KV key to select the branch, then slice only token plus
 * delimiter so the first key remains (JS uses (?=KV)). Do not edit parseRuleHint.
 */
function ruleHintFromParseRuleHint() {
	const src = core.parseRuleHint.toString();
	const beforeKv = src.match(/msg\.match\(\/\^\(\[([^\]]+)\]\+\)\(\?::\|\\s\+\)\(\?=([^)]+)\)\/\)/);
	if (!beforeKv)
		throw new Error('parseRuleHint beforeKv lookahead regex not found');
	const colon = src.match(/msg\.match\(\/\^\(\[([^\]]+)\]\+\):\/\)/);
	if (!colon)
		throw new Error('parseRuleHint colon-tag regex not found');
	if (colon[1] !== beforeKv[1])
		throw new Error('parseRuleHint token class mismatch (beforeKv vs colon)');
	if (!/tag !== 'kernel' && tag !== 'iptables'/.test(src))
		throw new Error('parseRuleHint kernel/iptables colon reject not found');
	return {
		tokenClassAwk: '[' + beforeKv[1] + ']',
		lookaheadKv: beforeKv[2]
	};
}

function awkEscapeAlt(words) {
	return words.join('|');
}

/** CLASSIFY_SPEC.trimWhitespace → awk regex atom. ASCII in a class; UTF-8 as octal bytes. */
function awkTrimPattern(chars) {
	const ascii = [];
	const multi = [];
	for (let i = 0; i < chars.length; i++) {
		const ch = chars[i];
		const code = ch.charCodeAt(0);
		if (code < 128) {
			if (ch === '\t')
				ascii.push('\\t');
			else if (ch === '\n')
				ascii.push('\\n');
			else if (ch === '\r')
				ascii.push('\\r');
			else
				ascii.push(ch);
		} else {
			const buf = Buffer.from(ch, 'utf8');
			let oct = '';
			for (let j = 0; j < buf.length; j++) {
				let o = buf[j].toString(8);
				while (o.length < 3)
					o = '0' + o;
				oct += '\\' + o;
			}
			multi.push(oct);
		}
	}
	const parts = [];
	if (ascii.length)
		parts.push('[' + ascii.join('') + ']');
	for (let i = 0; i < multi.length; i++)
		parts.push(multi[i]);
	return '(' + parts.join('|') + ')';
}

function validateAwkNode(node) {
	core.validateClassifySpec({ rules: [node] });
	return Object.keys(node)[0];
}

function emitAwkPred(node) {
	const key = validateAwkNode(node);
	if (key === 'kv')
		return node.kv.map(function(k) { return 'has_kv(s, "' + k + '")'; }).join(' && ');
	if (key === 'kvAny')
		return '(' + node.kvAny.map(function(k) { return 'has_kv(s, "' + k + '")'; }).join(' || ') + ')';
	if (key === 'action')
		return 'action != "UNKNOWN"';
	if (key === 'hint')
		return 'has_hint(s)';
	throw new Error('unrecognised CLASSIFY_SPEC predicate node: ' + JSON.stringify(node));
}

function emitAwkExpr(node) {
	const key = validateAwkNode(node);
	if (key === 'and')
		return '(' + node.and.map(emitAwkExpr).join(' && ') + ')';
	if (key === 'or')
		return '(' + node.or.map(emitAwkExpr).join(' || ') + ')';
	return emitAwkPred(node);
}

function emitAwkRules(rules) {
	const lines = [];
	const sourceRules = rules === undefined ? SPEC.rules : rules;
	if (!Array.isArray(sourceRules) || sourceRules.length === 0)
		throw new Error('CLASSIFY_SPEC rules must be a non-empty array');
	for (let i = 0; i < sourceRules.length; i++)
		lines.push('\tif (' + emitAwkExpr(sourceRules[i]) + ') return 1');
	return lines.join('\n');
}

function emitAwkProgram() {
	const glue = SPEC.glueKeys.join(' ');
	const prefixes = awkEscapeAlt(SPEC.nonFirewallPrefixes);
	const prefixBoundary = SPEC.nonFirewallPrefixHyphenContinuation ? '[^a-z0-9_-]' : '[^a-z0-9_]';
	const hints = awkEscapeAlt(SPEC.firewallHints.map(function(w) { return w.toLowerCase(); }));
	const actions = SPEC.actionWords.join(' ');
	const trimWs = awkTrimPattern(SPEC.trimWhitespace);
	const ruleHint = ruleHintFromParseRuleHint();
	const multiwordPrefix = ruleHint.tokenClassAwk + '+([[:blank:]]+' + ruleHint.tokenClassAwk + '+)+';
	const multiwordBoundary = '([[:blank:]]+|:+[[:blank:]]*)';

	return [
		'function normalize(s, keys, n, i, k, best, pos) {',
		'\t# Glue only at the first KEY=. Exact-case glueKeys.',
		'\tn = split("' + glue + '", keys, " ")',
		'\tbest = 0',
		'\tfor (i = 1; i <= n; i++) {',
		'\t\tk = keys[i]',
		'\t\tif (match(s, k "=")) {',
		'\t\t\tpos = RSTART',
		'\t\t\tif (best == 0 || pos < best)',
		'\t\t\t\tbest = pos',
		'\t\t}',
		'\t}',
		'\tif (best > 1 && substr(s, best - 1, 1) !~ /[[:space:]]/)',
		'\t\ts = substr(s, 1, best - 1) " " substr(s, best)',
		'\treturn s',
		'}',
		'function trim(s) {',
		'\tsub(/^' + trimWs + '+/, "", s)',
		'\tsub(/' + trimWs + '+$/, "", s)',
		'\treturn s',
		'}',
		'function has_kv(s, key) {',
		'\treturn s ~ "(^|[^A-Za-z0-9_])" key "="',
		'}',
		'function has_hint(s, lc) {',
		'\tlc = tolower(s)',
		'\treturn lc ~ "(^|[^a-z0-9_])(' + hints + ')([^a-z0-9_]|$)"',
		'}',
		'function non_fw_prefix(s, lc) {',
		'\tlc = tolower(s)',
		'\treturn lc ~ "^(' + prefixes + ')(' + prefixBoundary + '|$)"',
		'}',
		'function strip_kv(s, out, keep) {',
		'\t# Same boundary as JS /\\b[A-Z][A-Z0-9_]*=/. tagX=DROP keeps DROP.',
		'\tout = ""',
		'\twhile (match(s, /(^|[^A-Za-z0-9_])[A-Z][A-Z0-9_]*=[^[:space:]]+/)) {',
		'\t\tkeep = RSTART - 1',
		'\t\t# Preserve the boundary byte when the match includes one.',
		'\t\tif (substr(s, RSTART, 1) !~ /[A-Z]/) keep++',
		'\t\tout = out substr(s, 1, keep)',
		'\t\ts = substr(s, RSTART + RLENGTH)',
		'\t}',
		'\treturn out s',
		'}',
		'function action_word_prefix(first, words, n, i) {',
		'\tn = split("' + actions + '", words, " ")',
		'\tfirst = tolower(first)',
		'\tfor (i = 1; i <= n; i++) {',
		'\t\tif (tolower(words[i]) == first) return 1',
		'\t}',
		'\treturn 0',
		'}',
		'function strip_leading_rule_hint(s, first, rest, native) {',
		'\tnative = sub(/^\\[[[:space:]]*[0-9.]+\\][[:space:]]*/, "", s)',
		'\tif (native && match(s, "^' + ruleHint.tokenClassAwk + '+([ \t]+' + ruleHint.tokenClassAwk + '+)+([ \t]+|:+[ \t]*)(' + ruleHint.lookaheadKv + ')")) {',
		'\t\trest = substr(s, 1, RLENGTH)',
		'\t\tmatch(rest, "^' + ruleHint.tokenClassAwk + '+")',
		'\t\tfirst = substr(rest, RSTART, RLENGTH)',
		'\t\tif (!action_word_prefix(first)) {',
		'\t\t\tmatch(rest, "(' + ruleHint.lookaheadKv + ')")',
		'\t\t\treturn substr(s, RSTART)',
		'\t\t}',
		'\t}',
		'\tif (match(tolower(s), /^fw4:[[:space:]]*/))',
		'\t\ts = substr(s, RSTART + RLENGTH)',
		'\tif (match(s, "^' + ruleHint.tokenClassAwk + '+(:|[[:space:]]+)(' + ruleHint.lookaheadKv + ')")) {',
		'\t\tmatch(s, "^' + ruleHint.tokenClassAwk + '+")',
		'\t\tfirst = substr(s, RSTART, RLENGTH)',
		'\t\tif (!action_word_prefix(first)) {',
		'\t\t\trest = substr(s, RSTART + RLENGTH)',
		'\t\t\tmatch(rest, "^(:|[[:space:]]+)")',
		'\t\t\ts = substr(rest, RSTART + RLENGTH)',
		'\t\t}',
		'\t}',
		'\telse if (match(s, "^' + ruleHint.tokenClassAwk + '+:")) {',
		'\t\tfirst = substr(s, RSTART, RLENGTH - 1)',
		'\t\tif (tolower(first) != "kernel" && tolower(first) != "iptables" && !action_word_prefix(first))',
		'\t\t\ts = substr(s, RSTART + RLENGTH)',
		'\t}',
		'\treturn s',
		'}',
		'function detect_action(s, words, n, i, w, wl, lc, start, pos, before, afterc, best, bestpos) {',
		'\ts = strip_kv(strip_leading_rule_hint(s))',
		'\tn = split("' + actions + '", words, " ")',
		'\tlc = tolower(s)',
		'\tbest = ""',
		'\tbestpos = length(s) + 1',
		'\tfor (i = 1; i <= n; i++) {',
		'\t\tw = words[i]',
		'\t\twl = tolower(w)',
		'\t\tstart = 1',
		'\t\twhile (start <= length(lc) && match(substr(lc, start), wl)) {',
		'\t\t\tpos = start + RSTART - 1',
		'\t\t\tbefore = (pos == 1) ? " " : substr(lc, pos - 1, 1)',
		'\t\t\tafterc = substr(lc, pos + length(wl), 1)',
		'\t\t\tif (before !~ /[a-z0-9_]/ && (afterc == "" || afterc !~ /[a-z0-9_]/)) {',
		'\t\t\t\tif (pos < bestpos) { bestpos = pos; best = w }',
		'\t\t\t\tbreak',
		'\t\t\t}',
		'\t\t\tstart = pos + 1',
		'\t\t}',
		'\t}',
		'\treturn best == "" ? "UNKNOWN" : best',
		'}',
		'function json_unhex4(h, n, i, c, v) {',
		'\tn = 0',
		'\th = tolower(h)',
		'\tfor (i = 1; i <= 4; i++) {',
		'\t\tc = substr(h, i, 1)',
		'\t\tv = index("0123456789abcdef", c)',
		'\t\tif (v == 0) return -1',
		'\t\tn = n * 16 + v - 1',
		'\t}',
		'\treturn n',
		'}',
		// Summary decoder is ASCII/Latin-1 oriented: \\uXXXX outside 1..255 is
		// collapsed (not UTF-8). Invalid \\u appends u. NUL is dropped.
		'function json_get_msg(obj, s, i, c, esc, out, hex, n) {',
		'\t# Summary decoder is ASCII/Latin-1 oriented. \\uXXXX outside 1..255 is',
		'\t# collapsed (not UTF-8). Invalid \\u appends u. NUL is dropped.',
		'\tif (!match(obj, /"msg"[[:space:]]*:[[:space:]]*"/)) return ""',
		'\ts = substr(obj, RSTART + RLENGTH)',
		'\tout = ""',
		'\tesc = 0',
		'\tfor (i = 1; i <= length(s); i++) {',
		'\t\tc = substr(s, i, 1)',
		'\t\tif (esc) {',
		'\t\t\tif (c == "n") out = out "\\n"',
		'\t\t\telse if (c == "t") out = out "\\t"',
		'\t\t\telse if (c == "r") out = out "\\r"',
		'\t\t\telse if (c == "b") out = out "\\b"',
		'\t\t\telse if (c == "f") out = out "\\f"',
		'\t\t\telse if (c == "u") {',
		'\t\t\t\thex = substr(s, i + 1, 4)',
		'\t\t\t\tn = (length(hex) == 4) ? json_unhex4(hex) : -1',
		'\t\t\t\t# 1..255: Latin-1 %c. n>255: collapse. n<0: append u.',
		'\t\t\t\t# n==0 (NUL): BusyBox awk strings cannot hold NUL; drop it.',
		'\t\t\t\tif (n >= 1 && n <= 255) out = out sprintf("%c", n)',
		'\t\t\t\telse if (n < 0) out = out "u"',
		'\t\t\t\tif (n >= 0) i += 4',
		'\t\t\t} else out = out c',
		'\t\t\tesc = 0',
		'\t\t} else if (c == "\\\\") {',
		'\t\t\tesc = 1',
		'\t\t} else if (c == "\\"") {',
		'\t\t\treturn out',
		'\t\t} else {',
		'\t\t\tout = out c',
		'\t\t}',
		'\t}',
		'\treturn out',
		'}',
		'function is_fw(s, action) {',
		'\ts = trim(normalize(s))',
		'\tfw_norm = s',
		'\tif (s == "") return 0',
		'\tif (non_fw_prefix(s)) return 0',
		'\taction = detect_action(s)',
		'\tfw_action = action',
		emitAwkRules(),
		'\treturn 0',
		'}',
		'function utf8_prefix(s, max_bytes, out, i, c, width) {',
		'\tout = ""',
		'\ti = 1',
		'\twhile (i <= length(s)) {',
		'\t\tc = substr(s, i, 1)',
		'\t\twidth = 1',
		'\t\tif (c ~ ("^[\\302-\\337]$")) width = 2',
		'\t\telse if (c ~ ("^[\\340-\\357]$")) width = 3',
		'\t\telse if (c ~ ("^[\\360-\\367]$")) width = 4',
		'\t\tif (i + width - 1 > max_bytes) break',
		'\t\tout = out substr(s, i, width)',
		'\t\ti += width',
		'\t}',
		'\treturn out',
		'}',
		'function summary_kv(s, key, part) {',
		'\ts = fw_norm',
		'\tif (!match(s, "(^|[[:space:]])" key "=[^[:space:]]+")) return ""',
		'\tpart = substr(s, RSTART, RLENGTH)',
		'\tsub(/^[^=]*=/, "", part)',
		'\treturn part',
		'}',
		'function summary_rule(s, first, timestamped) {',
		'\ts = fw_norm',
		'\ttimestamped = sub(/^\\[[[:space:]]*[0-9.]+\\][[:space:]]*/, "", s)',
		'\tif (tolower(s) ~ /^fw4:[[:space:]]*/) return "fw4"',
		'\tif (timestamped && match(s, "^' + multiwordPrefix + multiwordBoundary + '(' + ruleHint.lookaheadKv + ')")) {',
		'\t\tfirst = substr(s, RSTART, RLENGTH)',
		'\t\tsub("[[:blank:]]*(' + ruleHint.lookaheadKv + ')$", "", first)',
		'\t\tif (first ~ /' + core.FW4_ZONE_LOG_PREFIX.source + '/) return ""',
		'\t\tsub(/:+$/, "", first)',
		'\t\treturn first',
		'\t}',
		'\t# Shared with parseRuleHint: token then IN=/OUT=/SRC=/DST=/PROTO=, else colon tag.',
		'\tif (match(s, "^' + ruleHint.tokenClassAwk + '+(:|[[:space:]]+)(' + ruleHint.lookaheadKv + ')")) {',
		'\t\tmatch(s, "^' + ruleHint.tokenClassAwk + '+")',
		'\t\treturn substr(s, RSTART, RLENGTH)',
		'\t}',
		'\tif (match(s, "^' + ruleHint.tokenClassAwk + '+:")) {',
		'\t\tfirst = substr(s, RSTART, RLENGTH - 1)',
		'\t\tif (tolower(first) == "kernel" || tolower(first) == "iptables") return ""',
		'\t\treturn first',
		'\t}',
		'\treturn ""',
		'}',
		'function summary_add_count(counts, key) {',
		'\tif (key != "") counts[key]++',
		'}',
		'function json_escape(s, out, i, c) {',
		'\tout = ""',
		'\tfor (i = 1; i <= length(s); i++) {',
		'\t\tc = substr(s, i, 1)',
		'\t\tif (c == "\\\\") out = out "\\\\\\\\"',
		'\t\telse if (c == "\\\"") out = out "\\\\\\\""',
		'\t\telse if (c == "\\n") out = out "\\\\n"',
		'\t\telse if (c == "\\r") out = out "\\\\r"',
		'\t\telse if (c == "\\t") out = out "\\\\t"',
		'\t\telse if (c in json_control_ord) out = out sprintf("\\\\u%04x", json_control_ord[c])',
		'\t\telse out = out c',
		'\t}',
		'\treturn out',
		'}',
		'function summary_top(counts, limit, shorten_rules, out, i, j, k, best, best_n, label, n, collision, pos, diff, start) {',
		'\tfor (k in summary_picked) delete summary_picked[k]',
		'\tn = 0; collision = 0',
		'\tfor (i = 0; i < limit; i++) {',
		'\t\tbest = ""; best_n = 0',
		'\t\tfor (k in counts) {',
		'\t\t\tif (!(k in summary_picked) && (counts[k] > best_n || (counts[k] == best_n && (best == "" || k < best)))) {',
		'\t\t\t\tbest = k; best_n = counts[k]',
		'\t\t\t}',
		'\t\t}',
		'\t\tif (best == "") break',
		'\t\tsummary_picked[best] = 1',
		'\t\tlabel = best',
		'\t\t# Rule labels are ASCII tokens and blanks in the C locale.',
		'\t\t# Keep both ends within 64 bytes without changing the counting key.',
		'\t\tif (shorten_rules && length(label) > 64)',
		'\t\t\tlabel = substr(label, 1, 30) "..." substr(label, length(label) - 30)',
		'\t\tsummary_labels[i] = label; summary_keys[i] = best; summary_winner_counts[i] = best_n; n++',
		'\t\tfor (j = 0; j < i; j++) if (summary_labels[j] == label) collision = 1',
		'\t}',
		'\tif (shorten_rules && collision) {',
		'\t\t# Show a window around the earliest difference from a colliding key.',
		'\t\tfor (i = 0; i < n; i++) {',
		'\t\t\tdiff = 0',
		'\t\t\tfor (j = 0; j < n; j++) if (i != j && summary_labels[i] == summary_labels[j]) {',
		'\t\t\t\tpos = 1',
		'\t\t\t\twhile (pos <= length(summary_keys[i]) && pos <= length(summary_keys[j]) && substr(summary_keys[i], pos, 1) == substr(summary_keys[j], pos, 1)) pos++',
		'\t\t\t\tif (!diff || pos < diff) diff = pos',
		'\t\t\t}',
		'\t\t\tif (diff) {',
		'\t\t\t\tstart = diff > 26 ? diff - 26 : 1',
		'\t\t\t\tsummary_new_labels[i] = "..." substr(summary_keys[i], start, 54) "..."',
		'\t\t\t} else summary_new_labels[i] = summary_labels[i]',
		'\t\t}',
		'\t\tcollision = 0',
		'\t\tfor (i = 0; i < n; i++)',
		'\t\t\tfor (j = 0; j < i; j++) if (summary_new_labels[i] == summary_new_labels[j]) collision = 1',
		'\t\tfor (i = 0; i < n; i++) summary_labels[i] = summary_new_labels[i]',
		'\t}',
		'\tout = "["',
		'\tfor (i = 0; i < n; i++) {',
		'\t\tlabel = summary_labels[i]',
		'\t\t# Rank suffixes guarantee uniqueness if windows still collide.',
		'\t\tif (shorten_rules && collision) {',
		'\t\t\tif (length(label) > 60) label = substr(label, 1, 30) "..." substr(label, length(label) - 26)',
		'\t\t\tlabel = label " [" (i + 1) "]"',
		'\t\t}',
		'\t\tif (i) out = out ","',
		'\t\tout = out "{\\"value\\":\\"" json_escape(label) "\\",\\"count\\":" summary_winner_counts[i] "}"',
		'\t}',
		'\treturn out "]"',
		'}',
		'function summary_add(s, action, src, dst, rule) {',
		'\tsummary_count++',
		'\taction = tolower(fw_action)',
		'\tif (action == "drop" || action == "reject" || action == "deny" || action == "block") summary_add_count(summary_drop_counts, action)',
		'\tsrc = summary_kv(s, "SRC")',
		'\tif (src == "") src = summary_kv(s, "DST")',
		'\tif (src != "") summary_add_count(summary_talker_counts, utf8_prefix(src, 64))',
		'\trule = summary_rule(s)',
		'\tif (rule != "") summary_add_count(summary_rule_counts, rule)',
		'}',
		'function summary_json(out) {',
		'\tout = "{\\"scope\\":\\"top of shown sample\\",\\"top_talkers\\":" summary_top(summary_talker_counts, 3)',
		'\tout = out ",\\"top_drops\\":" summary_top(summary_drop_counts, 3)',
		'\tout = out ",\\"top_rules\\":" summary_top(summary_rule_counts, 3, 1) "}"',
		'\t# LC_ALL=C makes this a byte budget; utf8_prefix keeps field cuts valid.',
		'\tif (length(out) > 1024) return "{\\"scope\\":\\"top of shown sample\\",\\"truncated\\":true}"',
		'\treturn out',
		'}',
		'BEGIN {',
		'\tfor (i = 1; i < 32; i++) json_control_ord[sprintf("%c", i)] = i',
		'\tjson_control_ord[sprintf("%c", 127)] = 127',
		'\tif (MODE == "json_reply") {',
		'\t\tORS = ""',
		'\t\tprintf "{\\"log\\":["',
		'\t} else if (MODE != "json") ORS = ""',
		'}',
		'{',
		'\tif (MODE == "json" || MODE == "json_reply") {',
		'\t\tmsg = json_get_msg($0)',
		'\t\tif (is_fw(msg)) {',
		'\t\t\tif (MODE == "json_reply" && SUMMARY != "0") summary_add(msg)',
		'\t\t\tif (out_n++) printf ","',
		'\t\t\tprintf "%s", $0',
		'\t\t}',
		'\t\tnext',
		'\t}',
		'\tbuf = (NR == 1) ? $0 : buf "\\n" $0',
		'}',
		'END {',
		'\tif (MODE == "json_reply") {',
		'\t\tprintf "],\\"messages_received\\":%d", NR',
		'\t\tif (SUMMARY != "0" && summary_count > 0) printf ",\\"summary\\":%s", summary_json()',
		'\t\tprintf "}"',
		'\t}',
		'\telse if (MODE != "json")',
		'\t\tprint is_fw(buf) ? 1 : 0',
		'}'
	].join('\n');
}

const awkBody = emitAwkProgram();

const awkOut = [
	'# SPDX-License-Identifier: Apache-2.0',
	'# Copyright 2025-2026 Lucas Albers <lucas.b.albers@gmail.com>',
	'#',
	'# GENERATED FILE — do not edit. Run: ./scripts/gen-all.sh',
	'# source: core/fwlive-log.js CLASSIFY_SPEC',
	'# Standalone awk program loaded by fwlive-is-firewall-event.sh.',
	'',
	awkBody,
	''
].join('\n');

const out = [
	'# SPDX-License-Identifier: Apache-2.0',
	'# Copyright 2025-2026 Lucas Albers <lucas.b.albers@gmail.com>',
	'#',
	'# GENERATED FILE — do not edit. Run: ./scripts/gen-all.sh',
	'# source: core/fwlive-log.js CLASSIFY_SPEC',
	'# Shared isFirewallEvent parity logic (shell). Sourced by fwlive-log-filter.sh and tests.',
	'# Sourced library: do not add set -euo here; callers own strict mode.',
	'# MODE=json prints matching records comma-joined, with no array wrapper or trailing newline.',
	'# MODE=json_reply wraps a poll reply; default MODE=msg classifies one message.',
	'',
	'# The caller sets FILTER_DIR when this file is sourced. Resolve the asset',
	'# once, not once per classification call.',
	'CLASSIFY_AWK="${FILTER_DIR:-${0%/*}}/fwlive-is-firewall-event.awk"',
	'',
	'_fwlive_run_classify() {',
	'\tif [ "${1:-msg}" = json_reply ]; then',
	'\t\tLC_ALL=C awk -v MODE="${1:-msg}" -v SUMMARY="${FWLIVE_SUMMARY:-1}" -f "$CLASSIFY_AWK"',
	'\telse',
	'\t\tawk -v MODE="${1:-msg}" -v SUMMARY="${FWLIVE_SUMMARY:-1}" -f "$CLASSIFY_AWK"',
	'\tfi',
	'}',
	'',
	'is_firewall_event_msg() {',
	'\t_r=$(printf \'%s\' "$1" | _fwlive_run_classify msg)',
	'\t[ "$_r" = 1 ]',
	'}',
	'',
	'_fwlive_filter_json_entries() {',
	'\t_fwlive_run_classify json',
	'}',
	'',
	'_fwlive_filter_json_reply() {',
	'\t_fwlive_run_classify json_reply',
	'}',
	''
].join('\n');

if (require.main === module) {
	const format = process.argv[2];
	if (format && format !== '--awk' && format !== '--ucode-spec') {
		console.error('usage: gen-shell-classifier.js [--awk|--ucode-spec]');
		process.exit(2);
	}
	if (format === '--ucode-spec') {
		process.stdout.write([
			'// SPDX-License-Identifier: Apache-2.0',
			'// Generated from CLASSIFY_SPEC in core/fwlive-log.js by scripts/gen-all.sh.',
			'export const CLASSIFY_SPEC = ' + JSON.stringify(SPEC, null, '\t') + ';',
			''
		].join('\n'));
	} else {
		process.stdout.write(format === '--awk' ? awkOut : out);
	}
}

module.exports = { emitAwkPred, emitAwkRules, emitAwkProgram };
