// SPDX-License-Identifier: Apache-2.0
// Run against disposable OpenWrt guests with the roles in docs/developer/build-and-test.md.
import assert from 'node:assert/strict';
import { chromium } from 'playwright';

const [role] = process.argv.slice(2);
assert.ok(['app', 'reader', 'writer'].includes(role), 'choose app, reader or writer');
const { FWLIVE_URL, FWLIVE_TEST_USER, FWLIVE_TEST_PASSWORD } = process.env;
assert.ok(FWLIVE_URL && FWLIVE_TEST_USER && FWLIVE_TEST_PASSWORD, 'supply the guest URL and test login');
const url = new URL('/cgi-bin/luci/admin/status/fwlive', FWLIVE_URL);
assert.equal(url.hostname, '127.0.0.1', 'use the loopback QEMU port');
const browser = await chromium.launch();
try {
	const page = await browser.newPage();
	page.setDefaultTimeout(15000);
	const expired = [];
	page.on('pageerror', error => {
		if (/session.*expired/i.test(error.message)) expired.push(error.message);
	});
	await page.goto(url.href);
	await page.locator('[name=luci_username]').fill(FWLIVE_TEST_USER);
	await page.locator('[name=luci_password]').fill(FWLIVE_TEST_PASSWORD);
	await page.locator('button, input[type=submit]').first().click();
	await page.locator('.fwlive-map').waitFor();
	await page.locator('#fwlive-logging-bar').getByText(/WAN logging is set to off|Enable logging/).first().waitFor();
	if (role === 'app') {
		await page.getByText(/Live polling requires permission to read the system log/).first().waitFor();
		assert.equal(await page.locator('#fwlive-table tbody tr').count(), 0);
	} else {
		await page.locator('#fwlive-table').getByText(/192\.0\.2\.10/).first().waitFor();
	}
	const writes = page.locator('[data-fwlive-logging-action="enable"], [data-fwlive-logging-action="disable"]');
	if (role === 'writer') {
		await page.locator('#fwlive-logging-bar [data-fwlive-logging-action="enable"]').waitFor();
	} else {
		assert.equal(await writes.count(), 0);
		assert.equal(await page.locator('#fwlive-consent').count(), 0);
	}
	assert.deepEqual(expired, []);
	assert.equal(await page.locator('.modal:visible').filter({ hasText: /session expired/i }).count(), 0);
	console.log('PASS', role, 'Chromium', browser.version());
} finally {
	await browser.close();
}
