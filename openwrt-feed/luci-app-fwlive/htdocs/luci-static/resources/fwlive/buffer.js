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
	return rows
		.slice()
		.sort(function (a, b) {
			return orderOf(a) - orderOf(b);
		})
		.slice(-cap);
}

function mergeById(entries, normalized, cap, ignoreEvicted) {
	if (!normalized || !normalized.length) {
		if (!entries || !entries.length) return [];
		/* Establish order before sorting, including for previously untracked rows. */
		entries.forEach(orderOf);
		const retained = new Set(newestByIngest(entries, cap));
		return entries.filter(function (row) {
			return retained.has(row);
		});
	}

	const byId = new Map();
	let i;
	if (entries) {
		for (i = 0; i < entries.length; i++) {
			orderOf(entries[i]);
			byId.set(eventKey(entries[i]), entries[i]);
		}
	}
	let ordered = newestByIngest(Array.from(byId.values()), Number.MAX_SAFE_INTEGER);
	const indexByKey = new Map();
	ordered.forEach(function (row, index) {
		indexByKey.set(eventKey(row), index);
	});
	const history = [];
	const historyKeys = new Set();
	const anchors = new Set(ordered);
	for (i = 0; i < normalized.length; i++) {
		const row = normalized[i];
		const key = eventKey(row);
		const previous = byId.get(key);
		/* Old observations can fill newly available capacity, but cannot
		 * displace retained rows or events first seen in this poll. */
		if (!previous && ignoreEvicted && row._previouslyObserved === true) {
			if (!historyKeys.has(key)) {
				historyKeys.add(key);
				history.push(row);
			}
			continue;
		}
		if (previous) {
			ingestOrder.set(row, orderOf(previous));
			const index = indexByKey.get(key);
			ordered[index] = row;
			if (anchors.delete(previous)) anchors.add(row);
			/* Rebuild file groups below using replacement row objects. */
		} else {
			orderOf(row);
			indexByKey.set(key, ordered.length);
			ordered.push(row);
		}
		byId.set(key, row);
	}
	const historySlots = Math.max(0, cap - ordered.length);
	const fill = historySlots ? history.slice(-historySlots) : [];
	if (fill.length) ordered = fill.concat(ordered);
	/* Keep the old positions as anchors, plus the first row of each new file
	 * generation. Sort each generation once, then attach its other rows to
	 * neighboring anchors. This preserves mixed-source placement without a
	 * scan and splice for every configured-file row. */
	const fileGroups = new Map();
	ordered.forEach(function (row) {
		const position = filePosition(row);
		if (!position) return;
		if (!fileGroups.has(position.generation)) fileGroups.set(position.generation, []);
		const group = fileGroups.get(position.generation);
		group.push({ row: row, offset: position.offset });
	});
	const before = new Map();
	const after = new Map();
	fileGroups.forEach(function (group) {
		if (
			!group.some(function (item) {
				return anchors.has(item.row);
			})
		)
			anchors.add(group[0].row);
		group.sort(function (a, b) {
			return compareOffsets(a.offset, b.offset);
		});
		let pending = [];
		let lastAnchor = null;
		group.forEach(function (item) {
			if (anchors.has(item.row)) {
				if (pending.length) before.set(item.row, pending);
				pending = [];
				lastAnchor = item.row;
			} else pending.push(item.row);
		});
		if (pending.length) after.set(lastAnchor, pending);
	});
	const arranged = [];
	ordered.forEach(function (row) {
		if (filePosition(row) && !anchors.has(row)) return;
		if (before.has(row)) arranged.push.apply(arranged, before.get(row));
		arranged.push(row);
		if (after.has(row)) arranged.push.apply(arranged, after.get(row));
	});
	if (
		fill.length ||
		arranged.some(function (row, index) {
			return row !== ordered[index];
		})
	) {
		/* Historical fills remain the first candidates for future eviction. */
		const filled = new Set(fill);
		fill.forEach(function (row) {
			ingestOrder.set(row, nextIngestOrder++);
		});
		arranged.forEach(function (row) {
			if (!filled.has(row)) ingestOrder.set(row, nextIngestOrder++);
		});
	}

	const groups = new Map();
	const merged = arranged.slice(-cap).map(function (row) {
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
