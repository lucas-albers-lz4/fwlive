#!/usr/bin/env node
/**
 * Mocked LuCI view Playwright smoke (Tier 2 / #240 Wave B2) — no QEMU.
 * Hardens pageerror / cleanup / hostname resolve assertions (#249).
 *
 *   npm run test:view
 */
import assert from 'node:assert/strict';
import { chromium, selectors } from 'playwright';
import { openDisplayDrawer } from './lib/playwright-lab.mjs';
import { testAccessibility } from './fwlive-accessibility.mjs';
import { readFileSync } from 'node:fs';
import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PORT = Number(process.env.FWLIVE_HARNESS_PORT || 8765);
const EXTERNAL_URL = process.env.FWLIVE_HARNESS_URL || '';
const BASE = EXTERNAL_URL || `http://127.0.0.1:${PORT}`;

/* The live table can insert, drop and rebuild rows between locator creation
 * and action. Resolve its existing row identity on each action, in the page
 * world where the renderer stores that metadata; no test markup is shipped. */
await selectors.register('fwlive_row', () => ({
	query(root, id) {
		return Array.from(root.querySelectorAll('tr')).find(row => row._fwliveRowId === id) || null;
	},
	queryAll(root, id) {
		return Array.from(root.querySelectorAll('tr')).filter(row => row._fwliveRowId === id);
	}
}));

async function waitForHarness(page) {
	await page.goto(`${BASE}/tests/fixtures/luci-view-harness.html`, {
		waitUntil: 'domcontentloaded',
		timeout: 30000
	});
	await page.waitForFunction(() => window.fwliveView != null, { timeout: 30000 });
	await page.waitForSelector('#fwlive-table tbody tr', { timeout: 30000 });
}

async function requireControl(page, selector) {
	const loc = page.locator(selector);
	if (await loc.count() !== 1)
		throw new Error(`required control missing: ${selector}`);
	return loc;
}

async function requireSegmentButtons(page) {
	return {
		simple: await requireControl(page, '#fwlive-view-simple'),
		detail: await requireControl(page, '#fwlive-view-detail'),
		wrap: await requireControl(page, '#fwlive-msg-wrap'),
		oneline: await requireControl(page, '#fwlive-msg-oneline')
	};
}

async function testInitialRender(page) {
	const rows = await page.locator('#fwlive-table tbody tr').count();
	if (rows < 1)
		throw new Error('expected at least one table row after initial render');
	console.log('OK: initial render');
}

async function testPackedModulePrologues(browser) {
	const page = await browser.newPage();
	try {
		await page.route(/\/resources\/(fwlive\/log|view\/status\/fwlive)\.js$/, async route => {
			const response = await route.fetch();
			const isView = route.request().url().endsWith('/view/status/fwlive.js');
			const directive = isView ? 'view' : 'baseclass';
			const marker = isView ? 'view' : 'module';
			const prologue = `'require ${directive}';window.fwlivePackedPrologues.push('${marker}');\n`;
			await route.fulfill({ response, body: prologue + await response.text() });
		});
		await page.addInitScript(() => { window.fwlivePackedPrologues = []; });
		await waitForHarness(page);
		assert.deepEqual(await page.evaluate(() => window.fwlivePackedPrologues), ['module', 'view']);
		console.log('OK: code sharing a line with LuCI require directives runs in the mock');
	} finally {
		await page.close().catch(() => {});
	}
}

async function testLocalizedFilterControlAccessibleNames(page) {
	const localizedPage = await page.context().browser().newPage();
	try {
		const translations = {
			Action: readPoMessage('de', 'Action'),
			'Filter by %s': readPoMessage('de', 'Filter by %s'),
			'Remove filter': readPoMessage('de', 'Remove filter')
		};
		await localizedPage.addInitScript((catalog) => {
			window.fwliveTestTranslations = catalog;
		}, translations);
		await waitForHarness(localizedPage);
		const action = localizedPage.getByRole('combobox', {
			name: 'Filtern nach Aktion',
			exact: true
		});
		if ((await action.count()) !== 1)
			throw new Error('German Action accessible name must format the translated label');
		await action.selectOption('pass');
		await localizedPage.waitForSelector('a.fwlive-chip-remove', { timeout: 5000 });
		const remove = localizedPage.getByRole('link', {
			name: 'Filter entfernen',
			exact: true
		});
		if ((await remove.count()) !== 1)
			throw new Error('German chip remove accessible name must use its translation');
		console.log('OK: Chromium computed German Action and remove names');
	} finally {
		await localizedPage.close().catch(() => {});
	}
}

async function testFilterControlAccessibleNames(page) {
	await clearFilters(page);
	const action = await requireControl(page, '#fwlive-action');
	const actionAX = await action.ariaSnapshot();
	const namedAction = page.getByRole('combobox', { name: 'Filter by Action', exact: true });
	await action.selectOption('pass');
	await page.waitForSelector('a.fwlive-chip-remove', { timeout: 5000 });
	const removeAX = await page.locator('a.fwlive-chip-remove').ariaSnapshot();
	const namedRemove = page.getByRole('link', { name: 'Remove filter', exact: true });
	const initialNames = {
		action: actionAX,
		remove: removeAX,
		namedActionCount: await namedAction.count(),
		namedRemoveCount: await namedRemove.count()
	};
	if (initialNames.namedActionCount !== 1 || initialNames.namedRemoveCount !== 1)
		throw new Error(`Chromium computed accessible names are incorrect: ${JSON.stringify(initialNames)}`);

	/* Use the native select keyboard path so filtering and the hash are covered
	 * together with the Action select's persistent name. */
	await clearFilters(page);
	await action.focus();
	await action.press('ArrowDown');
	await page.waitForFunction(() => window.fwliveView.readFilters().action === 'pass', {
		timeout: 5000
	});
	if (await page.getByRole('combobox', { name: 'Filter by Action', exact: true }).count() !== 1)
		throw new Error('Action combobox name must persist after keyboard filtering');
	if (!/action=pass/.test(await page.evaluate(() => location.hash)))
		throw new Error('keyboard filtering must continue updating the URL hash');

	let remove = page.getByRole('link', { name: 'Remove filter', exact: true });
	if (await remove.count() !== 1)
		throw new Error('Chromium computed chip remove name must persist after keyboard filtering');
	const invert = page.getByRole('button', { name: 'Exclude instead', exact: true });
	if (await invert.count() !== 1)
		throw new Error('include chip invert button must retain its translated name');
	await invert.press('Enter');
	await page.waitForFunction(() => window.fwliveView.readFilters().action === '!pass', {
		timeout: 5000
	});
	if (await page.getByRole('combobox', { name: 'Filter by Action', exact: true }).count() !== 1)
		throw new Error('Action combobox name must persist when chip polarity changes');
	remove = page.getByRole('link', { name: 'Remove filter', exact: true });
	if (await remove.count() !== 1)
		throw new Error('chip remove name must remain stable after polarity changes');

	await page.evaluate(() => {
		const view = window.fwliveView;
		const original = view.clearFilter;
		window.__fwliveClearFilterCalls = 0;
		window.__fwliveClearDefaultPrevented = false;
		view.clearFilter = function(field, ev) {
			window.__fwliveClearFilterCalls++;
			const result = original.apply(this, arguments);
			window.__fwliveClearDefaultPrevented = !!(ev && ev.defaultPrevented);
			return result;
		};
	});
	await remove.press('Enter');
	await page.waitForFunction(() => window.fwliveView.readFilters().action === '', {
		timeout: 5000
	});
	const removeResult = await page.evaluate(() => ({
		calls: window.__fwliveClearFilterCalls,
		prevented: window.__fwliveClearDefaultPrevented,
		hash: location.hash
	}));
	if (removeResult.calls !== 1 || !removeResult.prevented || /action=/.test(removeResult.hash))
		throw new Error(`Enter must remove one Action filter and keep its event/hash behavior: ${JSON.stringify(removeResult)}`);
	console.log('OK: Chromium computed names and keyboard Action filter/chip removal');
}

async function testChipAccessibleNamesUpdateOnLocaleChange(page) {
	await clearFilters(page);
	await page.locator('#fwlive-action').selectOption('pass');
	await page.waitForSelector('a.fwlive-chip-remove', { timeout: 5000 });
	if (await page.getByRole('button', { name: 'Exclude instead', exact: true }).count() !== 1)
		throw new Error('English chip invert name must be present before changing translations');

	try {
		await page.evaluate(() => {
			window.fwliveTestTranslations = {
				'Exclude instead': 'Ausschließen',
				'Include instead': 'Einschließen',
				'Remove filter': 'Filter entfernen',
				'Clear all': 'Alle löschen'
			};
			window.fwliveView.renderFilterChips();
		});
		const localized = {
			invert: await page.getByRole('button', { name: 'Ausschließen', exact: true }).count(),
			remove: await page.getByRole('link', { name: 'Filter entfernen', exact: true }).count(),
			clear: await page.getByRole('link', { name: 'Alle löschen', exact: true }).count()
		};
		if (localized.invert !== 1 || localized.remove !== 1 || localized.clear !== 1)
			throw new Error(`chip accessible names must refresh when translations change: ${JSON.stringify(localized)}`);
	} finally {
		await page.evaluate(() => {
			window.fwliveTestTranslations = {};
			window.fwliveView.renderFilterChips();
		});
	}
	console.log('OK: chip accessible names refresh after a locale change');
}

async function testChipStripFocusAcrossPaints(page) {
	await clearFilters(page);
	await page.locator('#fwlive-action').selectOption('pass');
	let invert = page.locator('button.fwlive-chip-invert').first();
	await invert.focus();
	const unchangedPaints = await page.evaluate(() => {
		const view = window.fwliveView;
		window.__fwliveChipFocusedBeforePaint = document.activeElement;
		for (let i = 0; i < 3; i++) view.renderRows(true);
		return {
			sameNode: document.activeElement === window.__fwliveChipFocusedBeforePaint,
			connected: window.__fwliveChipFocusedBeforePaint.isConnected,
			rows: document.querySelectorAll('#fwlive-table tbody tr').length
		};
	});
	if (!unchangedPaints.sameNode || !unchangedPaints.connected)
		throw new Error(`repeated live table paints must retain chip focus: ${JSON.stringify(unchangedPaints)}`);

	const rowChanges = await page.evaluate(() => {
		const view = window.fwliveView;
		const originalEntries = view.entries;
		const beforeId = document.querySelector('button.fwlive-row-expand')._fwliveRowId;
		const first = originalEntries[0];
		const newRow = Object.assign({}, first, {
			id: 'chip-new-live-row',
			message: first.message + ' chip-new-live-row'
		});
		try {
			view.entries = originalEntries.concat([newRow]);
			view.invalidateFilteredRows();
			view.renderRows(true);
			const added = {
				count: document.querySelectorAll('#fwlive-table tbody tr').length,
				hasNewRow: Array.from(document.querySelectorAll('button.fwlive-row-expand'))
					.some((button) => button._fwliveRowId === 'chip-new-live-row'),
				focusKept: document.activeElement === window.__fwliveChipFocusedBeforePaint
			};
			view.entries = originalEntries.slice().reverse();
			view.invalidateFilteredRows();
			view.renderRows(true);
			return {
				beforeId: beforeId,
				afterId: document.querySelector('button.fwlive-row-expand')._fwliveRowId,
				count: added.count,
				hasNewRow: added.hasNewRow,
				focusAfterInsert: added.focusKept,
				focusAfterReorder: document.activeElement === window.__fwliveChipFocusedBeforePaint
			};
		} finally {
			view.entries = originalEntries;
			view.invalidateFilteredRows();
			view.renderRows(true);
		}
	});
	if (
		rowChanges.count !== unchangedPaints.rows + 1 ||
		!rowChanges.hasNewRow ||
		!rowChanges.focusAfterInsert ||
		rowChanges.beforeId === rowChanges.afterId ||
		!rowChanges.focusAfterReorder
	)
		throw new Error(`new/reordered table rows must keep chip focus and repaint: ${JSON.stringify(rowChanges)}`);

	await invert.press('Enter');
	await page.waitForFunction(() => window.fwliveView.readFilters().action === '!pass', {
		timeout: 5000
	});
	const polarityFocus = await page.evaluate(() => ({
		field: document.activeElement && document.activeElement.getAttribute('data-fwlive-chip-field'),
		action: document.activeElement && document.activeElement.getAttribute('data-fwlive-chip-action'),
		name: document.activeElement && document.activeElement.getAttribute('aria-label')
	}));
	if (
		polarityFocus.field !== 'action' ||
		polarityFocus.action !== 'invert' ||
		polarityFocus.name !== 'Include instead'
	)
		throw new Error(`polarity change must keep focus on the surviving invert control: ${JSON.stringify(polarityFocus)}`);

	let remove = page.locator('a.fwlive-chip-remove[data-fwlive-chip-field="action"]');
	await remove.focus();
	const valueFocus = await page.evaluate(() => {
		const view = window.fwliveView;
		const old = document.activeElement;
		document.getElementById('fwlive-action').value = 'block';
		view.onFilterInput();
		return {
			oldConnected: old.isConnected,
			field: document.activeElement && document.activeElement.getAttribute('data-fwlive-chip-field'),
			action: document.activeElement && document.activeElement.getAttribute('data-fwlive-chip-action')
		};
	});
	if (valueFocus.oldConnected || valueFocus.field !== 'action' || valueFocus.action !== 'remove')
		throw new Error(`edited surviving chip must restore its same remove control: ${JSON.stringify(valueFocus)}`);

	const outsideFocus = await page.evaluate(() => {
		const view = window.fwliveView;
		const input = document.getElementById('fwlive-q');
		input.focus();
		document.getElementById('fwlive-action').value = 'drop';
		view.onFilterInput();
		return document.activeElement === input;
	});
	if (!outsideFocus)
		throw new Error('a changed chip strip must not take focus from another filter input');

	const multiFilterState = await page.evaluate(() => {
		const view = window.fwliveView;
		document.getElementById('fwlive-q').value = 'filter';
		view.onFilterInput();
		return view.readFilters();
	});
	if (multiFilterState.action !== 'drop' || multiFilterState.q !== 'filter')
		throw new Error(`fixture must create two chips before removal: ${JSON.stringify(multiFilterState)}`);
	remove = page.locator('a.fwlive-chip-remove[data-fwlive-chip-field="action"]');
	await remove.focus();
	await remove.press('Enter');
	await page.waitForFunction(() => window.fwliveView.readFilters().action === '', { timeout: 5000 });
	const remainingChipFocus = await page.evaluate(() => ({
		q: window.fwliveView.readFilters().q,
		className: document.activeElement && document.activeElement.className,
		chipCount: document.querySelectorAll('.fwlive-chip').length
	}));
	if (
		remainingChipFocus.q !== 'filter' ||
		remainingChipFocus.className !== 'fwlive-chip-clear' ||
		remainingChipFocus.chipCount !== 1
	)
		throw new Error(`removing one chip must move focus to Clear all while a chip survives: ${JSON.stringify(remainingChipFocus)}`);

	await page.evaluate(() => {
		const view = window.fwliveView;
		document.getElementById('fwlive-action').value = 'pass';
		view.onFilterInput();
	});
	if (!(await isFocused(page.locator('a.fwlive-chip-clear'))))
		throw new Error('Clear all focus must survive another chip being added');
	await page.getByRole('link', { name: 'Clear all', exact: true }).press('Enter');
	await page.waitForFunction(() => window.fwliveView.readFilters().action === '', { timeout: 5000 });
	const clearAllFocus = await page.evaluate(() => ({
		filters: window.fwliveView.readFilters(),
		focusId: document.activeElement && document.activeElement.id,
		stripDisplay: document.getElementById('fwlive-chips').style.display,
		hash: location.hash
	}));
	if (
		clearAllFocus.filters.q ||
		clearAllFocus.filters.action ||
		clearAllFocus.focusId !== 'fwlive-q' ||
		clearAllFocus.stripDisplay !== 'none' ||
		/#|action=|q=/.test(clearAllFocus.hash)
	)
		throw new Error(`Clear all must empty the hash/strip and return focus to Quick search: ${JSON.stringify(clearAllFocus)}`);

	await page.evaluate(() => {
		const view = window.fwliveView;
		document.getElementById('fwlive-action').value = 'pass';
		view.onFilterInput();
	});
	remove = page.locator('a.fwlive-chip-remove[data-fwlive-chip-field="action"]');
	await remove.focus();
	await remove.press('Enter');
	await page.waitForFunction(() => window.fwliveView.readFilters().action === '', { timeout: 5000 });
	const lastRemovalFocus = await page.evaluate(() => ({
		focusId: document.activeElement && document.activeElement.id,
		chips: document.querySelectorAll('.fwlive-chip').length,
		hash: location.hash
	}));
	if (lastRemovalFocus.focusId !== 'fwlive-action' || lastRemovalFocus.chips !== 0 || /#|action=/.test(lastRemovalFocus.hash))
		throw new Error(`last chip removal must return focus to its Action filter and clear the hash: ${JSON.stringify(lastRemovalFocus)}`);

	for (const field of ['src', 'dst']) {
		await clearFilters(page);
		await page.evaluate((key) => {
			const view = window.fwliveView;
			const details = document.getElementById('fwlive-more-filters');
			details.open = true;
			document.getElementById(`fwlive-${key}`).value = '192.0.2.99';
			view.onFilterInput();
		}, field);
		await page.locator('#fwlive-more-filters summary').click();
		if (await page.locator('#fwlive-more-filters').evaluate((el) => el.open))
			throw new Error(`More filters must be closed before the ${field} fallback test`);
		const extraRemove = page.locator(`a.fwlive-chip-remove[data-fwlive-chip-field="${field}"]`);
		await extraRemove.focus();
		await extraRemove.press('Enter');
		await page.waitForFunction((key) => window.fwliveView.readFilters()[key] === '', field, {
			timeout: 5000
		});
		const extraFallback = await page.evaluate((key) => ({
			focusId: document.activeElement && document.activeElement.id,
			detailsOpen: document.getElementById('fwlive-more-filters').open
		}), field);
		if (extraFallback.focusId !== `fwlive-${field}` || !extraFallback.detailsOpen)
			throw new Error(`removing ${field} chip must reveal and focus its fallback: ${JSON.stringify(extraFallback)}`);
	}

	await clearFilters(page);
	await page.locator('#fwlive-proto').selectOption('TCP');
	await page.waitForFunction(() => window.fwliveView.readFilters().proto === 'TCP', { timeout: 5000 });
	const protoRemove = page.locator('a.fwlive-chip-remove[data-fwlive-chip-field="proto"]');
	await protoRemove.focus();
	await protoRemove.press('Enter');
	await page.waitForFunction(() => window.fwliveView.readFilters().proto === '', { timeout: 5000 });
	if (!(await isFocused(page.locator('#fwlive-proto'))))
		throw new Error('removing the last protocol chip must return focus to the Protocol menu');
	console.log('OK: repeated/reordered paints, extra-filter/protocol fallback and outside-input focus');
}

async function testChipCallbacksAfterDisposal(page) {
	await clearFilters(page);
	await page.locator('#fwlive-action').selectOption('pass');
	const result = await page.evaluate(() => {
		const view = window.fwliveView;
		const host = document.getElementById('fwlive-chips');
		const remove = host.querySelector('a.fwlive-chip-remove');
		const hashBefore = location.hash;
		view.disposeView();
		view.renderFilterChips();
		remove.click();
		return {
			sameNode: host.querySelector('a.fwlive-chip-remove') === remove,
			filter: view.readFilters().action,
			disposed: view.viewDisposed,
			hashBefore: hashBefore,
			hashAfter: location.hash
		};
	});
	if (
		!result.disposed ||
		!result.sameNode ||
		result.filter !== 'pass' ||
		result.hashAfter !== result.hashBefore
	)
		throw new Error(`late chip paints/actions must be inert after view disposal: ${JSON.stringify(result)}`);
	console.log('OK: late chip paints and callbacks stay inert after disposal');
}

async function testPauseResume(page) {
	const pauseBtn = await requireControl(page, '#fwlive-pause');
	await pauseBtn.click();
	await page.waitForFunction(() => {
		const map = document.querySelector('.fwlive-map');
		return map && map.classList.contains('fwlive-watch-paused');
	}, { timeout: 10000 });
	await pauseBtn.click();
	await page.waitForFunction(() => {
		const map = document.querySelector('.fwlive-map');
		return map && !map.classList.contains('fwlive-watch-paused');
	}, { timeout: 10000 });
	console.log('OK: pause/resume toggle');
}

async function testDisplayDrawer(page) {
	const summary = await requireControl(page, '#fwlive-display-drawer > summary');
	const limit = await requireControl(page, '#fwlive-limit');
	if (!await summary.isVisible() || await limit.isVisible())
		throw new Error('display options must start collapsed');
	await summary.press('Enter');
	if (!await limit.isVisible())
		throw new Error('display options must reveal Limit');
	await summary.press('Space');
	if (await limit.isVisible())
		throw new Error('display options must collapse again');
	console.log('OK: display drawer');
}

function filterLayoutProblem(width) {
	if (document.documentElement.scrollWidth > width)
		return 'page overflow';
	const filters = document.querySelectorAll('#fwlive-filter-panel .fwlive-grid :is(input,select)');
	const seen = [];
	for (const filter of filters) {
		const box = filter.getBoundingClientRect();
		if (!box.width || !box.height)
			return filter.id + ' hidden';
		for (const { id, rect } of seen) {
			if (box.left < rect.right && box.right > rect.left &&
				box.top < rect.bottom && box.bottom > rect.top)
				return filter.id + ' overlaps ' + id;
		}
		seen.push({ id: filter.id, rect: box });
	}
}

async function testResponsiveView(browser) {
	const page = await browser.newPage();
	try {
		await waitForHarness(page);
		// Model Bootstrap's default control width, missing from the bare harness.
		await page.addStyleTag({ content: 'input.cbi-input-text, select.cbi-input-select { width: 210px; }' });
		const toggle = await requireControl(page, '#fwlive-title-row #fwlive-help-toggle');
		const help = await requireControl(page, '#fwlive-help');
		const build = await requireControl(page, '#fwlive-title-row #fwlive-build');
		const mobileBuild = await requireControl(page, '#fwlive-help .fwlive-mobile-build');
		if (await toggle.getAttribute('aria-controls') !== 'fwlive-help' ||
			await toggle.getAttribute('aria-expanded') !== 'false' || await help.isVisible())
			throw new Error('header Help must control the initially collapsed help panel');
		if (await toggle.textContent() !== 'Help')
			throw new Error('header control must show only Help');
		const version = await build.textContent();
		if (!version || await mobileBuild.textContent() !== 'fwlive ' + version)
			throw new Error('desktop and mobile must report the same build');

		await ensureSimpleView(page);
		await page.setViewportSize({ width: 320, height: 900 });
		await page.addStyleTag({ content: 'body { margin: 5px; }' });
		await page.locator('#fwlive-pause').click();
		if (await page.evaluate(() => document.documentElement.scrollWidth > 320))
			throw new Error('paused controls overflow narrow LuCI gutters');
		await page.locator('#fwlive-pause').click();
		const search = page.locator('#fwlive-q');
		await search.fill('no-matching-fixture');
		await page.locator('#fwlive-no-matches').waitFor({ timeout: 5000 });
		if (await page.locator('#fwlive-empty').isVisible())
			throw new Error('filtered results must not suggest enabling logging');
		await page.locator('#fwlive-clear-filters').press('Enter');
		await page.locator('#fwlive-table tbody tr').first().waitFor({ timeout: 5000 });
		if (!await isFocused(search) || await search.inputValue() ||
			await page.locator('#fwlive-no-matches').isVisible())
			throw new Error('Clear filters must restore rows and focus the empty search');
		await page.locator('#fwlive-more-filters summary').click();
		const filters = page.locator('#fwlive-filter-panel .fwlive-grid');
		for (const name of [/Quick search/i, /Custom protocol/i, /Interface/i, /Source IP/i,
			/Source port/i, /Destination IP/i, /Destination port/i]) {
			if (await filters.getByRole('textbox', { name }).count() !== 1)
				throw new Error('missing accessible filter name ' + name);
		}
		for (const name of [/Action/i, /Protocol/i]) {
			if (await filters.getByRole('combobox', { name }).count() !== 1)
				throw new Error('missing accessible filter menu ' + name);
		}
		await openDisplayDrawer(page);
		for (const width of [320, 390, 768, 1366]) {
			await page.setViewportSize({ width, height: 900 });
			await toggle.press('Enter');
			if (!await help.locator('.fwlive-hint-line').isVisible() ||
				await toggle.getAttribute('aria-expanded') !== 'true' ||
				await build.isVisible() !== (width > 850) ||
				await mobileBuild.isVisible() !== (width <= 850))
				throw new Error('incorrect Help or version disclosure at ' + width);
			const summary = help.locator('details > summary');
			await summary.press('Space');
			if (!await help.locator('ul').isVisible())
				throw new Error('full Help must open with Space');
			await summary.press('Space');
			await toggle.press('Space');
			if (await help.isVisible() || !await isFocused(toggle) ||
				await toggle.getAttribute('aria-expanded') !== 'false')
				throw new Error('Help must close and keep keyboard focus');
			for (const mode of ['simple', 'detail']) {
				await page.locator('#fwlive-view-' + mode).click();
				const problem = await page.evaluate(filterLayoutProblem, width);
				if (problem)
					throw new Error(mode + ' at ' + width + 'px: ' + problem);
			}
		}
		console.log('OK: responsive filters, display options and keyboard Help');
	} finally {
		await page.close();
	}
}

async function clearFilters(page) {
	await page.locator('#fwlive-proto').selectOption('');
	await page.locator('#fwlive-proto-custom').fill('');
	await page.locator('#fwlive-action').selectOption('');
	await page.locator('#fwlive-q').fill('');
	const clearAll = page.locator('a.fwlive-chip-clear');
	if (await clearAll.count())
		await clearAll.first().click();
	await page.waitForFunction(() => document.querySelectorAll('.fwlive-chip').length === 0, {
		timeout: 5000
	});
}

async function testFilterAndReload(page) {
	await page.locator('#fwlive-proto').selectOption('TCP');
	await page.locator('#fwlive-more-filters summary').click();
	await page.locator('#fwlive-src').fill('192.0.2.1');
	await page.locator('#fwlive-dport').fill('443');
	await page.locator('.fwlive-chip').nth(2).waitFor();
	const rows = page.locator('#fwlive-table tbody tr');
	assert.equal(await rows.count(), 1);
	const labels = await page.locator('.fwlive-chip-label').allTextContents();
	for (const value of ['TCP', '192.0.2.1', '443'])
		assert.ok(labels.some(label => label.includes(value)), 'missing filter ' + value);
	const flow = await rows.locator('.fwlive-flow-cell').textContent();
	assert.ok(flow.includes('192.0.2.1:1234') && flow.includes('192.0.2.2:443'));
	await page.locator('#fwlive-view-detail').click();
	assert.equal(await rows.count(), 1);
	assert.deepEqual(await rows.locator('.fwlive-addr').allTextContents(), ['192.0.2.1', '192.0.2.2']);
	assert.deepEqual(await rows.locator('.fwlive-port').allTextContents(), ['1234', '443']);
	assert.equal(await rows.locator('.fwlive-proto').textContent(), 'TCP');
	await page.locator('.fwlive-chip-clear').click();
	await rows.nth(5).waitFor();
	assert.equal(await rows.count(), 6);
	assert.equal(await page.locator('.fwlive-chip').count(), 0);

	await page.locator('#fwlive-msg-oneline').click();
	await openDisplayDrawer(page);
	await page.locator('#fwlive-limit').selectOption('50');
	await page.reload();
	await rows.first().waitFor();
	await openDisplayDrawer(page);
	assert.equal(await page.locator('#fwlive-limit').inputValue(), '50');
	for (const id of ['fwlive-view-detail', 'fwlive-msg-oneline'])
		assert.equal(await page.locator('#' + id).getAttribute('aria-pressed'), 'true');
	assert.ok(await page.locator('#fwlive-scroll.fwlive-msg-oneline .fwlive-message').first().isVisible());
	console.log('OK: combined filters, Detail event fields and saved display preferences');
}

async function testProtoCustomWins(page) {
	await clearFilters(page);
	await page.locator('#fwlive-proto').selectOption('TCP');
	await page.waitForSelector('.fwlive-chip', { timeout: 5000 });
	let chip = await page.locator('.fwlive-chip-label').first().textContent();
	if (!/TCP/i.test(chip || ''))
		throw new Error(`expected TCP chip, got: ${chip}`);

	await page.locator('#fwlive-proto-custom').fill('esp');
	await page.waitForFunction(() => {
		const sel = document.getElementById('fwlive-proto');
		const chip = document.querySelector('.fwlive-chip-label');
		return sel && sel.value === '' && chip && /esp/i.test(chip.textContent || '');
	}, { timeout: 5000 });
	const sel = await page.locator('#fwlive-proto').inputValue();
	chip = await page.locator('.fwlive-chip-label').first().textContent();
	if (sel !== '')
		throw new Error(`expected select cleared when typing custom, got select=${sel}`);
	if (!/esp/i.test(chip || ''))
		throw new Error(`expected esp chip from custom input, got: ${chip}`);
	console.log('OK: proto custom wins');
}

async function testChipInvert(page) {
	await clearFilters(page);
	await page.locator('a.fwlive-filter-link', { hasText: /^pass$/i }).first().click();
	await page.waitForSelector('.fwlive-chip', { timeout: 5000 });
	const before = await page.locator('.fwlive-chip-label').first().textContent();
	await page.evaluate(() => {
		const view = window.fwliveView;
		const original = view.invertFilter;
		window.__fwliveInvertCalls = 0;
		view.invertFilter = function() {
			window.__fwliveInvertCalls++;
			return original.apply(this, arguments);
		};
	});
	let invert = page.getByRole('button', { name: 'Exclude instead', exact: true });
	if (await invert.count() !== 1)
		throw new Error('include chip must expose an Exclude instead button');
	await invert.press('Enter');
	await page.waitForFunction(() => {
		const chip = document.querySelector('.fwlive-chip-label');
		return chip && /not pass/i.test(chip.textContent || '');
	}, { timeout: 5000 });
	const after = await page.locator('.fwlive-chip-label').first().textContent();
	if (before === after || !/not pass/i.test(after || ''))
		throw new Error(`chip invert failed: ${before} -> ${after}`);
	const firstCount = await page.evaluate(() => window.__fwliveInvertCalls);
	if (firstCount !== 1)
		throw new Error(`Enter must invert exactly once, got ${firstCount} calls`);
	invert = page.getByRole('button', { name: 'Include instead', exact: true });
	if (await invert.count() !== 1)
		throw new Error('excluded chip must expose an Include instead button');
	await invert.press('Space');
	await page.waitForFunction(() => {
		const chip = document.querySelector('.fwlive-chip-label');
		return chip && !/not pass/i.test(chip.textContent || '');
	}, { timeout: 5000 });
	const secondCount = await page.evaluate(() => window.__fwliveInvertCalls);
	if (secondCount !== 2)
		throw new Error(`Space must invert exactly once more, got ${secondCount} total calls`);
	if (await page.getByRole('button', { name: 'Exclude instead', exact: true }).count() !== 1)
		throw new Error('included chip must restore the Exclude instead accessible name');
	console.log('OK: chip accessible name and Enter/Space inversion');
}

async function ensureSimpleView(page) {
	const simple = await requireControl(page, '#fwlive-view-simple');
	if ((await simple.getAttribute('aria-pressed')) !== 'true') {
		await simple.click();
		await page.waitForFunction(
			() => {
				const el = document.getElementById('fwlive-view-simple');
				return el && el.getAttribute('aria-pressed') === 'true';
			},
			{ timeout: 5000 }
		);
	}
}

const SIMPLE_INSTRUCTION_MESSAGES = {
	timeTitle: 'Activate the message button or click a row to show or hide the full message',
	hint: 'Select an IP, action or protocol to filter. Use ≠ to exclude a value or × to remove a filter.',
	reading: 'In Simple view, select a row to read the full message. Use Pause to hold the table still.',
	shortcut: 'Ctrl+click a rule to open firewall settings.',
	help: 'In Simple view, activate the message button or click a row to show or hide the full message.'
};

function readPoMessage(locale, msgid) {
	const file = path.join(
		ROOT,
		'openwrt-feed/luci-app-fwlive/po',
		locale,
		'luci-app-fwlive.po'
	);
	const prefix = msgid.slice(0, 32);
	for (const block of readFileSync(file, 'utf8').split(/\n\s*\n/)) {
		if (!block.includes(prefix)) continue;
		let id = '';
		let translation = '';
		let field = '';
		for (const line of block.split('\n')) {
			if (line.startsWith('msgid ')) {
				id = JSON.parse(line.slice(line.indexOf('"')));
				field = 'id';
			} else if (line.startsWith('msgstr ')) {
				translation = JSON.parse(line.slice(line.indexOf('"')));
				field = 'translation';
			} else if (line.startsWith('"') && field) {
				const part = JSON.parse(line);
				if (field === 'id') id += part;
				else translation += part;
			}
		}
		if (id === msgid) {
			if (!translation) throw new Error(`empty ${locale} translation for ${msgid}`);
			return translation;
		}
	}
	throw new Error(`missing ${locale} PO entry for ${msgid}`);
}

async function testSimpleActionLayout(page) {
	const actions = ['pass', 'block', 'drop', 'reject'];
	const locales = ['en', 'de', 'ru', 'zh_Hans'].map((name) => {
		const translations = {};
		if (name !== 'en') {
			for (const msgid of [...actions, ...Object.values(SIMPLE_INSTRUCTION_MESSAGES)])
				translations[msgid] = readPoMessage(name, msgid);
		}
		const text = (msgid) => translations[msgid] || msgid;
		return {
			name,
			translations,
			labels: actions.map(text),
			instructions: {
				timeTitle: text(SIMPLE_INSTRUCTION_MESSAGES.timeTitle),
				hint: text(SIMPLE_INSTRUCTION_MESSAGES.hint),
				reading: text(SIMPLE_INSTRUCTION_MESSAGES.reading),
				shortcut: text(SIMPLE_INSTRUCTION_MESSAGES.shortcut),
				help: text(SIMPLE_INSTRUCTION_MESSAGES.help)
			}
		};
	});
	const sizes = [
		{ name: 'phone', width: 320 },
		{ name: 'narrow', width: 390 },
		{ name: 'desktop', width: 1280 }
	];
	const browser = page.context().browser();
	for (const locale of locales) {
		const localePage = await browser.newPage();
		let originalActions = null;
		try {
			await localePage.addInitScript(
				(translations) => { window.fwliveTestTranslations = translations; },
				locale.translations
			);
			await waitForHarness(localePage);
			await clearFilters(localePage);
			await ensureSimpleView(localePage);
			originalActions = await localePage.evaluate(() =>
				window.fwliveView.entries.map((entry) => entry.action)
			);
			const expectedLabels = await localePage.evaluate(({ locale, actions }) => {
				const view = window.fwliveView;
				window.fwliveTestTranslations = locale.translations;
				/* Change the render key before repaint so each locale rebuilds its labels. */
				view.entries.forEach((entry) => (entry.action = 'unknown'));
				view.invalidateFilteredRows();
				view.renderRows(true);
				const expected = {};
				view.entries.forEach((entry, index) => {
					const action = actions[index % actions.length];
					entry.action = action;
					entry.interface = 'br-guest.1234';
					entry.proto = 'ICMPv6';
					expected[String(entry.id)] = locale.labels[index % actions.length];
				});
				view.invalidateFilteredRows();
				view.renderRows(true);
				return expected;
			}, { locale, actions });

			for (const fontSize of [13, 16]) {
				for (const size of sizes) {
					await localePage.setViewportSize({ width: size.width, height: 1000 });
					const geometry = await localePage.evaluate(
						({ fontSize }) => {
							const view = window.fwliveView;
						const map = document.querySelector('.fwlive-map');
						map.style.fontSize = fontSize + 'px';

						const box = (element) => {
							const rect = element.getBoundingClientRect();
							return {
								left: rect.left,
								right: rect.right,
								top: rect.top,
								bottom: rect.bottom,
								width: rect.width,
								height: rect.height
							};
						};
						const table = document.getElementById('fwlive-table');
						const scroll = document.getElementById('fwlive-scroll');
						const rows = Array.from(table.querySelectorAll('tbody tr'))
							.filter((row) => row.querySelector('td.fwlive-action'))
						const cells = rows.map((row) => {
							const action = row.querySelector('td.fwlive-action');
							const link = action.querySelector('a.fwlive-filter-link');
							const button = action.querySelector('button.fwlive-row-expand');
							const time = row.querySelector('td.fwlive-time');
							const range = document.createRange();
							range.selectNodeContents(time);
							const timeText = range.getBoundingClientRect();
							return {
								rowId: button && button._fwliveRowId,
								label: link && link.textContent.trim(),
								action: box(action),
								link: box(link),
								button: box(button),
								time: box(time),
								timeLines: range.getClientRects().length,
								timeText: {
									left: timeText.left,
									right: timeText.right,
									top: timeText.top,
									bottom: timeText.bottom
								},
								actionScrollWidth: action.scrollWidth,
								actionClientWidth: action.clientWidth,
								timeScrollWidth: time.scrollWidth,
								timeClientWidth: time.clientWidth
							};
						});
						const rawTimeTitle = rows[0].querySelector('td.fwlive-time').getAttribute('title');
						const timeTitle = rawTimeTitle && rawTimeTitle.startsWith('"')
							? JSON.parse(rawTimeTitle)
							: rawTimeTitle;
						return {
							cells,
							viewportWidth: window.innerWidth,
							scrollWidth: scroll.scrollWidth,
							scrollClientWidth: scroll.clientWidth,
							actionColumnWidth: parseFloat(
								getComputedStyle(table.querySelector('col.fwlive-col-action')).width
							),
							mapFontSize: parseFloat(getComputedStyle(map).fontSize),
							hint: document.querySelector('.fwlive-hint-line').textContent,
							timeTitle,
							help: document.querySelector('#fwlive-help').textContent
						};
						},
						{ fontSize }
					);

					if (geometry.cells.length !== originalActions.length)
						throw new Error(`expected every fixture action row for ${locale.name}`);
					if (size.name === 'desktop' && geometry.actionColumnWidth < geometry.mapFontSize * 11.5 - 1)
						throw new Error(
							`shipped CSS action column too narrow at ${locale.name}/${fontSize}px/${size.name}: ${geometry.actionColumnWidth}px`
						);
					for (const cell of geometry.cells) {
						if (cell.label !== expectedLabels[cell.rowId])
							throw new Error(
								`wrong ${locale.name} action label for ${cell.rowId}: expected ${expectedLabels[cell.rowId]}, got ${cell.label}`
							);
						if (
							cell.actionScrollWidth > cell.actionClientWidth ||
							cell.timeScrollWidth > cell.timeClientWidth ||
							cell.timeLines !== 1 ||
							cell.link.left < cell.action.left ||
							cell.link.right > cell.action.right ||
							cell.button.right > cell.action.right ||
							cell.button.left < cell.link.right ||
							(size.name === 'desktop'
								? cell.button.right > cell.timeText.left
								: cell.timeText.right > cell.link.left) ||
							cell.timeText.left < cell.time.left ||
							cell.timeText.right > cell.time.right ||
							cell.button.width < 24 ||
							cell.button.height < 24
						)
							throw new Error(
								`localized Action/Time geometry failed at ${locale.name}/${fontSize}px/${size.name}: ${JSON.stringify(cell)}`
							);
					}
					for (const [label, actual, expected, exact] of [
						['Time tooltip', geometry.timeTitle, locale.instructions.timeTitle, true],
						['filter hint', geometry.hint, locale.instructions.hint, true],
						['reading tip', geometry.help, locale.instructions.reading, false],
						['rule shortcut', geometry.help, locale.instructions.shortcut, false],
						['Help text', geometry.help, locale.instructions.help, false]
					]) {
						if (exact ? actual !== expected : !actual.includes(expected))
							throw new Error(
								`${label} is not translated consistently for ${locale.name}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`
							);
					}
					if (size.name !== 'desktop' && geometry.scrollWidth > geometry.scrollClientWidth)
						throw new Error(
							`narrow Simple events must fit without horizontal scrolling: ${JSON.stringify(geometry)}`
						);
				}
			}
		} finally {
			await localePage.close().catch(() => {});
			}
		}
	console.log('OK: Simple Action/Time geometry for en/de/ru/zh_Hans at 13px/16px narrow/desktop widths');
}

const LONG_IPV6_FLOW = {
	src: '2001:db8:0123:4567:89ab:cdef:0123:4567',
	dst: '2001:db8:fedc:ba98:7654:3210:fedc:ba98'
};

async function testSimpleFlowColumnLayout(page) {
	await clearFilters(page);
	// Detail's max-content width must not leak into Simple after switching views.
	await ensureDetailedOneLine(page);
	await ensureSimpleView(page);
	// Freeze the fixture so the harness poll cannot replace it between measurements.
	await page.locator('#fwlive-pause').click();
	await page.evaluate((addrs) => {
		const view = window.fwliveView;
		view.pausedEntries = view.pausedEntries.map(entry => ({ ...entry }));
		const row = view.pausedEntries.find((entry) =>
			String(entry.src || '').startsWith('2001:db8')
		);
		if (!row) throw new Error('missing IPv6 fixture row');
		row.src = addrs.src;
		row.dst = addrs.dst;
		view.invalidateFilteredRows();
		view.renderRows(true);
	}, LONG_IPV6_FLOW);

	await page.setViewportSize({ width: 320, height: 900 });
	const longFlow = page.locator('.fwlive-flow-cell', { hasText: LONG_IPV6_FLOW.src }).first();
	if (!await longFlow.isVisible() || await longFlow.evaluate(el => el.scrollWidth > el.clientWidth))
		throw new Error('long IPv6 endpoints must fit a mobile event');
	const expand = page.locator('tr', { has: longFlow }).locator('.fwlive-row-expand');
	await expand.click();
	const message = page.locator('.fwlive-msg-expand-body').first();
	await message.waitFor({ timeout: 2000 });
	if (await page.locator('#fwlive-scroll').evaluate(el => el.scrollWidth > el.clientWidth))
		throw new Error('expanded mobile event overflows its container');
	await expand.click();

	await page.setViewportSize({ width: 960, height: 900 });
	const geometry = await page.evaluate(() => {
		const table = document.getElementById('fwlive-table');
		const scroll = document.getElementById('fwlive-scroll');
		const map = document.querySelector('.fwlive-map');
		map.style.maxWidth = '940px';

		const box = (element) => {
			const rect = element.getBoundingClientRect();
			return {
				left: rect.left,
				right: rect.right,
				width: rect.width
			};
		};
		const contentRight = (element) => {
			const range = document.createRange();
			range.selectNodeContents(element);
			return range.getBoundingClientRect().right;
		};

		const row = Array.from(table.querySelectorAll('tbody tr')).find((tr) => {
			const flow = tr.querySelector('td.fwlive-flow-cell');
			return flow && flow.textContent.includes('2001:db8');
		});
		if (!row) throw new Error('missing rendered long IPv6 flow row');

		const flow = row.querySelector('td.fwlive-flow-cell');
		const proto = row.querySelector('td.fwlive-proto');
		const rule = row.querySelector('td.fwlive-rule');
		const flowBox = box(flow);
		const flowContentRight = contentRight(flow);

		return {
			flowWidth: flowBox.width,
			flowRight: flowBox.right,
			flowContentRight,
			protoLeft: proto ? box(proto).left : null,
			ruleLeft: rule ? box(rule).left : null,
			ruleRight: rule ? box(rule).right - box(table).left : null,
			scrollable: ['auto', 'scroll'].includes(getComputedStyle(scroll).overflowX),
			flowColumnWidth: parseFloat(
				getComputedStyle(table.querySelector('col.fwlive-col-flow')).width
			),
			scrollWidth: scroll.scrollWidth,
			scrollClientWidth: scroll.clientWidth
		};
	});

	if (geometry.flowWidth <= 0)
		throw new Error(`Simple Flow cell must have width: ${JSON.stringify(geometry)}`);
	if (geometry.flowColumnWidth < 300)
		throw new Error(
			`Simple Flow column width too narrow: ${JSON.stringify(geometry)}`
		);
	if (geometry.flowContentRight > geometry.flowRight + 0.5)
		throw new Error(
			`Flow content painted past its cell: ${JSON.stringify(geometry)}`
		);
	if (geometry.protoLeft != null && geometry.protoLeft < geometry.flowRight - 0.5)
		throw new Error(
			`Flow overlapped Proto column: ${JSON.stringify(geometry)}`
		);
	if (geometry.ruleLeft != null && geometry.ruleLeft < geometry.protoLeft - 0.5)
		throw new Error(
			`Proto overlapped Rule column: ${JSON.stringify(geometry)}`
		);
	if (geometry.ruleRight > geometry.scrollClientWidth &&
		(!geometry.scrollable || geometry.ruleRight > geometry.scrollWidth + 1))
		throw new Error(`Rule column is unreachable: ${JSON.stringify(geometry)}`);

	await page.locator('#fwlive-pause').click();
	console.log('OK: Simple Flow/Proto/Rule geometry with long IPv6 flow');
}

async function expansionButtonByRowId(page, rowId, name) {
	const button = page.locator('fwlive_row=' + rowId).getByRole('button', { name, exact: true });
	if (await button.count() !== 1)
		throw new Error(`button ${rowId} is not exposed as ${name}`);
	return button;
}

async function isFocused(locator) {
	return locator.evaluate((element) => element === document.activeElement);
}

async function testPausedExpansionKeepsSnapshot(browser) {
	const page = await browser.newPage();
	try {
		await waitForHarness(page);
		await page.evaluate(() => {
			const view = window.fwliveView;
			const row = (i) => ({
				id: 'log:' + i, log_id: i, timestamp: 1717675740 + i,
				action: 'drop', action_raw: 'DROP', proto: 'TCP',
				src: '192.0.2.' + i, dst: '198.51.100.1', message: 'DROP SRC=192.0.2.' + i
			});
			view.rowLimit = 25;
			view.entries = Array.from({ length: 25 }, (_, i) => row(i + 1));
			view.renderRows(true);
			view.onPauseClick();
			view.entries = view.entries.concat(Array.from({ length: 35 }, (_, i) => row(i + 26)));
		});
		const target = await expansionButtonByRowId(page, 'log:10', 'Show full message');
		await target.focus();
		await page.keyboard.press('Enter');
		const result = await page.evaluate(() => ({
			focus: document.activeElement._fwliveRowId,
			expanded: document.activeElement.getAttribute('aria-expanded'),
			ids: Array.from(document.querySelectorAll('#fwlive-table tbody tr'))
				.map((row) => row._fwliveRowId).filter(Boolean),
			stored: window.fwliveView.entries.length
		}));
		if (result.focus !== 'log:10' || result.expanded !== 'true' || result.stored < 60 ||
			result.ids.length !== 25 || !result.ids.includes('log:10') || result.ids.includes('log:60'))
			throw new Error(`paused expansion lost its snapshot or focus: ${JSON.stringify(result)}`);
		console.log('OK: paused expansion retains snapshot and keyboard focus as buffer grows');
	} finally {
		await page.close();
	}
}

async function testSimpleExpansionKeyboard(page) {
	await clearFilters(page);
	await ensureSimpleView(page);
	await page.evaluate(() => {
		const view = window.fwliveView;
		const original = view.onRowClick;
		window.__fwliveRowClickCalls = 0;
		view.onRowClick = function () {
			window.__fwliveRowClickCalls++;
			return original.apply(this, arguments);
		};
	});

	const structure = await page.locator('#fwlive-table').evaluate((table) => {
		const row = table.querySelector('tbody tr');
		const button = row && row.querySelector('button.fwlive-row-expand');
		return {
			table: table.tagName,
			head: table.querySelector('thead th') && table.querySelector('thead th').tagName,
			row: row && row.tagName,
			rowRole: row && row.getAttribute('role'),
			rowTabindex: row && row.getAttribute('tabindex'),
			button: button && button.tagName,
			buttonCell: button && button.closest('td') && button.closest('td').tagName,
			rowExpansionRoles: table.querySelectorAll('tbody tr[role]').length
		};
	});
	if (
		structure.table !== 'TABLE' ||
		structure.head !== 'TH' ||
		structure.row !== 'TR' ||
		structure.rowRole !== null ||
		structure.rowTabindex !== null ||
		structure.button !== 'BUTTON' ||
		structure.buttonCell !== 'TD' ||
		structure.rowExpansionRoles !== 0
	)
		throw new Error(
			`expansion must preserve native table semantics: ${JSON.stringify(structure)}`
		);

	const link = page.locator('#fwlive-table tbody tr a.fwlive-filter-link').first();
	await link.click();
	await page.waitForSelector('.fwlive-chip', { timeout: 5000 });
	const linkState = await page.evaluate(() => ({
		expanded: window.fwliveView.expandedRowId,
		panels: document.querySelectorAll('#fwlive-table tbody tr.fwlive-msg-expand').length
	}));
	if (linkState.expanded !== null || linkState.panels !== 0)
		throw new Error(
			`filter-link clicks must not also expand rows: ${JSON.stringify(linkState)}`
		);
	await clearFilters(page);

	const targetId = 'log:5';
	const mouseRow = page.locator('fwlive_row=' + targetId);
	const targetKey = await mouseRow.evaluate((row) => row._fwliveEventKey);
	let clicks = await page.evaluate(() => window.__fwliveRowClickCalls);
	await mouseRow.locator('td.fwlive-time').click();
	await page.waitForFunction((key) => window.fwliveView.expandedRowId === key, targetKey);
	let afterMouseOpen = await page.evaluate(() => window.__fwliveRowClickCalls);
	if (afterMouseOpen !== clicks + 1)
		throw new Error(`existing row click must toggle once, got ${afterMouseOpen - clicks}`);
	clicks = afterMouseOpen;
	await mouseRow.locator('td.fwlive-time').click();
	await page.waitForFunction(() => window.fwliveView.expandedRowId === null);
	const afterMouseClose = await page.evaluate(() => window.__fwliveRowClickCalls);
	if (afterMouseClose !== clicks + 1)
		throw new Error(`second row click must collapse once, got ${afterMouseClose - clicks}`);

	let show = await expansionButtonByRowId(page, targetId, 'Show full message');
	const actionLink = show.locator('xpath=ancestor::tr').locator('a.fwlive-filter-link').first();
	if ((await actionLink.count()) !== 1)
		throw new Error('target row must retain its action filter link');
	await actionLink.focus();
	await page.keyboard.press('Tab');
	if (!(await isFocused(show)))
		throw new Error('Tab from the action filter link must reach the message button');

	clicks = await page.evaluate(() => window.__fwliveRowClickCalls);
	await page.keyboard.press('Enter');
	await page.waitForFunction((key) => window.fwliveView.expandedRowId === key, targetKey);
	const afterEnter = await page.evaluate(() => window.__fwliveRowClickCalls);
	if (afterEnter !== clicks + 1)
		throw new Error(`Enter must expand exactly once, got ${afterEnter - clicks}`);
	let hide = page.getByRole('button', { name: 'Hide full message', exact: true });
	if ((await hide.count()) !== 1 || !(await isFocused(hide)))
		throw new Error('expanded control must update its accessible name and retain focus');
	const expanded = await page.evaluate(() => {
		const button = document.activeElement;
		const id = button && button.getAttribute('aria-controls');
		const panel = id && document.getElementById(id);
		return {
			label: button && button.getAttribute('aria-label'),
			expanded: button && button.getAttribute('aria-expanded'),
			controls: id,
			panelTag: panel && panel.tagName,
			panelText: panel && panel.textContent,
			images: panel ? panel.querySelectorAll('img').length : -1,
			rowId: button && button._fwliveRowId
		};
	});
	if (
		expanded.label !== 'Hide full message' ||
		expanded.expanded !== 'true' ||
		expanded.controls !== 'fwlive-expanded-message' ||
		expanded.panelTag !== 'PRE' ||
		expanded.rowId !== targetId ||
		!String(expanded.panelText).includes('<img src=x onerror=alert(1)>') ||
		expanded.images !== 0
	)
		throw new Error(`expanded panel association/text failed: ${JSON.stringify(expanded)}`);

	clicks = afterEnter;
	await page.keyboard.press('Space');
	await page.waitForFunction(() => window.fwliveView.expandedRowId === null);
	const afterSpace = await page.evaluate(() => window.__fwliveRowClickCalls);
	if (afterSpace !== clicks + 1)
		throw new Error(`Space must collapse exactly once, got ${afterSpace - clicks}`);
	show = await expansionButtonByRowId(page, targetId, 'Show full message');
	if (!(await isFocused(show)) || (await page.locator('#fwlive-expanded-message').count()))
		throw new Error('collapsed control must keep focus and remove its panel association');

	/* A live paint can reorder rows after the retained-focus assertion.
	 * Use the actual focused control, not a previously computed ordinal. */
	await page.evaluate(() => {
		const view = window.fwliveView;
		view.entries.reverse();
		view.invalidateFilteredRows();
		view.renderRows(true);
	});
	const retainedRowId = await page.evaluate(() => document.activeElement?._fwliveRowId);
	if (retainedRowId !== targetId)
		throw new Error(`row reorder must retain keyboard focus: ${retainedRowId}`);
	clicks = afterSpace;
	await page.keyboard.press('Enter');
	await page.waitForFunction((key) => window.fwliveView.expandedRowId === key, targetKey);
	hide = page.getByRole('button', { name: 'Hide full message', exact: true });
	await page.evaluate((id) => {
		const view = window.fwliveView;
		window.__fwliveOldExpandButton = document.activeElement;
		const row = view.entries.find((entry) => String(entry.id) === id);
		if (!row) throw new Error('target row missing before same-row refresh');
		row.message += ' refreshed-keyed-row';
		view.invalidateFilteredRows();
		view.renderRows(true);
	}, targetId);
	const refreshFocus = await page.evaluate(() => ({
		oldConnected: window.__fwliveOldExpandButton.isConnected,
		sameNode: document.activeElement === window.__fwliveOldExpandButton,
		rowId: document.activeElement && document.activeElement._fwliveRowId,
		panelText: document.getElementById('fwlive-expanded-message')?.textContent || ''
	}));
	if (
		refreshFocus.oldConnected ||
		refreshFocus.sameNode ||
		refreshFocus.rowId !== targetId ||
		!refreshFocus.panelText.includes('refreshed-keyed-row') ||
		!(await isFocused(hide))
	)
		throw new Error(
			`same-row keyed rebuild must restore focus and updated message: ${JSON.stringify(refreshFocus)}`
		);

	await page.evaluate(() => {
		const view = window.fwliveView;
		view.entries.reverse();
		view.invalidateFilteredRows();
		view.renderRows(true);
	});
	const reorderedFocus = await page.evaluate(() => {
		const button = document.activeElement;
		const row = button && button.closest('tr');
		return {
			rowId: button && button._fwliveRowId,
			focused: !!(button && button.classList.contains('fwlive-row-expand')),
			panelImmediatelyFollows: !!(
				row &&
				row.nextElementSibling &&
				row.nextElementSibling.classList.contains('fwlive-msg-expand')
			)
		};
	});
	if (
		reorderedFocus.rowId !== targetId ||
		!reorderedFocus.focused ||
		!reorderedFocus.panelImmediatelyFollows
	)
		throw new Error(
			`reordered row must keep disclosure focus and association: ${JSON.stringify(reorderedFocus)}`
		);

	await page.evaluate(() => {
		const view = window.fwliveView;
		const query = document.getElementById('fwlive-q');
		query.value = 'u2-filter-no-match';
		view.invalidateFilteredRows();
		view.renderRows(true);
	});
	const filteredOut = await page.evaluate(() => ({
		button: Array.from(document.querySelectorAll('button.fwlive-row-expand')).some(
			(node) => node._fwliveRowId === 'log:5'
		),
		panel: !!document.getElementById('fwlive-expanded-message'),
		oldConnected: !window.__fwliveOldExpandButton.isConnected,
		focusedExpander: !!document.activeElement.closest?.('button.fwlive-row-expand')
	}));
	if (
		filteredOut.button ||
		filteredOut.panel ||
		!filteredOut.oldConnected ||
		filteredOut.focusedExpander
	)
		throw new Error(
			`filtering must remove the row and stale focus target: ${JSON.stringify(filteredOut)}`
		);
	await page.evaluate(() => {
		const view = window.fwliveView;
		document.getElementById('fwlive-q').value = '';
		view.expandedRowId = null;
		view.invalidateFilteredRows();
		view.renderRows(true);
	});

	const removable = await expansionButtonByRowId(page, targetId, 'Show full message');
	await removable.focus();
	await page.evaluate((id) => {
		const view = window.fwliveView;
		view.entries = view.entries.filter((entry) => String(entry.id) !== id);
		view.invalidateFilteredRows();
		view.renderRows(true);
	}, targetId);
	if (
		await page
			.locator('button.fwlive-row-expand')
			.evaluateAll((nodes) => nodes.some((button) => button._fwliveRowId === 'log:5'))
	)
		throw new Error('removing a row must remove its expansion control');

	const remaining = page.locator('button.fwlive-row-expand').first();
	await remaining.focus();
	await page.evaluate(() => window.fwliveView.setViewMode('detailed'));
	await page.waitForFunction(() => window.fwliveView.viewMode === 'detailed');
	const detail = await page.evaluate(() => ({
		controls: document.querySelectorAll('button.fwlive-row-expand').length,
		panels: document.querySelectorAll('#fwlive-table tbody tr.fwlive-msg-expand').length,
		rows: document.querySelectorAll('#fwlive-table tbody tr').length,
		messageCells: document.querySelectorAll('#fwlive-table tbody td.fwlive-message').length,
		rowRoles: document.querySelectorAll('#fwlive-table tbody tr[role]').length
	}));
	if (detail.controls || detail.panels || !detail.rows || !detail.messageCells || detail.rowRoles)
		throw new Error(
			`Detail view must remain native and keep message columns: ${JSON.stringify(detail)}`
		);
	await page.evaluate(() => window.fwliveView.setViewMode('simple'));
	await page.waitForFunction(() => window.fwliveView.viewMode === 'simple');
	console.log(
		'OK: Simple message button tab order, keyboard, focus, association, filtering and table semantics'
	);
}

// Let Chromium resolve color(srgb ...) and composite translucent backgrounds,
// including the paused strip, before measuring text contrast.
function watchPaint(el) {
	const ctx = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
	function paint(color) {
		ctx.fillStyle = color;
		ctx.fillRect(0, 0, 1, 1);
		return Array.from(ctx.getImageData(0, 0, 1, 1).data).slice(0, 3);
	}
	function luminance(rgb) {
		const [r, g, b] = rgb.map(n => n / 255).map(c =>
			c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
		return 0.2126 * r + 0.7152 * g + 0.0722 * b;
	}
	const layers = [];
	for (let node = el.parentElement; node; node = node.parentElement)
		layers.unshift(getComputedStyle(node).backgroundColor);
	const under = layers.map(paint).at(-1);
	const background = paint(getComputedStyle(el).backgroundColor);
	const text = paint(getComputedStyle(el).color);
	const [lo, hi] = [luminance(background), luminance(text)].sort((a, b) => a - b);
	return {
		tint: Math.max(...background.map((c, i) => Math.abs(c - under[i]))),
		contrast: (hi + 0.05) / (lo + 0.05)
	};
}

async function testProtocolContrast(browser) {
	const page = await browser.newPage({ hasTouch: true, viewport: { width: 390, height: 900 } });
	try {
		await waitForHarness(page);
		await page.locator('#fwlive-pause').click();
		const map = page.locator('.fwlive-map');
		const row = page.locator('tr.fwlive-row-deny').first();
		const protocol = row.locator('.fwlive-proto a');
		const action = row.locator('.fwlive-action a');
		for (const [bg, text, primary] of [['#fff', '#404040', '#1976d2'], ['#222', '#bfbfbf', '#4da1c0']]) {
			await page.addStyleTag({ content: `body { background: ${bg}; color: ${text};
				--primary-color-high: ${primary}; --text-color-high: ${text}; --background-color-medium: ${bg}; }` });
			for (const tint of ['classic', 'accessible']) {
				await map.evaluate((el, value) => { el.dataset.rowTint = value; }, tint);
				await page.mouse.move(1, 1);
				const color = await action.evaluate(el => getComputedStyle(el).color);
				await action.hover();
				assert.equal(await action.evaluate(el => getComputedStyle(el).color), color);
				await protocol.hover();
				const { contrast } = await protocol.evaluate(watchPaint);
				assert.ok(contrast >= 4.5, `${bg} ${tint} hovered protocol: ${contrast}`);
				assert.equal(await protocol.evaluate(el => getComputedStyle(el).textDecorationStyle), 'solid');
				await page.mouse.move(1, 1);
				await protocol.focus();
				await page.keyboard.press('Shift+Tab');
				await page.keyboard.press('Tab');
				assert.ok(await protocol.evaluate(el => el.matches(':focus-visible')));
				assert.ok((await protocol.evaluate(watchPaint)).contrast >= 4.5);
			}
		}
		console.log('OK: protocol link contrast and action colors in both palettes and row tints');
	} finally {
		await page.close();
	}
}

async function testSegmentToggles(browser) {
	const page = await browser.newPage();
	try {
		await waitForHarness(page);
		const { simple, detail, wrap, oneline } = await requireSegmentButtons(page);
		const style = page.locator('.fwlive-map > style');
		const css = await style.textContent();
		// Bootstrap light and dark, then the same surfaces without LuCI tokens
		// or without CSS mix support. A JS CSS.supports stub cannot change paint.
		for (const [bg, text, primary] of [['#fff', '#404040', '#1976d2'], ['#222', '#bfbfbf', '#4da1c0']]) {
			for (const mode of ['normal', 'missing', 'unsupported']) {
				const theme = mode === 'missing' ? '' :
					`--primary-color-high: ${primary}; --text-color-high: ${text}; --text-color-medium: #808080;`;
				const source = mode === 'unsupported' ? css.replaceAll('color-mix(', 'unknown-mix(') : css;
				await style.evaluate((el, value) => { el.textContent = value; },
					`${source}\nbody { background: ${bg}; color: ${text}; ${theme} }`);
				const checkText = async control => {
					assert.ok(await control.isVisible());
					const { contrast, tint } = await control.evaluate(watchPaint);
					assert.ok(contrast >= 4.5, `${bg} ${mode} ${control}: contrast ${contrast}`);
					return tint;
				};
				const select = async (selected, other) => {
					await selected.click();
					assert.equal(await selected.getAttribute('aria-pressed'), 'true');
					assert.equal(await other.getAttribute('aria-pressed'), 'false');
					// Require a visible channel change beyond pixel rounding.
					assert.ok(await checkText(selected) >= 8, `${bg} ${mode} ${selected}: no visible selection`);
					assert.equal((await other.evaluate(watchPaint)).tint, 0);
				};
				await checkText(page.locator('#fwlive-help-toggle'));
				await select(detail, simple);
				await select(oneline, wrap);
				await page.locator('#fwlive-pause').click();
				await select(wrap, oneline);
				await select(simple, detail);
				await checkText(page.locator('.fwlive-watch-group-label').first());
				await checkText(page.locator('#fwlive-watch-label'));
				await checkText(page.locator('#fwlive-status.fwlive-status-paused'));
				await checkText(page.locator('#fwlive-help-toggle'));
				await page.locator('#fwlive-pause').click();
			}
		}
		console.log('OK: segment paint follows selection and watch text stays readable in light and dark themes');
	} finally {
		await page.close();
	}
}

async function ensureDetailedOneLine(page) {
	const { detail, oneline } = await requireSegmentButtons(page);
	if (await detail.getAttribute('aria-pressed') !== 'true') {
		await detail.click();
		await page.waitForFunction(() => {
			const el = document.getElementById('fwlive-view-detail');
			return el && el.getAttribute('aria-pressed') === 'true';
		}, { timeout: 5000 });
	}

	if (await oneline.getAttribute('aria-pressed') !== 'true') {
		await oneline.click();
		await page.waitForFunction(() => {
			const el = document.getElementById('fwlive-msg-oneline');
			return el && el.getAttribute('aria-pressed') === 'true';
		}, { timeout: 5000 });
	}
}

async function testFixtureRowsAndTextSafety(page) {
	await clearFilters(page);
	await ensureDetailedOneLine(page);
	await page.waitForFunction(() =>
		document.querySelectorAll('#fwlive-table tbody tr').length >= 6,
		{ timeout: 10000 }
	);
	const result = await page.evaluate(() => {
		const table = document.getElementById('fwlive-table');
		const addressCells = table ? Array.from(table.querySelectorAll('td.fwlive-addr'))
			.map((cell) => cell.textContent || '') : [];
		return {
			text: table ? table.textContent || '' : '',
			addressCells,
			images: table ? table.querySelectorAll('img').length : 0,
			ansi: table ? (table.textContent || '').indexOf('\u001b[31mDROP\u001b[0m') >= 0 : false
		};
	});
	if (!result.addressCells.some((text) => text.includes('2001:db8::1')) ||
		!result.addressCells.some((text) => text.includes('2001:db8::2')))
		throw new Error('IPv6 fixture must remain visible in source/destination address cells');
	if (!result.text.includes('<img src=x onerror=alert(1)>'))
		throw new Error('hostile message fixture must remain visible as text');
	if (!result.text.includes('x'.repeat(320)))
		throw new Error('overlong one-line message must remain available in full');
	if (!result.ansi)
		throw new Error('ANSI message fixture must remain visible without interpretation');
	if (result.images !== 0)
		throw new Error('hostile message fixture must not create an img element');
	console.log('OK: IPv6, one-line, ANSI, overlong, and hostile-row fixtures');
}

async function testHostnamesToggle(page) {
	await clearFilters(page);
	/* Simple view so filteredRows() still has the canned log IPs. */
	const simple = await requireControl(page, '#fwlive-view-simple');
	await simple.click();

	await page.evaluate(() => {
		window.fwliveResolveCalls = [];
		const v = window.fwliveView;
		if (v.hostnameCache)
			v.hostnameCache.clear();
		if (v.hostnameFailed)
			v.hostnameFailed.clear();
		v.resolveInFlight = false;
	});

	await openDisplayDrawer(page);
	const cb = page.locator('#fwlive-show-hostnames');
	if (await cb.isChecked())
		await cb.uncheck();
	const genBefore = await page.evaluate(() => window.fwliveView.resolveGeneration);
	await cb.check();

	await page.waitForFunction(() => {
		const v = window.fwliveView;
		return v &&
			window.fwliveResolveCalls.length > 0 &&
			v.hostnameCache &&
			v.hostnameCache.has('192.0.2.1') &&
			v.hostnameCache.get('192.0.2.1') === 'src-host';
	}, { timeout: 10000 });

	const genAfter = await page.evaluate(() => window.fwliveView.resolveGeneration);
	if (genAfter <= genBefore)
		throw new Error('hostnames toggle must bump resolveGeneration');

	const calls = await page.evaluate(() => window.fwliveResolveCalls);
	if (!calls.length || !calls[0].includes('192.0.2.1'))
		throw new Error('resolve RPC must be called with row IPs, got: ' + JSON.stringify(calls));

	console.log('OK: hostnames resolve called and names applied');
}

async function dumpFilterLinkFocus(page) {
	return page.evaluate(() => {
		const links = Array.from(document.querySelectorAll('#fwlive-table tbody a.fwlive-filter-link'))
			.map((node) => ({
				field: node._fwliveFilterField || null,
				rowId: node._fwliveRowId || null,
				text: (node.textContent || '').slice(0, 40)
			}));
		const view = window.fwliveView;
		const active = document.activeElement;
		return {
			viewMode: view && view.viewMode,
			showHostnames: view && view.showHostnames,
			inFlight: view && view.resolveInFlight,
			activeId: active && active.id,
			activeTag: active && active.tagName,
			activeField: active && active._fwliveFilterField,
			activeText: active && (active.textContent || '').slice(0, 40),
			oldConnected: !!(window.__fwliveOldSrcLink && window.__fwliveOldSrcLink.isConnected),
			links: links.slice(0, 12)
		};
	});
}

async function holdHostnameResolve(page, names) {
	await page.evaluate((replyNames) => {
		const view = window.fwliveView;
		view.resolveGeneration = (view.resolveGeneration || 0) + 1;
		view.resolveInFlight = false;
		view.resolveLoadShed = false;
		view.resolveShedUntil = 0;
		view.resolveErrorUntil = 0;
		if (view.hostnameCache) view.hostnameCache.clear();
		if (view.hostnameFailed) view.hostnameFailed.clear();
		view.showHostnames = false;
		const box = document.getElementById('fwlive-show-hostnames');
		if (box) box.checked = false;
		let release;
		const held = new Promise((resolve) => {
			release = resolve;
		});
		window.__fwliveResolveHeld = held;
		window.__fwliveResolveRelease = release;
		const applyMock = window.setFwliveResolveMock(function () {
			return window.__fwliveResolveHeld.then(function () {
				return { names: replyNames };
			});
		});
		if (typeof window.__fwlivePrevResolveMock === 'undefined')
			window.__fwlivePrevResolveMock = applyMock;
		view.renderRows(true);
	}, names);
}

async function testHostnameFilterLinkFocus(page) {
	await clearFilters(page);
	const detail = await requireControl(page, '#fwlive-view-detail');
	await detail.click();
	await page.waitForFunction(() => {
		const el = document.getElementById('fwlive-view-detail');
		return el && el.getAttribute('aria-pressed') === 'true';
	}, { timeout: 5000 });

	await openDisplayDrawer(page);
	const cb = page.locator('#fwlive-show-hostnames');

	try {
		await holdHostnameResolve(page, { '192.0.2.1': 'src-host' });
		if (await cb.isChecked()) await cb.uncheck();
		const srcReady = await page.waitForFunction(() => {
			const link = Array.from(document.querySelectorAll('#fwlive-table tbody a.fwlive-filter-link'))
				.find((node) => node._fwliveFilterField === 'src' && node.textContent.includes('192.0.2.1'));
			return !!(link && link.isConnected);
		}, { timeout: 5000 }).then(() => true, () => false);
		if (!srcReady)
			throw new Error('source filter link 192.0.2.1 not found: ' +
				JSON.stringify(await dumpFilterLinkFocus(page)));

		await cb.check();
		const inFlight = await page.waitForFunction(() => window.fwliveView.resolveInFlight === true, {
			timeout: 5000
		}).then(() => true, () => false);
		if (!inFlight)
			throw new Error('held PTR must leave resolve in flight: ' +
				JSON.stringify(await dumpFilterLinkFocus(page)));

		const focused = await page.evaluate(() => {
			const link = Array.from(document.querySelectorAll('#fwlive-table tbody a.fwlive-filter-link'))
				.find((node) => node._fwliveFilterField === 'src' && node.textContent.includes('192.0.2.1'));
			if (!link) return { found: false };
			link.focus();
			window.__fwliveOldSrcLink = link;
			return {
				found: true,
				tag: document.activeElement && document.activeElement.tagName,
				field: document.activeElement && document.activeElement._fwliveFilterField,
				rowId: document.activeElement && document.activeElement._fwliveRowId
			};
		});
		if (!focused.found || focused.tag !== 'A' || focused.field !== 'src')
			throw new Error(`source filter link must take focus before the PTR reply: ${JSON.stringify(focused)}`);

		await page.evaluate(() => window.__fwliveResolveRelease());
		const restored = await page.waitForFunction(() => {
			const active = document.activeElement;
			const old = window.__fwliveOldSrcLink;
			return !!(
				active &&
				active.classList.contains('fwlive-filter-link') &&
				active._fwliveFilterField === 'src' &&
				active.textContent.includes('src-host') &&
				old &&
				!old.isConnected
			);
		}, { timeout: 5000 }).then(() => true, () => false);
		if (!restored)
			throw new Error('hostname rebuild must restore the surviving source filter link: ' +
				JSON.stringify(await dumpFilterLinkFocus(page)));

		await holdHostnameResolve(page, { '192.0.2.2': 'dst-host' });
		if (await cb.isChecked()) await cb.uncheck();
		await page.waitForFunction(() => {
			const link = Array.from(document.querySelectorAll('#fwlive-table tbody a.fwlive-filter-link'))
				.find((node) => node._fwliveFilterField === 'src' && node.textContent.includes('192.0.2.1'));
			return !!(link && link.isConnected);
		}, { timeout: 5000 });
		await cb.check();
		const secondFlight = await page.waitForFunction(() => window.fwliveView.resolveInFlight === true, {
			timeout: 5000
		}).then(() => true, () => false);
		if (!secondFlight)
			throw new Error('second held PTR must leave resolve in flight: ' +
				JSON.stringify(await dumpFilterLinkFocus(page)));
		await page.evaluate(() => {
			const link = Array.from(document.querySelectorAll('#fwlive-table tbody a.fwlive-filter-link'))
				.find((node) => node._fwliveFilterField === 'src' && node.textContent.includes('192.0.2.1'));
			if (link) link.focus();
			document.getElementById('fwlive-q').focus();
		});
		await page.evaluate(() => window.__fwliveResolveRelease());
		const keptSearch = await page.waitForFunction(() => {
			const link = Array.from(document.querySelectorAll('#fwlive-table tbody a.fwlive-filter-link'))
				.find((node) => node._fwliveFilterField === 'dst' && String(node.textContent).includes('dst-host'));
			return !!(link && document.activeElement && document.activeElement.id === 'fwlive-q');
		}, { timeout: 5000 }).then(() => true, () => false);
		if (!keptSearch)
			throw new Error('hostname rebuild must not steal Quick search focus: ' +
				JSON.stringify(await dumpFilterLinkFocus(page)));
		console.log('OK: hostname row rebuild restores source-link focus and does not steal from Quick search');
	} finally {
		await page.evaluate(() => {
			if (typeof window.__fwlivePrevResolveMock !== 'undefined') {
				window.setFwliveResolveMock(window.__fwlivePrevResolveMock);
				delete window.__fwlivePrevResolveMock;
			}
			delete window.__fwliveResolveHeld;
			delete window.__fwliveResolveRelease;
			delete window.__fwliveOldSrcLink;
			const view = window.fwliveView;
			if (view) {
				view.showHostnames = false;
				view.resolveInFlight = false;
			}
			const cb = document.getElementById('fwlive-show-hostnames');
			if (cb) cb.checked = false;
		});
	}
}

async function testPollErrorBanner(page) {
	await page.evaluate(async () => {
		window.__fwlivePrevPollMock = window.setFwlivePollMock(function() {
			return { log: [], error: 'filter_failed' };
		});
		await window.fwliveView.fetchEntries();
		window.fwliveView.updateStatus();
	});
	try {
		await page.waitForFunction(() => {
			const el = document.getElementById('fwlive-status');
			return el && /could not read the firewall log/i.test(el.textContent || '');
		}, { timeout: 10000 });
		console.log('OK: poll error banner (#233)');
	} finally {
		await page.evaluate(() => {
			if (typeof window.__fwlivePrevPollMock !== 'undefined') {
				window.setFwlivePollMock(window.__fwlivePrevPollMock);
				delete window.__fwlivePrevPollMock;
			}
		});
	}
}

async function testPollBusyRecovery(browser) {
	const page = await browser.newPage();
	try {
		await waitForHarness(page);
		const rows = page.locator('#fwlive-table tbody tr');
		const rowIds = () => rows.evaluateAll(elements => elements.map(row => row._fwliveRowId));
		const initial = await rowIds();
		await page.evaluate(() => {
			// The private package returns this typed reply when both poll slots are held.
			window.setFwlivePollMock(() => ({ log: [], error: 'poll_busy' }));
			return window.fwliveView.requestPoll();
		});
		const error = page.locator('#fwlive-status.fwlive-status-error');
		await error.waitFor({ state: 'visible', timeout: 5000 });
		if (!/retrying/.test(await error.textContent()))
			throw new Error('poll_busy should tell the user that polling will retry');
		if (JSON.stringify(await rowIds()) !== JSON.stringify(initial))
			throw new Error('poll_busy should preserve the rendered rows');

		const recovered = {
			id: 90701,
			time: 1704067206000,
			msg: 'fw4: DROP IN=wan OUT= SRC=198.51.100.70 DST=192.0.2.2 PROTO=TCP DPT=443'
		};
		await page.evaluate(row => {
			window.setFwlivePollMock(() => ({ log: [row], adaptive: 1 }));
		}, recovered);
		// Let the harness timer make the next request through its registered callback.
		await rows.filter({ hasText: '198.51.100.70' }).waitFor({ state: 'visible', timeout: 15000 });
		await error.waitFor({ state: 'hidden', timeout: 5000 });
		console.log('OK: poll_busy leaves rows visible until the timer recovers');
	} finally {
		await page.close().catch(() => {});
	}
}

async function testAdaptiveSummaryAndWarnings(page) {
	try {
		await page.evaluate(async () => {
			const view = window.fwliveView;
			window.__fwliveWarningState = {
				loggingStatus: view.loggingStatus,
				firewallBackend: view.firewallBackend,
				lastRulesError: view.lastRulesError,
				lastPollError: view.lastPollError,
				lastPollErrorCode: view.lastPollErrorCode,
				hash: location.hash
			};
			const hash = new URLSearchParams(location.hash.slice(1));
			hash.delete('diag');
			history.replaceState(history.state, '', '#' + hash.toString());
			view.applyHash();
			window.__fwlivePrevPollMock = window.setFwlivePollMock(async function() {
				await new Promise((resolve) => setTimeout(resolve, 1600));
				return {
					log: [{
						id: 99,
						time: 1704067299000,
						msg: 'fw4: DROP IN=wan SRC=2001:db8::99 DST=2001:db8::100 PROTO=TCP'
					}],
					adaptive: 1,
					effective_limit: 25,
					messages_received: 1,
					truncated: 1,
					shed: { level: 'hot', limit: 25 },
					summary: {
						top_talkers: [{ value: '<img src=x onerror=alert(1)>', count: 1 }],
						top_drops: [{ value: '2001:db8::99', count: 1 }],
						top_rules: [{ value: '<summary-rule>', count: 1 }]
					}
				};
			});
			await window.fwliveView.fetchEntries();
		});
		await page.waitForFunction(() => {
			const view = window.fwliveView;
			const card = document.getElementById('fwlive-summary');
			return view && view.summaryMode && card && card.style.display === 'block';
		}, { timeout: 10000 });
		const banner = await page.locator('#fwlive-adaptive').textContent();
		const summary = await page.locator('#fwlive-summary-body').textContent();
		if (banner || await page.locator('#fwlive-adaptive').isVisible())
			throw new Error(`summary must hide adaptive diagnostics: ${banner}`);
		if (!String(summary).includes('<img src=x onerror=alert(1)>') ||
			!String(summary).includes('2001:db8::99'))
			throw new Error(`summary fixture missing expected text: ${summary}`);
		if (await page.locator('#fwlive-summary-body img').count())
			throw new Error('summary values must remain text nodes');

		await page.evaluate(() => {
			const hash = new URLSearchParams(location.hash.slice(1));
			hash.set('diag', '1');
			history.replaceState(history.state, '', '#' + hash.toString());
			window.fwliveView.applyHash();
			window.fwliveView.updateAdaptiveBanner();
		});
		if (await page.locator('#fwlive-adaptive').isVisible())
			throw new Error('Summary must hide the banner even with #diag=1');
		await page.evaluate(() => window.fwliveView.leaveSummaryMode());
		const diagnosticBanner = await page.locator('#fwlive-adaptive').textContent();
		if (!await page.locator('#fwlive-adaptive').isVisible() ||
			!/server limited fetch to 25/i.test(diagnosticBanner || ''))
			throw new Error(`#diag=1 must show row-mode diagnostics: ${diagnosticBanner}`);
		await page.evaluate(() => {
			const hash = new URLSearchParams(location.hash.slice(1));
			hash.delete('diag');
			history.replaceState(history.state, '', '#' + hash.toString());
			window.fwliveView.applyHash();
			window.fwliveView.updateAdaptiveBanner();
		});
		if (await page.locator('#fwlive-adaptive').isVisible())
			throw new Error('row mode must hide the banner without #diag=1');

		await page.evaluate(() => {
			const view = window.fwliveView;
			view.loggingStatus = Object.assign({}, view.loggingStatus, {
				warnings: ['legacy_iptables_detected']
			});
			view.firewallBackend = 'nft';
			view.lastRulesError = null;
			view.lastPollError = false;
			view.updateBackendUi();
			view.updateStatus();
		});
		const warnings = await page.locator('#fwlive-backend').textContent();
		const healthyStatus = await page.locator('#fwlive-status').textContent();
		if (/timeout/i.test(warnings || '') || !/legacy iptables table/i.test(warnings || ''))
			throw new Error(`warning rendering missing: ${warnings}`);
		if (/is incomplete/i.test(healthyStatus || ''))
			throw new Error(`healthy poll must not show an installation error: ${healthyStatus}`);

		await page.evaluate(() => {
			const view = window.fwliveView;
			view.lastPollError = true;
			view.lastPollErrorCode = 'jsonfilter_missing';
			view.updateBackendUi();
			view.updateStatus();
		});
		const installError = await page.locator('#fwlive-status').textContent();
		if (installError !== 'Installation is incomplete. Reinstall luci-app-fwlive.')
			throw new Error(`missing jsonfilter must show only the concise repair line: ${installError}`);
		const backendContext = await page.locator('#fwlive-backend').textContent();
		if (!/using fw4/i.test(backendContext || '') || /timeout/i.test(backendContext || ''))
			throw new Error(`missing jsonfilter must preserve backend context without a second diagnosis: ${backendContext}`);

		await page.evaluate(() => {
			const view = window.fwliveView;
			view.lastPollError = false;
			view.lastPollErrorCode = null;
			view.updateBackendUi();
			view.updateStatus();
		});
		const recoveredBackend = await page.locator('#fwlive-backend').textContent();
		const recoveredStatus = await page.locator('#fwlive-status').textContent();
		if (!/using fw4/i.test(recoveredBackend || '') || /timeout/i.test(recoveredBackend || ''))
			throw new Error(`installation recovery must restore the backend label: ${recoveredBackend}`);
		if (/Installation is incomplete/i.test(recoveredStatus || ''))
			throw new Error(`installation recovery must clear the installation error: ${recoveredStatus}`);

		await page.evaluate(() => {
			const view = window.fwliveView;
			view.lastPollError = true;
			view.lastPollErrorCode = 'filter_failed';
			view.loggingStatus.warnings = ['legacy_iptables_detected'];
			view.updateStatus();
		});
		const ordinaryPollError = await page.locator('#fwlive-status').textContent();
		if (!/could not read the firewall log/i.test(ordinaryPollError || ''))
			throw new Error(`typed poll errors must show the router-read message: ${ordinaryPollError}`);
		if (/Installation is incomplete/i.test(ordinaryPollError || ''))
			throw new Error(`a logging warning must not replace the typed poll diagnosis: ${ordinaryPollError}`);
		console.log('OK: adaptive summary, shedding, and warning rendering');
	} finally {
		await page.evaluate(() => {
			if (typeof window.__fwlivePrevPollMock !== 'undefined') {
				window.setFwlivePollMock(window.__fwlivePrevPollMock);
				delete window.__fwlivePrevPollMock;
			}
			const view = window.fwliveView;
			const state = window.__fwliveWarningState;
			if (state) {
				view.loggingStatus = state.loggingStatus;
				view.firewallBackend = state.firewallBackend;
				view.lastRulesError = state.lastRulesError;
				view.lastPollError = state.lastPollError;
				view.lastPollErrorCode = state.lastPollErrorCode;
				history.replaceState(history.state, '', state.hash || location.pathname);
				view.applyHash();
			}
			delete window.__fwliveWarningState;
			view.updateBackendUi();
			view.updateStatus();
			view.leaveSummaryMode();
		});
	}
}

async function testClearControl(browser) {
	const page = await browser.newPage();
	try {
		await waitForHarness(page);
		await page.locator('#fwlive-view-simple').click();
		await openDisplayDrawer(page);
		for (const id of ['fwlive-fetch-mode', 'fwlive-manual-lines']) {
			if (await page.locator('label[for="' + id + '"]').isVisible())
				throw new Error('Simple must hide ' + id);
		}
		await page.locator('#fwlive-view-detail').click();
		if (!await page.locator('label[for="fwlive-fetch-mode"]').isVisible())
			throw new Error('Detail must show Fetch budget');
		await page.evaluate(async () => {
			window.__clearLogs = [901, 902].map(id => ({ id, time: 1704067200000 + id,
				msg: 'fw4: DROP IN=wan SRC=203.0.113.1 DST=192.0.2.2 PROTO=TCP DPT=22' }));
			window.setFwlivePollMock(() => ({ log: window.__clearLogs, adaptive: 1 }));
			await window.fwliveView.fetchEntries();
			window.fwliveView.renderRows(true);
		});
		await page.locator('#fwlive-clear').click();
		await page.evaluate(async () => {
			await window.fwliveView.fetchEntries();
			window.fwliveView.renderRows(true);
		});
		if (await page.locator('#fwlive-table tbody tr').count())
			throw new Error('Clear must keep repeated kernel lines out of the real DOM');
		await page.evaluate(async () => {
			window.__clearLogs.push({ ...window.__clearLogs[0], id: 903, time: 1704068103000 });
			await window.fwliveView.fetchEntries();
			window.fwliveView.renderRows(true);
		});
		if (await page.locator('#fwlive-table tbody tr').count() !== 1)
			throw new Error('a new post-Clear event must appear in the real DOM');
		console.log('OK: Simple/Detail fetch controls and Clear DOM behavior');
	} finally {
		await page.close().catch(() => {});
	}
}

async function testClearInteriorPollPaint(browser) {
	const page = await browser.newPage();
	const limit = 25;
	const wallTime = 1704067200000;
	const msg = 'fw4: DROP IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP DPT=22';
	const initial = Array.from({ length: limit }, (_, i) => ({
		id: 101 + i, time: wallTime + i * 1000, msg
	}));
	const late = { id: 126, time: wallTime + 12500, msg };
	const poll = log => page.evaluate(entries => {
		window.setFwlivePollMock(() => ({ log: entries, adaptive: 1 }));
		return window.fwliveView.requestPoll();
	}, log);
	const waitForRows = ids => page.waitForFunction(expected => {
		const rows = Array.from(document.querySelectorAll('#fwlive-table tbody tr'));
		return rows.length === expected.length && rows.every((row, i) => row._fwliveRowId === expected[i]);
	}, ids, { timeout: 5000 });
	const idsByTime = entries => entries.slice().sort((a, b) => b.time - a.time).map(row => `log:${row.id}`);

	try {
		await page.addInitScript(rowLimit => localStorage.setItem('fwlive-row-limit', String(rowLimit)), limit);
		await waitForHarness(page);
		await page.locator('#fwlive-clear').click();
		await poll(initial);
		await waitForRows(idsByTime(initial));

		await poll([...initial, late]);
		const expected = idsByTime([...initial.slice(1), late]);
		try {
			await waitForRows(expected);
		} catch (err) {
			const observed = await page.evaluate(() => ({
				stored: window.fwliveView.entries.map(row => row.id),
				painted: Array.from(document.querySelectorAll('#fwlive-table tbody tr'), row => row._fwliveRowId)
			}));
			throw new Error(`Clear poll left stale painted rows at capacity: ${JSON.stringify(observed)}`, { cause: err });
		}
		console.log('OK: Clear repaints an interior arrival through normal polling at capacity');
	} finally {
		await page.close().catch(() => {});
	}
}

async function testReusedLogIdPaint(browser) {
	for (const afterClear of [false, true]) {
		for (const change of ['time', 'message', 'both']) {
			const page = await browser.newPage();
			const pageErrors = [];
			page.on('pageerror', error => pageErrors.push(error.message));
			try {
				await waitForHarness(page);
				const result = await page.evaluate(({ afterClear, change }) => {
					const view = window.fwliveView;
					const body = document.querySelector('#fwlive-table tbody');
					function apply(time, src) {
						view.applyPollReply({ rtt: 20, reply: { adaptive: 1, log: [{
							id: 7, time,
							msg: 'fw4: DROP IN=wan OUT= SRC=' + src + ' DST=192.0.2.2 PROTO=TCP DPT=22'
						}] } }, { resumeMerge: false, pausedAtStart: false, fetchLines: 200,
							beforeLength: view.entries.length });
						view.renderRows(false);
					}
					if (afterClear) {
						apply(1704067140000, '192.0.2.1');
						view.onClearEntriesClick();
					}
					apply(1704067200000, '203.0.113.1');
					const before = body.firstElementChild;
					const oldText = before.textContent;
					apply(1704067200000, '203.0.113.1');
					const unchanged = body.firstElementChild === before;
					apply(change === 'message' ? 1704067200000 : 1704067260000,
						change === 'time' ? '203.0.113.1' : '198.51.100.9');
					const painted = body.firstElementChild;
					return { afterClear, change, unchanged,
						replaced: painted !== before, textChanged: painted.textContent !== oldText,
						sourceUpdated: change === 'time' || painted.textContent.includes('198.51.100.9') };
				}, { afterClear, change });
				if (!result.unchanged || !result.replaced || !result.textChanged || !result.sourceUpdated)
					throw new Error('reused logd ID must repaint changed event text: ' + JSON.stringify(result));
				if (pageErrors.length) throw new Error('pageerror during reused-ID paint: ' + pageErrors.join('; '));
			} finally {
				await page.close().catch(() => {});
			}
		}
	}
	console.log('OK: reused logd IDs repaint changed event text before and after Clear');
}

async function testStorageFailure(page) {
	/* No-throw smoke: save* swallow storage denial; no visible fallback exists. */
	const completed = await page.evaluate(() => {
		const proto = Storage.prototype;
		const desc = Object.getOwnPropertyDescriptor(proto, 'setItem');
		Object.defineProperty(proto, 'setItem', {
			configurable: true,
			value: function() { throw new Error('storage denied'); }
		});
		try {
			const view = window.fwliveView;
			view.saveViewMode();
			view.saveShowHostnames();
			view.saveRowTint();
			return true;
		} finally {
			Object.defineProperty(proto, 'setItem', desc);
		}
	});
	if (completed !== true)
		throw new Error('storage failure no-throw smoke: page.evaluate did not complete');
	await requireSegmentButtons(page);
	console.log('OK: storage failure no-throw smoke (best-effort; no visible fallback asserted)');
}

async function testResolverError(page) {
	try {
		const state = await page.evaluate(async () => {
			const view = window.fwliveView;
			view.showHostnames = true;
			view.hostnameCache.clear();
			view.hostnameFailed.clear();
			view.resolveLoadShed = false;
			view.resolveShedUntil = 0;
			view.resolveErrorUntil = 0;
			let reply = { names: {}, error: 'jshn_lib_missing' };
			let resolveCalls = 0;
			window.__fwlivePrevResolveMock = window.setFwliveResolveMock(function() {
				resolveCalls++;
				return reply;
			});
			await view.resolveHostnamesForEntries([
				{ src: '2001:db8::1', dst: '2001:db8::2' }
			]);
			if (view.hostnameFailed.size !== 0)
				throw new Error('jshn_lib_missing must not enter the negative hostname cache');
			if (resolveCalls !== 1)
				throw new Error('string error reply must invoke resolve once, got ' + resolveCalls);
			/* Error replies arm resolveErrorUntil; clear it so the numeric case runs. */
			view.resolveErrorUntil = 0;
			reply = 5;
			await view.resolveHostnamesForEntries([
				{ src: '2001:db8::1', dst: '2001:db8::2' }
			]);
			if (resolveCalls !== 2)
				throw new Error('numeric resolver-error reply must invoke resolve RPC, got ' + resolveCalls);
			if (view.hostnameFailed.size !== 0)
				throw new Error('numeric resolver error must not enter the negative hostname cache');
			const errorUntil = view.resolveErrorUntil;
			if (!(errorUntil > view.nowMs()))
				throw new Error('numeric malformed reply must arm resolveErrorUntil');
			/* Mutation guard: treating a numeric reply as a names map would cache failures. */
			const orig = view.resolveNamesFromReply;
			view.resolveNamesFromReply = function(res) {
				if (typeof res === 'number') return { '2001:db8::1': 'poison.example' };
				return orig.call(this, res);
			};
			view.resolveErrorUntil = 0;
			reply = 7;
			await view.resolveHostnamesForEntries([
				{ src: '2001:db8::1', dst: '2001:db8::2' }
			]);
			view.resolveNamesFromReply = orig;
			if (resolveCalls !== 3)
				throw new Error('mutation guard must invoke resolve RPC, got ' + resolveCalls);
			if (view.hostnameFailed.size === 0)
				throw new Error('mutation guard: numeric reply must not be treated as a names map');
			view.hostnameFailed.clear();
			return {
				failed: view.hostnameFailed.size,
				shed: view.resolveLoadShed,
				inFlight: view.resolveInFlight,
				resolveCalls
			};
		});
		if (state.failed !== 0 || state.shed || state.inFlight || state.resolveCalls !== 3)
			throw new Error(`resolver error hostname state: ${JSON.stringify(state)}`);
		console.log('OK: string and numeric resolver-error reply paths');
	} finally {
		await page.evaluate(() => {
			if (typeof window.__fwlivePrevResolveMock !== 'undefined') {
				window.setFwliveResolveMock(window.__fwlivePrevResolveMock);
				delete window.__fwlivePrevResolveMock;
			}
		});
	}
}

async function testRulesTruncatedDegraded(page) {
	/* Tier-2 Gap 1 (#274): a truncated rules reply degrades the backend span
	 * while the counter and paused class still render (~256-rules shape). */
	const pauseBtn = await requireControl(page, '#fwlive-pause');
	await pauseBtn.click();
	await page.waitForFunction(() => {
		const map = document.querySelector('.fwlive-map');
		return map && map.classList.contains('fwlive-watch-paused');
	}, { timeout: 10000 });
	try {
		await page.evaluate(async () => {
			window.__fwlivePrevRulesMock = window.setFwliveRulesMock(function() {
				return { backend: 'nft', rules: {}, truncated: true, error: 'mktemp_failed' };
			});
			await window.fwliveView.loadRulesMap();
			window.fwliveView.updateStatus();
		});
		await page.waitForFunction(() => {
			const el = document.getElementById('fwlive-backend');
			return el && /Some rule names may be missing/i.test(el.textContent || '');
		}, { timeout: 10000 });
		const status = await page.locator('#fwlive-status').textContent();
		if (!/matching/i.test(status || ''))
			throw new Error('counter must still render under map truncation, got: ' + status);
		const paused = await page.evaluate(() => {
			const map = document.querySelector('.fwlive-map');
			return !!(map && map.classList.contains('fwlive-watch-paused'));
		});
		if (!paused)
			throw new Error('paused class must survive map truncation');
		const details = page.locator('#fwlive-rules-details');
		const summary = details.locator('summary');
		if (await details.getAttribute('open') !== null)
			throw new Error('rule-name diagnostics must start collapsed');
		await summary.focus();
		await page.keyboard.press('Enter');
		await page.waitForFunction(() => document.getElementById('fwlive-rules-details').open);
		const diagnosis = await page.locator('#fwlive-rules-details-body').innerText();
		if (!diagnosis.includes('truncated=true') || !diagnosis.includes('mktemp_failed'))
			throw new Error('expanded diagnostics must expose both conditions: ' + diagnosis);
		await page.evaluate(() => window.fwliveView.updateBackendUi());
		if (await details.getAttribute('open') === null)
			throw new Error('routine updates must preserve an opened disclosure');
		await summary.click();
		await page.waitForFunction(() => !document.getElementById('fwlive-rules-details').open);
		await page.evaluate(async () => {
			window.setFwliveRulesMock(() => ({
				backend: 'nft', rules: {}, truncated: false, error: '<svg/onload=PWNED>'
			}));
			await window.fwliveView.loadRulesMap();
		});
		const textOnly = await page.locator('#fwlive-rules-details-body').evaluate(body =>
			body.childNodes.length === 1 && body.firstChild.nodeType === Node.TEXT_NODE &&
			body.textContent.includes('<svg/onload=PWNED>') && !body.querySelector('svg')
		);
		if (!textOnly) throw new Error('unknown diagnostic codes must render as literal text nodes');
		console.log('OK: combined rule-name diagnostics, keyboard disclosure, text nodes and counter/paused (#1038 #274)');
	} finally {
		await page.evaluate(async () => {
			if (typeof window.__fwlivePrevRulesMock !== 'undefined') {
				window.setFwliveRulesMock(window.__fwlivePrevRulesMock);
				delete window.__fwlivePrevRulesMock;
			}
			await window.fwliveView.loadRulesMap();
			window.fwliveView.updateStatus();
		});
		await pauseBtn.click();
		await page.waitForFunction(() => {
			const map = document.querySelector('.fwlive-map');
			return map && !map.classList.contains('fwlive-watch-paused');
		}, { timeout: 10000 });
	}
}

async function testReadOnlyLogging(browser) {
	const page = await browser.newPage();
	try {
		await page.addInitScript(() => { window.L = { hasViewPermission: () => false }; });
		await waitForHarness(page);
		const controls = page.locator('[data-fwlive-logging-action="enable"], [data-fwlive-logging-action="disable"], #fwlive-consent');
		const cases = [
			[false, [], /WAN logging is set to off/],
			[true, [], /WAN logging on/],
			[false, ['wan_disable_unconfirmed'], /reload is unconfirmed/],
			[true, ['wan_legacy_recovery'], /legacy WAN backup/],
			[false, ['wan_backup_review'], /WAN backup no longer matches/]
		];
		for (const permission of [false, null, 'missing']) {
			for (const [wanLog, blockers, expected] of cases) {
				await page.evaluate(async ({ permission, wanLog, blockers }) => {
					window.L = permission === 'missing' ? {} : { hasViewPermission: () => permission };
					const view = window.fwliveView;
					view.entries = [];
					view.loggingStatus = {
						...view.loggingStatus, wan_log: wanLog, blockers
					};
					view.updateLoggingToolbarUi();
					view.renderRows(true);
					await view.handleEnableLogging();
					await view.handleDisableLogging();
				}, { permission, wanLog, blockers });
				assert.equal(await controls.count(), 0);
				assert.equal(await page.evaluate(() => window.fwliveWriteCalls), 0);
				const text = await page.locator('#fwlive-logging-bar').innerText();
				assert.match(text, expected);
			}
		}
	} finally {
		await page.close();
	}
}

async function testConsentEnableMovesFocus(browser) {
	const page = await browser.newPage();
	const pageErrors = [];
	page.on('pageerror', (e) => pageErrors.push(e.message));
	try {
		await waitForHarness(page);
		await page.evaluate(() => {
			const view = window.fwliveView;
			view.entries = [];
			view.renderRows(true);
		});
		const enable = page.locator('#fwlive-consent [data-fwlive-logging-action="enable"]');
		await enable.waitFor({ state: 'visible', timeout: 10000 });
		await enable.focus();
		await page.evaluate(() => {
			const live = document.querySelector('#fwlive-logging-bar [role="status"]');
			if (!live) throw new Error('logging bar has no status region before toggle');
			live.dataset.fwliveLiveMark = 'kept';
		});
		await enable.click();
		await page.waitForFunction(() => {
			const el = document.activeElement;
			const bar = document.getElementById('fwlive-logging-bar');
			return !!(
				el &&
				bar &&
				bar.contains(el) &&
				el.getAttribute('data-fwlive-logging-action') === 'disable'
			);
		}, { timeout: 10000 });
		const live = await page.evaluate(() => {
			const node = document.querySelector('#fwlive-logging-bar [role="status"]');
			const empty = document.getElementById('fwlive-empty');
			if (!node) return null;
			return {
				role: node.getAttribute('role'),
				text: node.textContent || '',
				inEmpty: !!(empty && empty.contains(node)),
				marked: node.dataset.fwliveLiveMark || ''
			};
		});
		if (!live || live.role !== 'status')
			throw new Error('status live region missing after consent Enable');
		if (live.inEmpty)
			throw new Error('status live region sits inside the cleared empty subtree');
		if (live.marked !== 'kept')
			throw new Error('status live region was replaced instead of reused');
		if (!/WAN drop\/reject logging is on/.test(live.text))
			throw new Error('status region did not announce enable: ' + live.text);
		if (pageErrors.length)
			throw new Error('pageerror during consent focus: ' + pageErrors.join('; '));
		console.log('OK: consent Enable moves focus to toolbar Disable and keeps the status region');
	} finally {
		await page.close().catch(() => {});
	}
}

async function testLoggingRefresh(browser) {
	const page = await browser.newPage();
	try {
		await waitForHarness(page);
		const bar = page.locator('#fwlive-logging-bar');
		const control = bar.locator('button[data-fwlive-logging-action]');
		const live = bar.locator('[role="status"]');
		await page.evaluate(() => {
			const original = window.setFwliveLoggingStatusMock(() => {
				if (window.failLoggingRead) throw new Error('status unavailable');
				const status = original();
				if (window.oppositeStatus) status.wan_log = !status.wan_log;
				return status;
			});
		});
		for (const action of ['enable', 'disable']) {
			await page.evaluate(() => {
				/* Simulate a browser that did not retain the earlier dismissal. */
				localStorage.removeItem('fwlive-logging-consent-v1');
				window.failLoggingRead = true;
			});
			assert.equal(await control.getAttribute('data-fwlive-logging-action'), action);
			await control.click();
			await bar.locator('[data-fwlive-logging-action="refresh"]').waitFor();
			assert.ok(await control.evaluate(el => el === document.activeElement));
			assert.doesNotMatch(await live.textContent(), /logging is (on|off)/);
			assert.equal(await page.locator('#fwlive-consent button').count(), 0);
			await control.click();
			assert.equal(await control.getAttribute('data-fwlive-logging-action'), 'refresh');
			await page.evaluate(() => { window.failLoggingRead = false; });
			await control.click();
			const next = action === 'enable' ? 'disable' : 'enable';
			await bar.locator('[data-fwlive-logging-action="' + next + '"]').waitFor();
			assert.ok(await control.evaluate(el => el === document.activeElement));
			assert.equal(await live.textContent(), '');
			if (next === 'enable') {
				const consent = page.locator('#fwlive-consent [data-fwlive-logging-action="enable"]');
				assert.equal(await consent.count(), 1);
				assert.equal(await consent.getAttribute('aria-disabled'), null);
				assert.equal(await consent.textContent(), 'Enable logging');
			}
		}
		for (const action of ['enable', 'disable']) {
			await page.evaluate(() => { window.oppositeStatus = true; });
			await control.click();
			assert.equal(await control.getAttribute('data-fwlive-logging-action'), action);
			assert.match(await live.textContent(), /latest WAN logging status/i);
			assert.doesNotMatch(await live.textContent(), /logging is (on|off)/);
			await page.evaluate(async () => {
				window.oppositeStatus = false;
				await window.fwliveView.loadLoggingStatus();
			});
		}
		console.log('OK: WAN read-only refresh, keyboard focus and superseded success');
	} finally {
		await page.close();
	}
}

async function runSmoke(browser) {
	const pageErrors = [];
	const page = await browser.newPage();
	page.on('pageerror', (e) => {
		pageErrors.push(e.message);
		console.error('pageerror:', e.message);
	});

	try {
		await waitForHarness(page);
		await testReadOnlyLogging(browser);
		await testConsentEnableMovesFocus(browser);
		await testLoggingRefresh(browser);
		await testProtocolContrast(browser);
		await testInitialRender(page);
		await testPackedModulePrologues(browser);
		await testFilterControlAccessibleNames(page);
		await testLocalizedFilterControlAccessibleNames(page);
		await testChipAccessibleNamesUpdateOnLocaleChange(page);
		await testChipStripFocusAcrossPaints(page);
		await testPauseResume(page);
		await testDisplayDrawer(page);
		await testResponsiveView(browser);
		const accessibilityPage = await browser.newPage({ hasTouch: true });
		try {
			await waitForHarness(accessibilityPage);
			// Supply LuCI Bootstrap colors absent from the bare DOM harness.
			await accessibilityPage.addStyleTag({ content: `
				.fwlive-map {
					--text-color-high: #404040;
					--primary-color-high: #1976d2;
					--text-color-medium: #808080;
					--background-color-low: #f5f5f5;
				}
			` });
			await testAccessibility(accessibilityPage);
		} finally {
			await accessibilityPage.close();
		}
		const preferencesPage = await browser.newPage();
		try {
			await waitForHarness(preferencesPage);
			await testFilterAndReload(preferencesPage);
		} finally {
			await preferencesPage.close();
		}
		await testProtoCustomWins(page);
		await testChipInvert(page);
		await testSegmentToggles(browser);
		await testFixtureRowsAndTextSafety(page);
		await testHostnamesToggle(page);
		await testHostnameFilterLinkFocus(page);
		await testPollErrorBanner(page);
		await testPollBusyRecovery(browser);
		await testAdaptiveSummaryAndWarnings(page);
		await testClearControl(browser);
		await testClearInteriorPollPaint(browser);
		await testReusedLogIdPaint(browser);
		await testStorageFailure(page);
		await testResolverError(page);
		await testRulesTruncatedDegraded(page);
		await testSimpleActionLayout(page);
		await testSimpleFlowColumnLayout(page);
		await testSimpleExpansionKeyboard(page);
		await testPausedExpansionKeepsSnapshot(browser);
		await testChipCallbacksAfterDisposal(page);

		if (pageErrors.length)
			throw new Error('pageerror(s) during smoke: ' + pageErrors.join('; '));

		console.log('fwlive view smoke OK (mocked harness)');
	} finally {
		await page.close().catch(() => {});
	}
}

function spawnHarnessServer() {
	return spawn(process.execPath, ['scripts/serve-view-harness.mjs'], {
		cwd: ROOT,
		env: {
			...process.env,
			FWLIVE_HARNESS_PORT: String(PORT),
			FWLIVE_HARNESS_HOST: '127.0.0.1'
		},
		stdio: ['ignore', 'pipe', 'pipe']
	});
}

function waitForServerReady(child) {
	return new Promise((resolve, reject) => {
		let settled = false;
		const timer = setTimeout(() => {
			if (!settled) {
				settled = true;
				reject(new Error('harness server start timeout'));
			}
		}, 15000);
		child.stdout.on('data', (chunk) => {
			if (/fwlive view harness/.test(String(chunk)) && !settled) {
				settled = true;
				clearTimeout(timer);
				resolve();
			}
		});
		child.stderr.on('data', (chunk) => {
			process.stderr.write(chunk);
		});
		child.on('error', (err) => {
			if (!settled) {
				settled = true;
				clearTimeout(timer);
				reject(err);
			}
		});
		child.on('exit', (code) => {
			if (!settled) {
				settled = true;
				clearTimeout(timer);
				reject(new Error('harness server exited early: ' + code));
			}
		});
	});
}

function stopChild(child) {
	if (!child || child.killed || child.exitCode != null)
		return Promise.resolve();
	return new Promise((resolve) => {
		const t = setTimeout(() => {
			try { child.kill('SIGKILL'); } catch (e) { /* ignore */ }
			resolve();
		}, 3000);
		child.once('exit', () => {
			clearTimeout(t);
			resolve();
		});
		try { child.kill('SIGTERM'); } catch (e) { clearTimeout(t); resolve(); }
	});
}

async function mainWithServer() {
	const child = spawnHarnessServer();
	let browser;
	try {
		await waitForServerReady(child);
		browser = await chromium.launch({ headless: true });
		await runSmoke(browser);
	} finally {
		if (browser)
			await browser.close().catch(() => {});
		await stopChild(child);
	}
}

async function mainDirect() {
	let browser;
	try {
		browser = await chromium.launch({ headless: true });
		await runSmoke(browser);
	} finally {
		if (browser)
			await browser.close().catch(() => {});
	}
}

/* --no-server or FWLIVE_HARNESS_URL: use an already-running harness (no local spawn). */
const direct = process.argv.includes('--no-server') || !!EXTERNAL_URL;
(direct ? mainDirect() : mainWithServer()).catch((e) => {
	console.error(e);
	process.exit(1);
});
