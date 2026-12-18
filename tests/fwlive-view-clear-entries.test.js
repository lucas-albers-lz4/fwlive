#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const { createFwliveView: loadFwliveView } = require('./lib/load-fwlive-view');
const { loadFwliveModule } = require('./lib/load-fwlive-module');

function collectText(node) {
	if (!node) return '';
	if (node.nodeType === 3) return String(node.textContent || '');
	const kids = node.childNodes || [];
	let out = '';
	for (let i = 0; i < kids.length; i++) out += collectText(kids[i]);
	return out;
}

function collectClass(node, className, out) {
	if (!node) return;
	if (node.classList && node.classList.contains(className)) out.push(node);
	const kids = node.childNodes || [];
	for (let i = 0; i < kids.length; i++) collectClass(kids[i], className, out);
}

function logLine(id, ip) {
	return {
		id: id,
		time: 1704067200000 + id * 1000,
		msg: 'fw4: DROP IN=wan OUT= SRC=' + ip + ' DST=192.0.2.2 PROTO=TCP DPT=22'
	};
}

function applyPoll(view, logs, rtt = 20, summary = undefined, resumeMerge = false, fileSnapshot = undefined) {
	view.applyPollReply(
		{
			rtt: rtt,
			reply: { log: logs, adaptive: 1, summary: summary, file_snapshot: fileSnapshot }
		},
		{
			resumeMerge: resumeMerge,
			pausedAtStart: false,
			fetchLines: 200,
			beforeLength: view.entries.length
		}
	);
}

function testObservedFileShrinkStartsNewIncarnation() {
	const h = loadFwliveView();
	const v = h.view;
	const row = (id, time) => ({
		...logLine(time, '203.0.113.7'),
		id: id,
		time: time,
		msg: 'fw4: DROP IN=wan OUT= SRC=203.0.113.7 DST=192.0.2.2 PROTO=TCP DPT=22'
	});
	const snapshot = size => ({ id: '8:1:1024', size: String(size) });
	const first = row('file:8:1:1024:0', 1);
	const second = row('file:8:1:1024:70', 2);

	applyPoll(v, [first, second], 20, undefined, false, snapshot('120'));
	assert.strictEqual(v.entries.length, 2);
	v.onClearEntriesClick();
	assert.strictEqual(v.entries.length, 0);

	/* A bounded lookback with lower offsets but nondecreasing size is not proof
	 * of truncation and remains hidden after Clear. */
	applyPoll(v, [first], 20, undefined, false, snapshot('120'));
	assert.strictEqual(v.fileIncarnationForId('8:1:1024'), 0);
	assert.strictEqual(v.entries.length, 0);

	/* The same inode's observed size decrease is affirmative evidence. The
	 * identical record at a reused offset is now a new event after Clear. */
	applyPoll(v, [], 20, undefined, false, snapshot('0'));
	assert.strictEqual(v.fileIncarnationForId('8:1:1024'), 1);
	applyPoll(v, [first], 20, undefined, false, snapshot('80'));
	assert.strictEqual(v.entries.length, 1);
	assert.notStrictEqual(v.entries[0]._clearKey, JSON.stringify([
		'log:file:8:1:1024:0', first.time,
		'fw4: DROP IN=wan OUT= SRC=203.0.113.7 DST=192.0.2.2 PROTO=TCP DPT=22', 0
	]));
	assert.strictEqual(v.entries[0]._fileIncarnation, 1);

	console.log('fwlive-view clear: observed file shrink separates reused offsets OK');
}

function testClearedFileIdentitySurvivesSnapshotChurn() {
	const v = loadFwliveView().view;
	const id = '8:1:1024';
	const row = { ...logLine(1, '203.0.113.7'), id: 'file:' + id + ':0' };
	const snapshot = size => ({ id: id, size: String(size) });
	applyPoll(v, [row], 20, undefined, false, snapshot(100));
	v.onClearEntriesClick();
	for (let i = 0; i < 16; i++)
		applyPoll(v, [], 20, undefined, false, { id: '8:1:' + (2000 + i), size: '100' });
	applyPoll(v, [row], 20, undefined, false, snapshot(100));
	assert.strictEqual(v.entries.length, 0, 'snapshot churn cannot resurrect a cleared row');
	applyPoll(v, [], 20, undefined, false, snapshot(0));
	applyPoll(v, [row], 20, undefined, false, snapshot(100));
	assert.strictEqual(v.entries.length, 1, 'a later observed shrink admits the reused offset');
	assert.ok(v.fileSnapshots.size <= 9, 'referenced identity adds at most one pinned slot');

	/* Metadata can arrive after rows from an older server response. */
	const w = loadFwliveView().view;
	applyPoll(w, [], 20, undefined, false, { id: '8:1:9', size: '100' });
	applyPoll(w, [row]);
	w.onClearEntriesClick();
	applyPoll(w, [row], 20, undefined, false, snapshot(100));
	assert.strictEqual(w.entries.length, 0, 'late metadata preserves an already-cleared row identity');
}

function testFileOffsetRecencyPreservesHighWater() {
	const v = loadFwliveView().view;
	v.rowLimit = 3;
	const id = '8:1:1024';
	const row = (identity, offset) => ({
		...logLine(100, '203.0.113.7'), id: 'file:' + identity + ':' + offset
	});
	const pollFile = (identity, offset) => applyPoll(v, [row(identity, offset)]);
	pollFile(id, 100);
	for (let i = 0; i < 4; i++) pollFile('8:1:' + (2000 + i), 100);
	pollFile(id, 50);
	for (let i = 4; i < 8; i++) pollFile('8:1:' + (2000 + i), 100);
	assert.strictEqual(v.fileOffsetHighWater.get(id + ':0').offset, '100',
		'a lower re-observation refreshes recency without lowering the maximum');
	v.onClearEntriesClick();
	const logd = [logLine(1, '192.0.2.1'), logLine(2, '192.0.2.1'), logLine(3, '192.0.2.1')];
	applyPoll(v, logd);
	applyPoll(v, [row(id, 25)]);
	assert.deepStrictEqual(v.entries.map(entry => entry.id), logd.map(entry => 'log:' + entry.id),
		'a lower file offset cannot displace a full post-Clear logd buffer');
	assert.ok(v.fileOffsetHighWater.size <= v.recentEntryKeys.size + 8);
}

function testPinnedFileHighWaterSurvivesStaleReturn() {
	const v = loadFwliveView().view;
	v.rowLimit = 3;
	const id = '8:1:1024';
	const file = (identity, offset) => ({
		...logLine(100, '203.0.113.7'), id: 'file:' + identity + ':' + offset
	});
	const pollFile = (identity, offset) => applyPoll(v, [file(identity, offset)], 20, undefined,
		false, { id: identity, size: '200' });
	pollFile(id, 100);
	v.onClearEntriesClick();
	for (let i = 0; i < 8; i++) pollFile('8:1:' + (2000 + i), 100);
	const logd = [logLine(1, '192.0.2.1'), logLine(2, '192.0.2.1'), logLine(3, '192.0.2.1')];
	applyPoll(v, logd);
	pollFile(id, 25);
	assert.deepStrictEqual(v.entries.map(entry => entry.id), logd.map(entry => 'log:' + entry.id),
		'a stale return to a pinned file cannot displace the full post-Clear buffer');
	assert.strictEqual(v.fileOffsetHighWater.get(id + ':0').offset, '100');
	assert.ok(v.fileSnapshots.size > 8 && v.fileOffsetHighWater.size > 8);
	const collect = v.referencedFileHistory;
	let scans = 0;
	v.referencedFileHistory = function () { scans++; return collect.call(this); };
	pollFile(id, 25);
	assert.strictEqual(scans, 0, 'steady file polls do not scan bounded history');
}

function testClearButtonSitsBesidePause() {
	const h = loadFwliveView();
	const pause = h.document.getElementById('fwlive-pause');
	const clear = h.document.getElementById('fwlive-clear');
	assert.ok(pause, 'Pause button must render');
	assert.ok(clear, 'Clear button must render');
	assert.strictEqual(collectText(clear), 'Clear');
	assert.match(clear._attrs.title, /New events still appear/);
	const kids = pause.parentNode.childNodes.filter(function (n) {
		return n && n._attrs && n._attrs.id;
	});
	const ids = kids.map(function (n) {
		return n._attrs.id;
	});
	assert.deepStrictEqual(
		ids.slice(0, 2),
		['fwlive-pause', 'fwlive-clear'],
		'Clear must sit immediately to the right of Pause'
	);
	console.log('fwlive-view clear: button placement OK');
}

function testClearDropsRowsAndKeepsSeenHidden() {
	const h = loadFwliveView();
	const v = h.view;
	applyPoll(v, [logLine(1, '203.0.113.1'), logLine(2, '203.0.113.2')]);
	assert.ok(v.entries.length >= 2, 'fixture must populate the table');
	const before = v.entries.length;

	v.onClearEntriesClick();
	assert.strictEqual(v.entries.length, 0, 'Clear must empty the table');
	assert.ok(v.clearedEntryKeys instanceof Set);
	assert.strictEqual(v.expandedRowId, null);

	applyPoll(v, [logLine(1, '203.0.113.1'), logLine(2, '203.0.113.2')]);
	assert.strictEqual(
		v.entries.length,
		0,
		'already seen kernel log lines must not refill after Clear'
	);

	applyPoll(v, [logLine(3, '198.51.100.9')]);
	assert.strictEqual(v.entries.length, 1, 'a new event after Clear must appear');
	assert.notEqual(before, 1);
	console.log('fwlive-view clear: seen lines stay hidden, new lines appear OK');
}

function testClearLeavesSummaryMode() {
	const h = loadFwliveView();
	const v = h.view;
	applyPoll(v, [logLine(1, '203.0.113.1')]);
	v.enterSummaryMode({
		top_talkers: [{ value: '203.0.113.1', count: 1 }],
		top_drops: [],
		top_rules: []
	});
	assert.strictEqual(v.summaryMode, true);
	assert.strictEqual(h.document.getElementById('fwlive-summary').style.display, 'block');

	v.onClearEntriesClick();
	assert.strictEqual(v.summaryMode, false, 'Clear must leave summary mode');
	assert.strictEqual(v.entries.length, 0);
	assert.strictEqual(h.document.getElementById('fwlive-summary').style.display, 'none');
	console.log('fwlive-view clear: summary mode dismissed OK');
}

function testClearClickHandlerIsWired() {
	const h = loadFwliveView();
	const v = h.view;
	applyPoll(v, [logLine(1, '203.0.113.1')]);
	v.attachHandlers();
	const clear = h.document.getElementById('fwlive-clear');
	assert.ok(clear._listeners && clear._listeners.click && clear._listeners.click.length === 1);
	clear._listeners.click[0]({ type: 'click' });
	assert.strictEqual(v.entries.length, 0, 'wired Clear click must empty the table');
	assert.ok(v.clearedEntryKeys instanceof Set);
	console.log('fwlive-view clear: click handler wired OK');
}

function testClearWhilePausedDoesNotResume() {
	const h = loadFwliveView();
	const v = h.view;
	applyPoll(v, [logLine(1, '203.0.113.1'), logLine(2, '203.0.113.2')]);
	v.tablePaused = true;
	v.fillingBuffer = true;
	v.pauseBufferLoading = true;
	v.lastBatchNewIdCount = 2;
	v.expandedRowId = '1';

	v.onClearEntriesClick();
	assert.strictEqual(v.tablePaused, true, 'Clear must not Resume');
	assert.strictEqual(v.fillingBuffer, false);
	assert.strictEqual(v.pauseBufferLoading, false);
	assert.strictEqual(v.lastBatchNewIdCount, 0);
	assert.strictEqual(v.expandedRowId, null);
	assert.strictEqual(v.entries.length, 0);
	assert.ok(v.clearedEntryKeys instanceof Set);

	applyPoll(v, [logLine(1, '203.0.113.1'), logLine(2, '203.0.113.2')]);
	assert.strictEqual(v.entries.length, 0, 'paused Clear still hides already seen lines');
	assert.strictEqual(v.tablePaused, true);
	console.log('fwlive-view clear: paused Clear does not resume OK');
}

function testFilteredEmptyState() {
	const h = loadFwliveView();
	const v = h.view;
	const search = h.document.getElementById('fwlive-q');
	const empty = h.document.getElementById('fwlive-empty');
	const noMatches = h.document.getElementById('fwlive-no-matches');
	const scroll = h.document.getElementById('fwlive-scroll');
	const clear = h.document.getElementById('fwlive-clear-filters');

	search.value = '203.0.113.2';
	v.onFilterInput();
	assert.equal(empty.style.display, 'block', 'empty log keeps logging guidance');
	assert.equal(noMatches.style.display, 'none');

	applyPoll(v, [logLine(1, '203.0.113.1')]);
	v.renderRows(true);
	assert.equal(empty.style.display, 'none');
	assert.equal(noMatches.style.display, 'block');
	assert.equal(scroll.style.display, 'none');
	assert.match(collectText(noMatches), /No events match your filters/);

	v.tablePaused = true;
	v.pausedEntries = v.entries;
	applyPoll(v, [logLine(2, '203.0.113.2')]);
	assert.equal(v.filteredRowsState(true).matchCount, 1);
	v.enterSummaryMode({});
	assert.equal(noMatches.style.display, 'none', 'summary hides the filtered panel');
	v.onSummaryRowsToggle();
	assert.equal(noMatches.style.display, 'block', 'the frozen snapshot still has no match');
	v.leaveSummaryMode();
	v.tablePaused = false;
	v.pausedEntries = null;
	v.renderRows(true);
	assert.equal(noMatches.style.display, 'none', 'resuming reveals a matching event');
	assert.equal(scroll.style.display, '');

	search.value = 'unmatched';
	v.onFilterInput();
	clear.focus();
	clear._listeners.click[0]({ type: 'click' });
	assert.equal(search.value, '');
	assert.equal(h.document.activeElement, search);
	assert.equal(noMatches.style.display, 'none');
	assert.equal(v.filteredRowsState().matchCount, 2, 'clearing filters retains events');
}

function testClearKeepsFiltersAndHelp() {
	const h = loadFwliveView();
	const v = h.view;
	h.document.getElementById('fwlive-src').value = '203.0.113.1';
	h.document.getElementById('fwlive-q').value = 'DROP';
	applyPoll(v, [logLine(1, '203.0.113.1')]);
	v.onClearEntriesClick();
	const filters = v.readFilters();
	assert.strictEqual(filters.src, '203.0.113.1', 'Clear must keep the source filter');
	assert.strictEqual(filters.q, 'DROP', 'Clear must keep the search filter');
	assert.match(
		collectText(h.document.getElementById('fwlive-help')),
		/Clear empties the table/
	);
	assert.strictEqual(h.localStorage.getItem('fwlive-diag'), null);
	console.log('fwlive-view clear: filters and Help OK');
}

function testClearSurvivesWiderLookbacksAndRepeatedClear() {
	const h = loadFwliveView();
	const v = h.view;
	const window = (first, last) => Array.from({ length: last - first + 1 },
		(_, i) => logLine(first + i, '203.0.113.1'));
	applyPoll(v, window(1901, 2000));
	applyPoll(v, window(1, 2000));
	v.onClearEntriesClick();
	applyPoll(v, window(2, 2001));
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:2001']);
	applyPoll(v, window(2, 2001));
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:2001'],
		'repeated windows must not resurrect cleared events after counter-cache eviction');
	assert.strictEqual(v.lastBatchNewIdCount, 0, 'suppressed events do not consume the render budget');
	v.onClearEntriesClick();
	applyPoll(v, window(3, 2002));
	applyPoll(v, window(3, 2002));
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:2002'],
		'a second Clear must retain all cleared identities still in the ring');
	for (let first = 2003; first <= 6003; first += 100)
		applyPoll(v, window(first, first + 99));
	v.onClearEntriesClick();
	applyPoll(v, window(4103, 6102));
	assert.strictEqual(v.entries.length, 0, 'cleared rows stay hidden after observation-cache rollover');
	assert.ok(v.recentEntryKeys.size <= 2000, 'observation retention stays bounded');
	assert.ok(v.clearedEntryKeys.size <= 2100, 'Clear snapshot plus buffer stays bounded');
	console.log('fwlive-view clear: bounded rollover, wide lookback and repeated Clear OK');
}

function testClearAdmitsReusedIdsAndTimePrecision() {
	const h = loadFwliveView();
	const v = h.view;
	const before = { ...logLine(1, '203.0.113.1'), time: 1704067200001 };
	applyPoll(v, [before]);
	v.onClearEntriesClick();
	applyPoll(v, [before]);
	assert.strictEqual(v.entries.length, 0);
	applyPoll(v, [{ ...before, time: 1704067200002 }]);
	assert.strictEqual(v.entries.length, 1, 'a reused ID with a new raw time is a new event');
	v.onClearEntriesClick();
	applyPoll(v, [{ ...before, time: 1704067200002, msg: before.msg + ' LEN=64' }]);
	assert.strictEqual(v.entries.length, 1, 'a reused ID with a new message is a new event');
	console.log('fwlive-view clear: reused log IDs and raw timestamp precision OK');
}

function testReusedIdsStayDistinctAcrossPausedBatches() {
	const h = loadFwliveView();
	const v = h.view;
	const first = { ...logLine(7, '203.0.113.7'), time: 1704067200001 };
	const second = { ...first, time: 1704067200002, msg: first.msg + ' LEN=64' };
	v.tablePaused = true;

	applyPoll(v, [first, second, first]);
	assert.strictEqual(v.entries.length, 2, 'batch dedup keeps distinct same-ID events');
	assert.strictEqual(v.lastBatchNewIdCount, 2, 'session count follows distinct event identities');
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:7', 'log:7']);
	assert.notStrictEqual(v.entries[0]._clearKey, v.entries[1]._clearKey);

	applyPoll(v, [first, second]);
	assert.strictEqual(v.entries.length, 2, 'an overlapping poll does not duplicate either event');
	assert.strictEqual(v.lastBatchNewIdCount, 0, 'exact repeated sightings are not session-new');
	v.renderRows(true);
	const buttons = [];
	collectClass(h.document.getElementById('fwlive-table'), 'fwlive-row-expand', buttons);
	const target = buttons[0]._fwliveEventKey;
	buttons[0]._listeners.click[0]({
		currentTarget: buttons[0],
		target: buttons[0],
		stopPropagation: function () {}
	});
	assert.strictEqual(v.expandedRowId, target, 'view callback expands the chosen event identity');
	console.log('fwlive-view clear: reused IDs dedupe by event identity across pause polls OK');
}

function testFileOffsetsSurvivePauseResumeAndClear() {
	const h = loadFwliveView();
	const v = h.view;
	const base = logLine(1, '203.0.113.7');
	const first = { ...base, id: 'file:8:1:1024:0' };
	const second = { ...base, id: 'file:8:1:1024:73' };
	const rotated = { ...base, id: 'file:8:1:1025:0' };
	v.tablePaused = true;

	applyPoll(v, [first, second]);
	applyPoll(v, [first, second]);
	assert.deepStrictEqual(v.entries.map(row => row.id), [
		'log:file:8:1:1024:0', 'log:file:8:1:1024:73'
	], 'same-time repeated messages at different offsets stay distinct and ordered');
	assert.strictEqual(v.lastBatchNewIdCount, 0);

	v.tablePaused = false;
	applyPoll(v, [second, rotated], 20, undefined, true);
	assert.deepStrictEqual(v.entries.map(row => row.id), [
		'log:file:8:1:1024:0', 'log:file:8:1:1024:73', 'log:file:8:1:1025:0'
	], 'resume retains distinct file events through rotation');

	v.onClearEntriesClick();
	applyPoll(v, [second, rotated]);
	assert.strictEqual(v.entries.length, 0);
	applyPoll(v, [{ ...rotated, id: 'file:8:1:1025:73' }]);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:file:8:1:1025:73']);
	console.log('fwlive-view clear: file offsets distinguish identical records across pause and resume OK');
}

function testFileOffsetsOrderWiderLookbackAndCap() {
	const h = loadFwliveView();
	const v = h.view;
	const base = logLine(1, '203.0.113.7');
	const first = { ...base, id: 'file:8:1:1024:0' };
	const second = { ...base, id: 'file:8:1:1024:73' };
	const third = { ...base, id: 'file:8:1:1024:146' };
	v.tablePaused = true;
	applyPoll(v, [second, third]);
	applyPoll(v, [first, second, third]);
	assert.deepStrictEqual(v.entries.map(row => row.id), [
		'log:file:8:1:1024:0', 'log:file:8:1:1024:73', 'log:file:8:1:1024:146'
	], 'wider lookback inserts an earlier same-second offset before observed events');

	v.tablePaused = false;
	v.rowLimit = 2;
	applyPoll(v, [first, second, third], 20, undefined, true);
	assert.deepStrictEqual(v.entries.map(row => row.id), [
		'log:file:8:1:1024:73', 'log:file:8:1:1024:146'
	], 'resume cap keeps the newest offsets');

	// Inode numbers need not grow with rotation. Earlier generations remain
	// before later observed ones even when an old file has a larger offset.
	v.tablePaused = true;
	const rotatedFirst = { ...base, id: 'file:8:1:12:0' };
	const rotatedSecond = { ...base, id: 'file:8:1:12:9' };
	applyPoll(v, [rotatedFirst, rotatedSecond]);
	applyPoll(v, [rotatedFirst, rotatedSecond]);
	assert.deepStrictEqual(v.entries.map(row => row.id), [
		'log:file:8:1:1024:73', 'log:file:8:1:1024:146',
		'log:file:8:1:12:0', 'log:file:8:1:12:9'
	], 'rotation uses observed generation order, not inode or offset order across files');
	v.tablePaused = false;
	applyPoll(v, [rotatedFirst, rotatedSecond], 20, undefined, true);
	assert.deepStrictEqual(v.entries.map(row => row.id), [
		'log:file:8:1:12:0', 'log:file:8:1:12:9'
	], 'resume cap retains the newest observed generation');
	console.log('fwlive-view clear: same-second file ordering and resume cap OK');
}

function testFileOrderingBeyondSafeIntegersAndMixedSources() {
	const buffer = loadFwliveModule('buffer');
	const row = (id, logId) => ({ id: id, log_id: logId, timestamp: 1 });
	const file = offset => row('log:file:8:1:8:' + offset, NaN);
	const opts = { paused: true, rowLimit: 10, fetchLinesMax: 10 };
	const later = file('9007199254740993');
	const earlier = file('9007199254740992');
	const oldest = file('9');
	let rows = buffer.applyFetchedEntries([later], [oldest, earlier, later], opts);
	assert.deepStrictEqual(rows.map(r => r.id), [oldest.id, earlier.id, later.id],
		'file offsets compare exactly beyond Number.MAX_SAFE_INTEGER');

	const oldLogd = row('log:2', 2);
	const newLogd = row('log:1', 1);
	rows = buffer.applyFetchedEntries([later, oldLogd], [newLogd, oldest], opts);
	assert.deepStrictEqual(rows.map(r => r.id), [oldest.id, later.id, newLogd.id, oldLogd.id],
		'mixed source groups remain transitive and logd IDs keep numeric ordering');

	const olderGeneration = { id: 'log:file:8:1:7:0', log_id: NaN, timestamp: 1000 };
	const newerFirst = { id: 'log:file:8:1:8:0', log_id: NaN, timestamp: 999 };
	const newerLast = { id: 'log:file:8:1:8:100', log_id: NaN, timestamp: 1000 };
	rows = buffer.applyFetchedEntries([olderGeneration], [newerFirst, newerLast], opts);
	assert.deepStrictEqual(rows.map(r => r.id), [newerFirst.id, olderGeneration.id, newerLast.id],
		'first observation order breaks equal-time ties between file generations');
	rows = buffer.applyFetchedEntries(rows, [newerFirst, newerLast], opts);
	assert.deepStrictEqual(rows.map(r => r.id), [newerFirst.id, olderGeneration.id, newerLast.id],
		'repeated merge preserves observed file-generation order');
	rows = buffer.applyFetchedEntries(rows, [newerFirst, newerLast], {
		paused: false, resumeMerge: true, rowLimit: 1, fetchLinesMax: 1
	});
	assert.deepStrictEqual(rows.map(r => r.id), [newerLast.id],
		'resuming at one row retains the latest row of the newer generation');
	const fullWindow = ['20', '30', '40'].map(file);
	const resume = { paused: false, resumeMerge: true, rowLimit: 3, fetchLinesMax: 3 };
	rows = buffer.applyFetchedEntries(fullWindow, [file('10')], resume);
	assert.deepStrictEqual(rows.map(r => r.id), fullWindow.map(r => r.id),
		'an older offset from wider lookback cannot displace a full window');

	const appended = file('50');
	rows = buffer.applyFetchedEntries(fullWindow, [appended], resume);
	assert.deepStrictEqual(rows.map(r => r.id), [...fullWindow.slice(1), appended].map(r => r.id),
		'an append survives a full window and evicts the oldest offset');
	console.log('fwlive-view clear: exact offsets, generation order and bounded append retention OK');
}

function testClearIdentityStaysOutOfQuickSearch() {
	const h = loadFwliveView();
	const v = h.view;
	applyPoll(v, [{ ...logLine(1, '203.0.113.1'), time: 1704067200001 }]);
	h.document.getElementById('fwlive-q').value = '1704067200001';
	assert.strictEqual(v.filteredRows().length, 0,
		'private raw-time identity must not extend normalized-field quick search');
	h.document.getElementById('fwlive-q').value = '203.0.113.1';
	assert.strictEqual(v.filteredRows().length, 1, 'event fields remain searchable');
	v.onClearEntriesClick();
	applyPoll(v, [{ ...logLine(1, '203.0.113.1'), time: 1704067200001 }]);
	assert.strictEqual(v.entries.length, 0, 'non-enumerable identities still support Clear');
	console.log('fwlive-view clear: private identities stay out of quick search OK');
}

function testOrdinaryPaintRefreshesReusedIds() {
	for (const afterClear of [false, true]) {
		for (const change of ['time', 'message', 'both']) {
			const h = loadFwliveView();
			const v = h.view;
			const body = h.document.getElementById('fwlive-table').querySelector('tbody');
			const before = logLine(7, '203.0.113.1');
			if (afterClear) {
				applyPoll(v, [{ ...before, time: before.time - 60000 }]);
				v.onClearEntriesClick();
			}
			applyPoll(v, [before]);
			v.renderRows(false);
			const oldRow = body.childNodes[0];
			const oldKey = oldRow._fwliveRowKey;
			applyPoll(v, [{ ...before }]);
			v.renderRows(false);
			assert.strictEqual(body.childNodes[0], oldRow, 'unchanged samples reuse the painted row');

			const after = change === 'time' ? { ...before } : logLine(7, '198.51.100.9');
			if (change !== 'message') after.time += 60000;
			applyPoll(v, [after]);
			assert.strictEqual(v.lastBatchNewIdCount, 1, 'a changed event identity counts as session-new');
			v.renderRows(false);
			assert.notStrictEqual(body.childNodes[0], oldRow,
				change + ' replacement must repaint, afterClear=' + afterClear);
			assert.notStrictEqual(body.childNodes[0]._fwliveRowKey, oldKey);
			if (change !== 'time')
				assert.ok(body.childNodes[0]._fwliveRowKey.includes('198.51.100.9'));
			const paintedRow = body.childNodes[0];
			applyPoll(v, [{ ...after }]);
			v.renderRows(false);
			assert.strictEqual(body.childNodes[0], paintedRow, 'replacement becomes the unchanged sample');
		}
	}
	console.log('fwlive-view clear: ordinary paints refresh reused IDs before and after Clear OK');
}

function testEarlierArrivalsAfterClearAtCapacity() {
	const h = loadFwliveView();
	const v = h.view;
	v.rowLimit = 3;
	v.onClearEntriesClick();
	const body = h.document.getElementById('fwlive-table').querySelector('tbody');
	const batch = [logLine(10, '203.0.113.10'), logLine(20, '203.0.113.20'),
		logLine(30, '203.0.113.30')];
	applyPoll(v, batch);
	v.renderRows(true);
	const unchangedHead = body.childNodes[0];
	const middle = { ...logLine(25, '198.51.100.25') };
	batch.push(middle);
	applyPoll(v, batch);
	v.renderRows(false);
	assert.strictEqual(body.childNodes[0], unchangedHead, 'newest row remains the head');
	assert.ok(body.childNodes.some(row => row._fwliveRowKey.includes('198.51.100.25')),
		'an interior replacement is painted without forcing');
	const older = { ...logLine(5, '198.51.100.5') };
	batch.push(older);
	applyPoll(v, batch);
	v.renderRows(false);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:5', 'log:25', 'log:30']);
	assert.ok(body.childNodes.some(row => row._fwliveRowKey.includes('198.51.100.5')),
		'a newly received older timestamp survives the cap and is painted');
	applyPoll(v, batch);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:5', 'log:25', 'log:30'],
		'repeated polls do not reinsert evicted events');
	applyPoll(v, []);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:5', 'log:25', 'log:30']);
}

function testWiderLogdWindowKeepsPostClearArrivals() {
	const v = loadFwliveView().view;
	v.rowLimit = 25;
	const window = (first, last) => Array.from({ length: last - first + 1 },
		(_, i) => logLine(first + i, '192.0.2.1'));
	applyPoll(v, window(76, 100));
	v.onClearEntriesClick();
	applyPoll(v, window(101, 125));
	assert.deepStrictEqual(v.entries.map(row => row.id),
		window(101, 125).map(row => 'log:' + row.id));
	applyPoll(v, window(51, 75).concat(window(101, 125)));
	assert.deepStrictEqual(v.entries.map(row => row.id),
		window(101, 125).map(row => 'log:' + row.id),
		'unseen rows before a retained logd overlap cannot evict post-Clear arrivals');
	const backwardClock = { ...logLine(126, '192.0.2.1'), time: 1704067100000 };
	applyPoll(v, window(51, 75).concat(window(101, 125), backwardClock));
	assert.deepStrictEqual(v.entries.map(row => row.id),
		['log:126'].concat(window(102, 125).map(row => 'log:' + row.id)),
		'an appended event after the overlap survives even when its clock runs backward');
	applyPoll(v, window(200, 224));
	assert.deepStrictEqual(v.entries.map(row => row.id),
		window(200, 224).map(row => 'log:' + row.id),
		'a replacement logd ring with no overlap admits its new window');
}

function testLimitShrinkKeepsNewestIngestedRows() {
	const v = loadFwliveView().view;
	v.rowLimit = 50;
	v.onClearEntriesClick();
	const first = Array.from({ length: 25 }, (_, i) => logLine(i + 1, '192.0.2.1'));
	applyPoll(v, first);
	const backwardClock = { ...logLine(26, '192.0.2.1'), time: 1704067100000 };
	applyPoll(v, first.concat(backwardClock));
	assert.strictEqual(v.entries[0].id, 'log:26', 'display order follows the earlier clock');
	v.applyRowLimit(25);
	assert.deepStrictEqual(v.entries.map(row => row.id),
		['log:26'].concat(first.slice(1).map(row => 'log:' + row.id)),
		'limit shrink evicts by first-seen order, then preserves display chronology');
}

function testSameSecondGroupOrderSurvivesEviction() {
	const buffer = loadFwliveModule('buffer');
	const row = (id, logId) => ({ id: id, log_id: logId, timestamp: 1 });
	const fileFirst = row('log:file:8:1:9:0', NaN);
	const fileRetained = row('log:file:8:1:9:50', NaN);
	const logdRetained = row('log:2', 2);
	const logdAppended = row('log:3', 3);
	const opts = { paused: true, rowLimit: 3, fetchLinesMax: 3 };
	let rows = buffer.applyFetchedEntries([], [fileFirst, logdRetained, fileRetained], opts);
	assert.deepStrictEqual(rows.map(row => row.id),
		[fileFirst.id, fileRetained.id, logdRetained.id]);
	rows = buffer.applyFetchedEntries(rows, [logdAppended], opts);
	assert.deepStrictEqual(rows.map(row => row.id),
		[fileRetained.id, logdRetained.id, logdAppended.id],
		'evicting the first file row does not flip same-second source groups');
}

function testSameSecondFileGroupsStayOrderedOnRepeatPoll() {
	const buffer = loadFwliveModule('buffer');
	const row = id => ({ id: id, log_id: NaN, timestamp: 1 });
	const a0 = row('log:file:8:1:9:0');
	const b100 = row('log:file:8:1:10:100');
	const b0 = row('log:file:8:1:10:0');
	const opts = { paused: true, rowLimit: 3, fetchLinesMax: 3 };
	let rows = buffer.applyFetchedEntries([], [a0, b100], opts);
	rows = buffer.applyFetchedEntries(rows, [b0, b100], opts);
	assert.deepStrictEqual(rows.map(row => row.id), [a0.id, b0.id, b100.id]);
	rows = buffer.applyFetchedEntries(rows, [b0, b100], opts);
	assert.deepStrictEqual(rows.map(row => row.id), [a0.id, b0.id, b100.id],
		'keeping the same widened file sample must not flip generation order');
}

function testOverlappingWindowAfterSeenRollover() {
	const v = loadFwliveView().view;
	v.rowLimit = 3;
	v.onClearEntriesClick();
	const original = Array.from({ length: 2000 }, (_, i) => logLine(i + 1, '192.0.2.1'));
	applyPoll(v, original);
	const overlap = original.slice(0, 1999).concat(logLine(2001, '192.0.2.1'));
	applyPoll(v, overlap);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:1999', 'log:2000', 'log:2001']);
	applyPoll(v, overlap);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:1999', 'log:2000', 'log:2001'],
		'an unchanged overlapping window must not reinsert evicted rows after seen-cache rollover');
}

function testRepeatedPollsKeepPausedRowsAtCapacity() {
	const v = loadFwliveView().view;
	const cap = 2000;
	const logd = Array.from({ length: cap }, (_, i) => logLine(i + 1, '192.0.2.1'));
	const fileId = 'file:8:1:1024:0';
	const file = { ...logLine(cap + 1, '192.0.2.2'), id: fileId };
	const ids = () => v.entries.map(row => row.id);
	const poll = (rows, fileSnapshot) => v.applyPollReply(
		{ rtt: 20, reply: { log: rows, adaptive: 1, file_snapshot: fileSnapshot } },
		{ pausedAtStart: true, resumeMerge: false, fetchLines: cap, beforeLength: v.entries.length }
	);

	v.tablePaused = true;
	poll(logd);
	poll([file], { id: '8:1:1024', size: '100' });
	const retained = logd.slice(1).map(row => 'log:' + row.id).concat('log:' + fileId);
	assert.deepStrictEqual(ids(), retained, 'a new file row evicts the oldest logd row');
	poll(logd);
	assert.deepStrictEqual(ids(), retained, 'returning to logd must not restore evicted rows');
	poll(logd);
	assert.deepStrictEqual(ids(), retained, 'repeating the same poll must keep the paused buffer stable');

	v.tablePaused = false;
	v.rowLimit = 3;
	poll(logd);
	assert.deepStrictEqual(ids(), retained.slice(-3), 'a reply requested while paused honors resume retention');
}

function testOrdinaryLiveNormalizationSkipsHistoryMarker() {
	const v = loadFwliveView().view;
	const line = logLine(1, '192.0.2.1');
	assert.strictEqual(Object.hasOwn(v.normalizePollBatch([line]).rows[0], '_previouslyObserved'), false);
	v.onClearEntriesClick();
	const fresh = logLine(2, '192.0.2.1');
	assert.strictEqual(v.normalizePollBatch([fresh]).rows[0]._previouslyObserved, false);
	assert.strictEqual(v.normalizePollBatch([fresh]).rows[0]._previouslyObserved, true);
}

function testClearRestoresHistoryWhenCapacityGrows() {
	for (const paused of [false, true]) {
		const v = loadFwliveView().view;
		v.rowLimit = 3;
		v.onClearEntriesClick();
		const batch = Array.from({ length: 25 }, (_, i) => logLine(i + 1, '192.0.2.1'));
		applyPoll(v, batch);
		assert.deepStrictEqual(v.entries.map(row => row.id), ['log:23', 'log:24', 'log:25']);
		if (paused) v.tablePaused = true;
		else v.rowLimit = 25;
		applyPoll(v, batch);
		assert.strictEqual(v.entries.length, 25, 'larger capacity fills from observed post-Clear rows');
		const next = batch.concat(logLine(26, '192.0.2.1'));
		if (paused) v.tablePaused = false;
		v.rowLimit = 3;
		applyPoll(v, next, 20, undefined, paused);
		assert.deepStrictEqual(v.entries.map(row => row.id), ['log:24', 'log:25', 'log:26'],
			'historical fills must be evicted before retained and new events');
		applyPoll(v, next);
		assert.deepStrictEqual(v.entries.map(row => row.id), ['log:24', 'log:25', 'log:26']);
	}
}

function testMixedFileGenerationsStayBounded() {
	const buffer = loadFwliveModule('buffer');
	let idReads = 0;
	const batch = Array.from({ length: 2000 }, (_, i) => {
		const id = `log:file:1:1:${i % 2 + 1}:${i}`;
		return { get id() { idReads++; return id; }, timestamp: 1 };
	});
	const rows = buffer.mergeById([], batch, 2000);
	assert.strictEqual(rows.length, 2000);
	assert.ok(idReads < 30000, 'mixed generations must not scan the existing buffer per new row');
	assert.deepStrictEqual(rows.slice(0, 3).map(row => row.id), [
		'log:file:1:1:1:0', 'log:file:1:1:1:2', 'log:file:1:1:1:4'
	]);
	assert.deepStrictEqual(rows.slice(-2).map(row => row.id), [
		'log:file:1:1:2:1997', 'log:file:1:1:2:1999'
	]);
}

function testClearDoesNotRepublishServerSummary() {
	const h = loadFwliveView();
	const v = h.view;
	const logs = [logLine(1, '203.0.113.1')];
	const summary = { top_talkers: [{ value: '203.0.113.1', count: 1 }],
		top_drops: [{ value: '203.0.113.1', count: 1 }], top_rules: [] };
	applyPoll(v, logs, 1600, summary);
	assert.strictEqual(v.summaryMode, true);
	v.onClearEntriesClick();
	applyPoll(v, logs, 1600, summary);
	assert.strictEqual(v.entries.length, 0);
	assert.strictEqual(v.summaryMode, false, 'an unchanged slow sample cannot republish cleared summary');
	assert.strictEqual(h.document.getElementById('fwlive-summary').style.display, 'none');
	applyPoll(v, logs.concat(logLine(2, '198.51.100.1')), 1600, summary);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:2']);
	assert.strictEqual(v.summaryMode, false);
	assert.strictEqual(v.degradedSampling, true, 'post-Clear rows keep cadence backoff');
	console.log('fwlive-view clear: slow replies preserve Clear while new events appear OK');
}

async function testClearDuringInflightPoll() {
	let finish;
	const h = loadFwliveView({ rpcMocks: { 'fwlive.poll': () => new Promise(resolve => { finish = resolve; }) } });
	const v = h.view;
	applyPoll(v, [logLine(1, '203.0.113.1')]);
	const pending = v.fetchEntries();
	assert.strictEqual(typeof finish, 'function');
	v.onClearEntriesClick();
	finish({ adaptive: 1, log: [logLine(1, '203.0.113.1'), logLine(2, '198.51.100.1')] });
	await pending;
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:2']);
	v.tablePaused = true;
	v.onClearEntriesClick();
	applyPoll(v, [logLine(2, '198.51.100.1'), logLine(3, '198.51.100.2')]);
	assert.strictEqual(v.tablePaused, true);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:3']);
	v.tablePaused = false;
	applyPoll(v, [logLine(2, '198.51.100.1'), logLine(3, '198.51.100.2')]);
	assert.deepStrictEqual(v.entries.map(row => row.id), ['log:3']);
	console.log('fwlive-view clear: in-flight, paused and resumed replies respect Clear OK');
}

function testSourceScopedClearAndReplayRetention() {
	const v = loadFwliveView().view;
	v.rowLimit = 3;
	const file = n => ({ ...logLine(n, '192.0.2.1'), id: 'file:8:1:7:' + n });
	const logd = n => logLine(n, '192.0.2.2');
	applyPoll(v, [file(1)]);
	v.onClearEntriesClick();
	applyPoll(v, Array.from({ length: 2000 }, (_, i) => logd(i + 1)));
	v.onClearEntriesClick();
	applyPoll(v, [file(1)]);
	assert.equal(v.entries.length, 0, 'repeated Clear preserves suppression across sources');

	const w = loadFwliveView().view;
	w.rowLimit = 3;
	w.onClearEntriesClick();
	const logs = Array.from({ length: 2000 }, (_, i) => logd(i + 1));
	const files = Array.from({ length: 2000 }, (_, i) => file(i + 1));
	applyPoll(w, logs);
	applyPoll(w, files);
	const retained = w.entries.map(row => row.id);
	applyPoll(w, logs);
	assert.deepEqual(w.entries.map(row => row.id), retained, 'live post-Clear source return does not evict newer rows');
	assert.ok(w.recentEntryKeys.size <= 4000);

	const x = loadFwliveView().view;
	x.rowLimit = 2;
	x.onClearEntriesClick();
	applyPoll(x, [file(100)]);
	applyPoll(x, [logd(5), logd(6)]);
	/* Force the exact identity out of ordinary recent history via file churn. */
	applyPoll(x, Array.from({ length: 2000 }, (_, i) => file(i + 101)));
	applyPoll(x, Array.from({ length: 2000 }, (_, i) => file(i)));
	applyPoll(x, [logd(7), logd(8)]);
	assert.equal(x.recentEntryKeys.has(JSON.stringify([
		'log:file:8:1:7:2100', file(2100).time, file(2100).msg, 0
	])), false, 'the high-water event has left ordinary recent history');
	const before = x.entries.map(row => row.id);
	applyPoll(x, [file(2100)]);
	assert.deepEqual(x.entries.map(row => row.id), before, 'exact high-water replay is history');
	applyPoll(x, [{ ...file(2100), msg: file(2100).msg + ' LEN=64' }]);
	assert.ok(x.entries.some(row => row.message.includes('LEN=64')), 'changed record at equal offset is admitted');
}

function testClearIncludesFrozenAndPaintedRows() {
	const v = loadFwliveView().view;
	v.rowLimit = 1;
	applyPoll(v, [logLine(1, '192.0.2.1')]);
	v.renderRows(true);
	v.tablePaused = true;
	v.pausedEntries = v.lastPaintedEntries;
	applyPoll(v, Array.from({ length: 2100 }, (_, i) => logLine(i + 2, '192.0.2.2')));
	v.onClearEntriesClick();
	applyPoll(v, [logLine(1, '192.0.2.1')]);
	assert.equal(v.entries.length, 0, 'Clear hides the frozen painted row after history churn');
}

function testIndependentSourceHistoryBounds() {
	const v = loadFwliveView().view;
	v.rowLimit = 3;
	const key = (source, n) => JSON.stringify([source === 'file' ? 'log:file:8:1:1:' + n : 'log:' + n, n, 'event', 0]);
	const logd = Array.from({ length: 2001 }, (_, i) => key('logd', i));
	const file = Array.from({ length: 2001 }, (_, i) => key('file', i));
	v.rememberRecentEntryKeys(new Set(logd));
	v.rememberRecentEntryKeys(new Set(file));
	assert.equal(v.recentEntryKeys.size, 4000);
	assert.equal(v.recentEntryKeys.has(logd[0]), false);
	assert.equal(v.recentEntryKeys.has(file[0]), false);
	assert.ok(v.recentEntryKeys.has(logd[1]), 'file churn does not evict retained logd history');
	v.onClearEntriesClick();
	assert.equal(v.clearedEntryKeys.size, 4000);
	v.onClearEntriesClick();
	assert.equal(v.clearedEntryKeys.size, 4000, 'repeated Clear remains bounded per source');
}

function testFrozenFileMetadataSurvivesChurn() {
	const v = loadFwliveView().view;
	const line = { ...logLine(1, '192.0.2.1'), id: 'file:8:1:1:0' };
	const snapshot = size => ({ id: '8:1:1', size: String(size) });
	applyPoll(v, [], 20, undefined, false, snapshot(100));
	applyPoll(v, [], 20, undefined, false, snapshot(0));
	applyPoll(v, [line], 20, undefined, false, snapshot(100));
	v.renderRows(true);
	v.tablePaused = true;
	v.pausedEntries = v.lastPaintedEntries;
	v.entries = [];
	v.recentEntryKeys.clear();
	for (let i = 2; i < 20; i++)
		applyPoll(v, [], 20, undefined, false, { id: '8:1:' + i, size: '100' });
	v.onClearEntriesClick();
	applyPoll(v, [line], 20, undefined, false, snapshot(100));
	assert.equal(v.entries.length, 0, 'frozen file incarnation remains pinned through metadata churn');
}

function testUnpinnedLowerOffsetRefreshesLru() {
	const v = loadFwliveView().view;
	const item = (id, offset) => ({ id: 'file:8:1:' + id + ':' + offset, msg: 'not a firewall event', time: 1 });
	v.observeFileRows([item(1, 100)]);
	const highWater = v.fileOffsetHighWater.get('8:1:1:0');
	v.observeFileRows([item(1, 100)]);
	assert.strictEqual(v.fileOffsetHighWater.get('8:1:1:0'), highWater, 'exact replay reuses the state');
	for (let i = 2; i <= 8; i++) v.observeFileRows([item(i, 100)]);
	v.observeFileRows([item(1, 50)]);
	assert.strictEqual(v.fileOffsetHighWater.get('8:1:1:0'), highWater, 'lower offset reuses the state');
	v.observeFileRows([item(9, 100)]);
	assert.equal(v.fileOffsetHighWater.get('8:1:1:0').offset, '100');
	assert.equal(v.fileOffsetHighWater.has('8:1:2:0'), false, 'least recently observed unpinned identity is evicted');
}

async function main() {
	if (process.argv[2] === '--logd-cut') {
		testClearDropsRowsAndKeepsSeenHidden();
		testClearWhilePausedDoesNotResume();
		testWiderLogdWindowKeepsPostClearArrivals();
		testReusedIdsStayDistinctAcrossPausedBatches();
		testRepeatedPollsKeepPausedRowsAtCapacity();
		await testClearDuringInflightPoll();
		return;
	}
	testSourceScopedClearAndReplayRetention();
	testClearIncludesFrozenAndPaintedRows();
	testUnpinnedLowerOffsetRefreshesLru();
	testFrozenFileMetadataSurvivesChurn();
	testIndependentSourceHistoryBounds();
	testClearButtonSitsBesidePause();
	testClearDropsRowsAndKeepsSeenHidden();
	testClearLeavesSummaryMode();
	testClearClickHandlerIsWired();
	testClearWhilePausedDoesNotResume();
	testFilteredEmptyState();
	testClearKeepsFiltersAndHelp();
	testClearSurvivesWiderLookbacksAndRepeatedClear();
	testClearAdmitsReusedIdsAndTimePrecision();
	testReusedIdsStayDistinctAcrossPausedBatches();
	testFileOffsetsSurvivePauseResumeAndClear();
	testObservedFileShrinkStartsNewIncarnation();
	testClearedFileIdentitySurvivesSnapshotChurn();
	testFileOffsetRecencyPreservesHighWater();
	testPinnedFileHighWaterSurvivesStaleReturn();
	testFileOffsetsOrderWiderLookbackAndCap();
	testFileOrderingBeyondSafeIntegersAndMixedSources();
	testClearIdentityStaysOutOfQuickSearch();
	testOrdinaryPaintRefreshesReusedIds();
	testEarlierArrivalsAfterClearAtCapacity();
	testWiderLogdWindowKeepsPostClearArrivals();
	testLimitShrinkKeepsNewestIngestedRows();
	testSameSecondGroupOrderSurvivesEviction();
	testSameSecondFileGroupsStayOrderedOnRepeatPoll();
	testOverlappingWindowAfterSeenRollover();
	testClearRestoresHistoryWhenCapacityGrows();
	testRepeatedPollsKeepPausedRowsAtCapacity();
	testOrdinaryLiveNormalizationSkipsHistoryMarker();
	testMixedFileGenerationsStayBounded();
	testClearDoesNotRepublishServerSummary();
	await testClearDuringInflightPoll();
	console.log('fwlive-view clear-entries tests passed');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
