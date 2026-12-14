// SPDX-License-Identifier: Apache-2.0
// Test-only browser bridge. Leave non-Rules RPCs in the stock test harness.
async function rulesRpcBridge(baseclass, mockRpc) {
	const source = await fetch('/captured/rpc.js').then((reply) => {
		if (!reply.ok) throw new Error('Could not load the captured LuCI decoder');
		return reply.text();
	});
	const luci = {
		env: {},
		url: () => '/ubus-replay',
		isObject: (value) => Object.prototype.toString.call(value) === '[object Object]',
		raise: (name, message) => { throw new Error(`${name}: ${message}`); }
	};
	const request = {
		post: async (url, body) => {
			const reply = await fetch(url, {
				method: 'POST',
				headers: { 'Content-Type': 'application/json' },
				body: JSON.stringify(body)
			});
			const value = await reply.json();
			return { ok: reply.ok, status: reply.status, statusText: reply.statusText, json: () => value };
		}
	};
	const stockRpc = new Function('baseclass', 'request', 'L', '_', source)(baseclass, request, luci, window._);
	return {
		declare(options) {
			if (options.object === 'fwlive' && options.method === 'rules') {
				if (options.reject !== true) throw new Error('The staged Rules declaration lacks reject:true');
				return stockRpc.declare(options);
			}
			return mockRpc.declare(options);
		}
	};
}
