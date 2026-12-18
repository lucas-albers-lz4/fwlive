/* Run with npm run test:a11y against a populated QEMU lab, or through test:view. */
import assert from 'node:assert/strict';
import axe from 'axe-core';
import { isDirectRun, openDisplayDrawer, withLabPage } from './lib/playwright-lab.mjs';

async function checkView(page, state) {
	const { violations, incomplete } = await page.evaluate(async () => {
		const results = await window.axe.run('.fwlive-map');
		const describe = rule => {
			const targets = rule.nodes.slice(0, 4).map(node => node.target.join(' '));
			return rule.id + ' (' + rule.nodes.length + ') ' + targets.join(', ');
		};
		return {
			violations: results.violations.map(describe),
			incomplete: results.incomplete.map(rule => rule.id + ' (' + rule.nodes.length + ')')
		};
	});
	if (incomplete.length)
		console.warn('axe needs manual review at ' + state + ': ' + incomplete.join('; '));
	if (violations.length)
		throw new Error('axe violations at ' + state + ': ' + violations.join('; '));
}

async function togglePause(page, key, paused) {
	const { nextAction, status } = await page.evaluate(isPaused => ({
		nextAction: String(window._(isPaused ? 'Resume' : 'Pause')),
		status: String(window._(isPaused ? 'Paused' : 'Watching'))
	}), paused);
	const control = page.locator('#fwlive-pause');
	await control.press(key);
	assert.equal(await page.locator('.fwlive-watch-paused').isVisible(), paused);
	assert.equal(await page.locator('#fwlive-watch-label').textContent(), status);
	assert.equal(await page.getByRole('button', { name: nextAction, exact: true }).getAttribute('id'), 'fwlive-pause');
	assert.ok(await control.evaluate(el => el === document.activeElement), 'pause control lost focus');
}

async function inspectByTouch(page) {
	const protocols = page.locator('#fwlive-table tbody .fwlive-proto a');
	const original = await protocols.allTextContents();
	const protocol = original[0];
	assert.ok(protocol, 'the lab needs an event with a protocol');
	const expand = page.locator('.fwlive-row-expand').first();
	await expand.tap();
	const message = page.locator('.fwlive-msg-expand-body');
	await message.waitFor();
	assert.ok((await message.textContent()).trim());
	assert.equal(await expand.getAttribute('aria-expanded'), 'true');
	assert.ok(await page.evaluate(() => {
		const scroll = document.getElementById('fwlive-scroll');
		return document.documentElement.scrollWidth <= 390 && scroll.scrollWidth <= scroll.clientWidth;
	}), 'expanded event should fit the phone viewport');
	await checkView(page, 'Expanded phone event');
	await expand.tap();
	await message.waitFor({ state: 'hidden' });
	assert.equal(await expand.getAttribute('aria-expanded'), 'false');
	assert.ok(await expand.evaluate(el => el === document.activeElement), 'collapse lost focus');

	await protocols.first().tap();
	const remove = page.locator('.fwlive-chip-remove[data-fwlive-chip-field="proto"]');
	await remove.waitFor();
	assert.ok((await page.locator('.fwlive-chip-label').textContent()).includes(protocol));
	assert.deepEqual(await protocols.allTextContents(), original.filter(value => value === protocol));
	await checkView(page, 'Phone protocol filter');
	await remove.tap();
	await remove.waitFor({ state: 'hidden' });
	assert.deepEqual(await protocols.allTextContents(), original);
	assert.equal(await page.evaluate(() => document.activeElement.id), 'fwlive-proto');
}

export async function testAccessibility(page) {
	await page.addScriptTag({ content: axe.source });
	await page.locator('#fwlive-view-simple').click();
	await page.locator('#fwlive-table tbody tr').first().waitFor();
	for (const width of [1366, 390]) {
		await page.setViewportSize({ width, height: 900 });
		await checkView(page, 'Simple ' + width);
	}
	// Keep the same visible events while comparing filtered and restored rows.
	await togglePause(page, 'Space', true);
	await checkView(page, 'Paused');
	await inspectByTouch(page);
	await page.locator('#fwlive-q').fill('no-match-fwlive-axe');
	await page.locator('#fwlive-no-matches').waitFor();
	await checkView(page, 'No matches');
	await page.locator('#fwlive-clear-filters').click();
	await page.locator('#fwlive-table tbody tr').first().waitFor();
	await togglePause(page, 'Enter', false);
	await page.locator('#fwlive-help-toggle').click();
	await page.locator('#fwlive-help summary').click();
	await openDisplayDrawer(page);
	await page.locator('#fwlive-view-detail').click();
	await page.locator('#fwlive-src').waitFor();
	for (const width of [1366, 390]) {
		await page.setViewportSize({ width, height: 900 });
		await checkView(page, 'Detail with Help and filters ' + width);
	}
	console.log('OK: axe-core accessibility checks on phone and desktop');
}

if (isDirectRun(import.meta.url))
	await withLabPage(testAccessibility, { hasTouch: true });
