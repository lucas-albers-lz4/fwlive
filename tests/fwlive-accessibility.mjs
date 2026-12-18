/* Run with npm run test:a11y against a populated QEMU lab, or through test:view. */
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

export async function testAccessibility(page) {
	await page.addScriptTag({ content: axe.source });
	await page.locator('#fwlive-view-simple').click();
	await page.locator('#fwlive-table tbody tr').first().waitFor();
	for (const width of [390, 1366]) {
		await page.setViewportSize({ width, height: 900 });
		await checkView(page, 'Simple ' + width);
	}
	await page.locator('#fwlive-pause').click();
	await page.locator('.fwlive-watch-paused').waitFor();
	await checkView(page, 'Paused');
	await page.locator('#fwlive-q').fill('no-match-fwlive-axe');
	await page.locator('#fwlive-no-matches').waitFor();
	await checkView(page, 'No matches');
	await page.locator('#fwlive-clear-filters').click();
	await page.locator('#fwlive-table tbody tr').first().waitFor();
	await page.locator('#fwlive-pause').click();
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
	await withLabPage(testAccessibility);
