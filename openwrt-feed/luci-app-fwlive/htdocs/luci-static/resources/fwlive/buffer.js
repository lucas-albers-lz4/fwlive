'use strict';
/* SPDX-License-Identifier: Apache-2.0 */
/* Copyright 2025-2026 Lucas Albers <lucas.b.albers@gmail.com> */
'require baseclass';

/**
 * Ring-buffer helpers for luci-app-fwlive poll ingest.
 * LuCI modules must return baseclass.extend(...) — plain objects fail Class.isSubclass.
 *
 * While paused, ingest grows up to fetchLinesMax. Live mode caps at rowLimit.
 * On resume, merge (do not replace) so pause-accumulated rows survive the first
 * live poll. In live mode, an empty normalized poll preserves the current rows:
 * the buffer cannot tell inactivity from a cleared server log. The view reports
 * how long ago it last received a non-empty batch after its stale threshold.
 * A repeated non-empty window resets that receipt clock even if all events are
 * old; the hint measures received batches, not the age of the last new event.
 */

function ingestCap(paused, rowLimit, fetchLinesMax) {
	return paused ? fetchLinesMax : rowLimit;
}

function eventKey(row) {
	/* Normalized poll rows carry a private time/message key; sparse callers keep ID behavior. */
	if (row && row._clearKey != null) return String(row._clearKey);
	return row && row.id != null ? String(row.id) : '';
}

// Legacy file IDs carry an observed file generation and byte offset. Inode
// numbers are not chronological, so generation order comes from poll history.
function filePosition(row) {
	const m =
		typeof row.id === 'string' &&
		/^log:file:([0-9]+):([0-9]+):([0-9]+):(0|[1-9][0-9]*)$/.exec(row.id);
	return m ? { generation: m[1] + ':' + m[2] + ':' + m[3], offset: m[4] } : null;
}

function compareOffsets(a, b) {
	if (a.length !== b.length) return a.length - b.length;
	return a < b ? -1 : a > b ? 1 : 0;
}

/* A row can sort earlier by wall clock while arriving later. Retain its ingest
 * order across merges so capacity eviction does not lose the new event. */
const ingestOrder = new WeakMap();
let nextIngestOrder = 0;

function orderOf(row) {
	if (!ingestOrder.has(row)) ingestOrder.set(row, nextIngestOrder++);
	return ingestOrder.get(row);
}

function newestByIngest(rows, cap) {
	return rows.slice().sort(function (a, b) {
		return orderOf(a) - orderOf(b);
	}).slice(-cap);
}

function mergeById(entries, normalized, cap, ignoreEvicted) {
	if (!normalized || !normalized.length) {
		if (!entries || !entries.length) return [];
		/* Establish order before sorting, including for previously untracked rows. */
		entries.forEach(orderOf);
		const retained = new Set(newestByIngest(entries, cap));
		return entries.filter(function (row) { return retained.has(row); });
	}

	const byId = new Map();
	let i;
	if (entries) {
		for (i = 0; i < entries.length; i++) {
			orderOf(entries[i]);
			byId.set(eventKey(entries[i]), entries[i]);
		}
	}
	const ordered = newestByIngest(Array.from(byId.values()), Number.MAX_SAFE_INTEGER);
	const indexByKey = new Map();
	ordered.forEach(function (row, index) { indexByKey.set(eventKey(row), index); });
	let reorderedFile = false;
	for (i = 0; i < normalized.length; i++) {
		const row = normalized[i];
		const previous = byId.get(eventKey(row));
		/* A repeated poll must not reinsert an event evicted after Clear. */
		if (!previous && ignoreEvicted && row._sessionNew === false) continue;
		if (previous) {
			ingestOrder.set(row, orderOf(previous));
			ordered[indexByKey.get(eventKey(row))] = row;
		} else {
			const position = filePosition(row);
			let insert = ordered.length;
			const lastPosition = ordered.length ? filePosition(ordered[ordered.length - 1]) : null;
			if (position && !(lastPosition && lastPosition.generation === position.generation &&
				compareOffsets(lastPosition.offset, position.offset) < 0)) {
				for (let j = 0; j < ordered.length; j++) {
					const prior = filePosition(ordered[j]);
					if (prior && prior.generation === position.generation) {
						insert = j + 1;
						if (compareOffsets(position.offset, prior.offset) < 0) {
							insert = j;
							break;
						}
					}
				}
			}
			if (insert !== ordered.length) reorderedFile = true;
			orderOf(row);
			ordered.splice(insert, 0, row);
			for (let j = insert; j < ordered.length; j++) indexByKey.set(eventKey(ordered[j]), j);
		}
		byId.set(eventKey(row), row);
	}
	/* Carry the merged ingest order onto replacement row objects. */
	if (reorderedFile)
		ordered.forEach(function (row) { ingestOrder.set(row, nextIngestOrder++); });

	const groups = new Map();
	const merged = ordered.slice(-cap).map(function (row) {
		const position = filePosition(row);
		const group = position ? 'file:' + position.generation : 'logd';
		if (!groups.has(group)) groups.set(group, groups.size);
		return { row: row, position: position, group: groups.get(group) };
	});
	merged.sort(function (a, b) {
		const ta = a.row._pollTimeMs ?? (a.row.timestamp || 0) * 1000;
		const tb = b.row._pollTimeMs ?? (b.row.timestamp || 0) * 1000;
		if (ta !== tb) return ta - tb;
		if (a.group !== b.group) return a.group - b.group;
		if (a.position) return compareOffsets(a.position.offset, b.position.offset);
		return (a.row.log_id || 0) - (b.row.log_id || 0);
	});
	return merged.map(function (entry) {
		return entry.row;
	});
}

/**
 * Apply a poll batch onto the current buffer.
 *
 * @param {object[]} entries - current buffer (oldest-first)
 * @param {object[]} normalized - newly polled rows (oldest-first)
 * @param {{ paused: boolean, resumeMerge: boolean, rowLimit: number, fetchLinesMax: number }} opts
 * @returns {object[]} next buffer
 */
function applyFetchedEntries(entries, normalized, opts) {
	const paused = !!(opts && opts.paused);
	const resumeMerge = !!(opts && opts.resumeMerge);
	const rowLimit = (opts && opts.rowLimit) || 0;
	const fetchLinesMax = (opts && opts.fetchLinesMax) || rowLimit;
	const cap = ingestCap(paused, rowLimit, fetchLinesMax);
	const merge = paused || resumeMerge;

	let next;
	if (merge) next = mergeById(entries, normalized, cap, !!(opts && opts.ignoreEvicted));
	else if (!normalized || !normalized.length)
		next = entries && entries.length ? entries.slice(-cap) : [];
	else next = normalized.slice(-cap);

	if (!paused && next.length > rowLimit) next = next.slice(-rowLimit);

	return next;
}

return baseclass.extend({
	ingestCap: ingestCap,
	mergeById: mergeById,
	applyFetchedEntries: applyFetchedEntries
});
