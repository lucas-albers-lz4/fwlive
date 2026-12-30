#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Exercise only the prerequisites of test:fast and test:frontend.
import { spawnSync } from 'node:child_process';
import { accessSync, constants } from 'node:fs';
import { fileURLToPath } from 'node:url';

function check(ok, description, remedy) {
	console.log((ok ? 'OK   ' : 'FAIL ') + description + (ok ? '' : ' — ' + remedy));
	if (!ok) process.exitCode = 1;
}

const [major, minor] = process.versions.node.split('.').map(Number);
check(process.platform === 'linux' && process.arch === 'x64', 'development host', 'use Linux x86_64');
check(major > 22 || (major === 22 && minor >= 9), process.version, 'install Node.js 22.9 or later');
for (const [program, args] of [['sh', ['-c', 'exit 0']], ['awk', ['BEGIN { exit 0 }']]]) {
	check(spawnSync(program, args).status === 0, program, 'install ' + program + ' and check PATH');
}

for (const name of ['eslint', 'stylelint', 'prettier']) {
	const path = fileURLToPath(new URL('../node_modules/.bin/' + name, import.meta.url));
	try {
		accessSync(path, constants.X_OK);
		check(true, name);
	} catch {
		check(false, name, 'run npm ci');
	}
}

let playwright;
try {
	playwright = await import('playwright');
} catch (error) {
	check(false, 'Playwright', 'run npm ci (' + error.message.split('\n')[0] + ')');
}
if (playwright) {
	try {
		const browser = await playwright.chromium.launch({ headless: true });
		await browser.close();
		check(true, 'headless Chromium');
	} catch (error) {
		check(false, 'headless Chromium', 'run npx playwright install chromium and check its Linux dependencies');
		console.error(error.message.split('\n')[0]);
	}
}
