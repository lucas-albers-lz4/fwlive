#!/usr/bin/env node
'use strict';

/**
 * Pause→resume buffer apply (#43): merge on resume, do not replace.
 */

const assert = require('node:assert/strict');
const { loadFwliveModule } = require('./lib/load-fwlive-module');

const buffer = loadFwliveModule('buffer');
const ROW = 100;
const MAX = 2000;

function row(id, ts) {
	return { id: String(id), log_id: id, timestamp: ts || id };
}

function ids(entries) {
	return entries.map(function(e) { return e.id; });
}

/* Live replace path still replaces. */
assert.deepStrictEqual(
	ids(buffer.applyFetchedEntries(
		[ row(1), row(2) ],
		[ row(10), row(11) ],
		{ paused: false, resumeMerge: false, rowLimit: ROW, fetchLinesMax: MAX }
	)),
	[ '10', '11' ]
);

/* Live empty poll keeps existing rows (same empty guard as mergeById). */
assert.deepStrictEqual(
	ids(buffer.applyFetchedEntries(
		[ row(1), row(2), row(3) ],
		[],
		{ paused: false, resumeMerge: false, rowLimit: ROW, fetchLinesMax: MAX }
	)),
	[ '1', '2', '3' ]
);

/* Paused: merge and grow toward fetchLinesMax. */
const pausedBuf = [];
for (let i = 1; i <= 150; i++)
	pausedBuf.push(row(i));
const afterPausePoll = buffer.applyFetchedEntries(
	pausedBuf,
	[ row(151), row(152) ],
	{ paused: true, resumeMerge: false, rowLimit: ROW, fetchLinesMax: MAX }
);
assert.strictEqual(afterPausePoll.length, 152);
assert.deepStrictEqual(ids(afterPausePoll.slice(-3)), [ '150', '151', '152' ]);

/* Paused: cap at fetchLinesMax — newest rows survive overflow. */
const hugePaused = [];
for (let i = 1; i <= 2500; i++)
	hugePaused.push(row(i));
const cappedPaused = buffer.applyFetchedEntries(hugePaused, [], {
	paused: true,
	resumeMerge: false,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.deepStrictEqual(ids(cappedPaused), ids(hugePaused.slice(-MAX)));

let atCap = [];
for (let i = 1; i <= MAX; i++)
	atCap.push(row(i));
const stillMax = buffer.applyFetchedEntries(atCap, [], {
	paused: true,
	resumeMerge: false,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.deepStrictEqual(ids(stillMax), ids(atCap));

const oneOver = buffer.applyFetchedEntries(atCap, [ row(MAX + 1) ], {
	paused: true,
	resumeMerge: false,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.deepStrictEqual(
	ids(oneOver),
	ids(atCap.slice(1).concat([ row(MAX + 1) ]))
);

/* Bug #43 scenario: large pause buffer + resume must keep recent pause rows. */
const big = [];
for (let i = 1; i <= 500; i++)
	big.push(row(i));
/* Poll returns only a short recent window that overlaps the end. */
const poll = [ row(490), row(491), row(492), row(500), row(501) ];

const brokenReplace = buffer.applyFetchedEntries(big, poll, {
	paused: false,
	resumeMerge: false,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.deepStrictEqual(ids(brokenReplace), [ '490', '491', '492', '500', '501' ],
	'replace path (pre-fix) loses pause-only rows');

const fixed = buffer.applyFetchedEntries(big, poll, {
	paused: false,
	resumeMerge: true,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.strictEqual(fixed.length, ROW);
assert.ok(ids(fixed).indexOf('402') >= 0, 'keeps pause-only row before poll window');
assert.ok(ids(fixed).indexOf('501') >= 0, 'includes new poll row');
assert.deepStrictEqual(ids(fixed).slice(-5), [ '497', '498', '499', '500', '501' ]);
assert.deepStrictEqual(ids(fixed)[0], '402');

/* Reused logd IDs represent separate events when their private event keys differ. */
const firstReuse = Object.assign(row(7, 10), { _clearKey: '["7",10,"first"]' });
const secondReuse = Object.assign(row(7, 20), { _clearKey: '["7",20,"second"]' });
const repeatedSecond = Object.assign(row(7, 20), { _clearKey: '["7",20,"second"]' });
const reusedPaused = buffer.applyFetchedEntries([ firstReuse ], [ secondReuse ], {
	paused: true,
	resumeMerge: false,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.deepStrictEqual(reusedPaused.map(entry => entry._clearKey), [
	firstReuse._clearKey,
	secondReuse._clearKey
], 'paused merge keeps distinct events even when logd reuses an ID');
const reusedResumed = buffer.applyFetchedEntries(reusedPaused, [ repeatedSecond ], {
	paused: false,
	resumeMerge: true,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.deepStrictEqual(reusedResumed.map(entry => entry._clearKey), [
	firstReuse._clearKey,
	secondReuse._clearKey
], 'resume merge dedupes an exact repeated sighting of a reused ID');

/* Legacy/sparse callers without the private key retain the ID-only fallback. */
assert.strictEqual(buffer.applyFetchedEntries([ row(7) ], [ row(7, 30) ], {
	paused: true,
	resumeMerge: false,
	rowLimit: ROW,
	fetchLinesMax: MAX
}).length, 1);

/* Empty poll on resume still keeps trimmed pause buffer. */
const keep = buffer.applyFetchedEntries(big, [], {
	paused: false,
	resumeMerge: true,
	rowLimit: ROW,
	fetchLinesMax: MAX
});
assert.strictEqual(keep.length, ROW);
assert.deepStrictEqual(ids(keep)[0], '401');
assert.deepStrictEqual(ids(keep)[ROW - 1], '500');

assert.strictEqual(buffer.ingestCap(true, ROW, MAX), MAX);
assert.strictEqual(buffer.ingestCap(false, ROW, MAX), ROW);

console.log('fwlive pause/resume buffer tests passed');
