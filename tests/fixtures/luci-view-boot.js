/**
 * Mocked LuCI harness boot for view/status/fwlive.js (Tier 2 / #240 Wave B2).
 * Honors rpc.declare `expect` unwrap like LuCI (#249 / #243).
 */
(function() {
	'use strict';

	const RES = '/openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources';
	const baseclass = { extend: function(desc) { return desc; } };

	function gettext(s) {
		const msgid = String(s);
		const translations = window.fwliveTestTranslations || {};
		const text = Object.prototype.hasOwnProperty.call(translations, msgid)
			? translations[msgid]
			: msgid;
		const out = Object(String(text));
		out.format = function() {
			let i = 0;
			const args = arguments;
			return String(out).replace(/%s|%d/g, function() {
				return String(args[i++]);
			});
		};
		return out;
	}

	if (typeof String.prototype.format !== 'function') {
		String.prototype.format = function() {
			let i = 0;
			const args = arguments;
			return String(this).replace(/%s|%d/g, function() {
				return String(args[i++]);
			});
		};
	}

	window._ = gettext;

	const CANNED_LOGS = [
		{ id: 1, time: 1704067200000, msg: 'fw4: ACCEPT IN=wan OUT= SRC=192.0.2.1 DST=192.0.2.2 PROTO=TCP SPT=1234 DPT=443' },
		{ id: 2, time: 1704067201000, msg: 'iptables: DROP IN=wan OUT= SRC=203.0.113.5 DST=192.168.1.1 PROTO=TCP DPT=22' },
		{ id: 3, time: 1704067202000, msg: 'fw4: ACCEPT IN=wan OUT= SRC=192.0.2.3 DST=192.0.2.4 PROTO=UDP SPT=53 DPT=53' },
		{ id: 4, time: 1704067203000, msg: 'fw4: DROP IN=wan OUT= SRC=2001:db8::1 DST=2001:db8::2 PROTO=TCP SPT=443 DPT=8443' },
		{ id: 5, time: 1704067204000, msg: 'fw4: ACCEPT IN=wan OUT=br-lan SRC=198.51.100.9 DST=192.0.2.9 PROTO=TCP MSG=<img src=x onerror=alert(1)> ANSI \u001b[31mDROP\u001b[0m' },
		{ id: 6, time: 1704067205000, msg: 'fw4: DROP IN=wan OUT= SRC=198.51.100.10 DST=192.0.2.10 PROTO=TCP ' + 'x'.repeat(320) }
	];

	const NAME_MAP = {
		'192.0.2.1': 'src-host',
		'192.0.2.2': 'dst-host',
		'203.0.113.5': 'attacker',
		'192.168.1.1': 'router',
		'192.0.2.3': 'udp-src',
		'192.0.2.4': 'udp-dst',
		'2001:db8::1': 'ipv6-src',
		'2001:db8::2': 'ipv6-dst'
	};

	window.fwliveResolveCalls = [];

	const rpcMocks = {
		'fwlive.poll': function() {
			return {
				log: CANNED_LOGS.slice(),
				adaptive: 1,
				messages_received: CANNED_LOGS.length,
				effective_limit: 100,
				truncated: false
			};
		},
		'fwlive.rules': function() {
			return {
				backend: 'nft',
				rules: { 'wan-lan': 'Allow LAN', 'block-wan': '!fw4: Block WAN' },
				truncated: false
			};
		},
		'fwlive.resolve': function(opts) {
			const addrs = (opts && opts.addresses) || [];
			window.fwliveResolveCalls.push(addrs.slice());
			const names = {};
			for (let i = 0; i < addrs.length; i++) {
				const ip = addrs[i];
				if (NAME_MAP[ip])
					names[ip] = NAME_MAP[ip];
			}
			return { names: names };
		},
		'fwlive.logging_status': function() {
			return {
				wan_zone: 'wan',
				wan_zone_candidates: ['wan'],
				wan_log: !!window.fwliveMockWanLog,
				wan_log_limit: 10,
				nf_log_ipv4: true,
				nf_log_ipv6: true,
				ready: true,
				weak_device: false,
				blockers: [],
				warnings: []
			};
		},
		'fwlive.enable_wan_logging': function() {
			window.fwliveWriteCalls++;
			window.fwliveMockWanLog = true;
			return { ok: true, changed: true, wan_zone: 'wan', wan_zone_candidates: ['wan'] };
		},
		'fwlive.disable_wan_logging': function() {
			window.fwliveWriteCalls++;
			window.fwliveMockWanLog = false;
			return { ok: true, changed: true, wan_zone: 'wan', wan_zone_candidates: ['wan'] };
		}
	};

	window.setFwliveLoggingStatusMock = function(fn) {
		const prev = rpcMocks['fwlive.logging_status'];
		rpcMocks['fwlive.logging_status'] = fn;
		return prev;
	};

	window.setFwlivePollMock = function(fn) {
		const prev = rpcMocks['fwlive.poll'];
		rpcMocks['fwlive.poll'] = fn;
		return prev;
	};

	window.setFwliveRulesMock = function(fn) {
		const prev = rpcMocks['fwlive.rules'];
		rpcMocks['fwlive.rules'] = fn;
		return prev;
	};

	window.setFwliveResolveMock = function(fn) {
		const prev = rpcMocks['fwlive.resolve'];
		rpcMocks['fwlive.resolve'] = fn;
		return prev;
	};

	const poll = {
		_entries: [],
		_timer: null,
		add: function(fn, intervalSec) {
			this._entries.push({ fn: fn, intervalSec: intervalSec || 1 });
			if (this._timer)
				return;
			/* Slow tick so smoke stays deterministic; exercises poll.add wiring. */
			this._timer = setInterval(function() {
				for (let i = 0; i < poll._entries.length; i++) {
					const entry = poll._entries[i];
					if (typeof entry.fn === 'function')
						entry.fn();
				}
			}, 5000);
		},
		remove: function(fn) {
			this._entries = this._entries.filter(function(e) { return e.fn !== fn; });
			if (!this._entries.length && this._timer) {
				clearInterval(this._timer);
				this._timer = null;
			}
		}
	};
	if (!('L' in window)) window.L = { hasViewPermission: () => true };
	window.fwliveWriteCalls = 0;
	const view = { extend: function(desc) { return desc; } };
	/* Match rpc.declare's named wire parameters before invoking service mocks. */
	function rpcWireArguments(cfg, args) {
		const params = {};
		let offset = 0;
		if (Array.isArray(cfg.params)) {
			for (offset = 0; offset < cfg.params.length; offset++)
				params[cfg.params[offset]] = args[offset];
		} else if (cfg.params && typeof cfg.params === 'object') {
			const argObj = args[0];
			if (argObj && typeof argObj === 'object') {
				for (const key in cfg.params) {
					if (key in argObj)
						params[key] = argObj[key];
				}
			}
		}
		return params;
	}
	const rpc = {
		declare: function(cfg) {
			const key = cfg.object + '.' + cfg.method;
			const expect = cfg.expect;
			return function() {
				const wireArgs = rpcWireArguments(cfg, arguments);
				return Promise.resolve().then(function() {
					const mock = rpcMocks[key];
					return mock ? mock(wireArgs) : {};
				}).then(function(raw) {
					return FwliveRpcExpect.applyExpect(raw, expect);
				});
			};
		}
	};

	async function loadModule(url, depNames, depValues) {
		const src = await fetch(url).then(function(r) {
			if (!r.ok)
				throw new Error('fetch failed: ' + url + ' (' + r.status + ')');
			return r.text();
		});
		/* Dependencies are passed below. The require directives are harmless
		 * string literals, and packaged code can start on the same line. */
		const body = "'use strict';\n" + src;
		const fn = new Function('baseclass', ...depNames, body);
		return fn(baseclass, ...depValues);
	}

	async function boot() {
		const log = await loadModule(RES + '/fwlive/log.js', [], []);
		const constants = await loadModule(RES + '/fwlive/constants.js', [], []);
		const css = await loadModule(RES + '/fwlive/css.js', [], []);
		const tint = await loadModule(RES + '/fwlive/tint.js', [], []);
		const buffer = await loadModule(RES + '/fwlive/buffer.js', [], []);
		const hostname = await loadModule(RES + '/fwlive/hostname.js', [], []);
		const links = await loadModule(RES + '/fwlive/links.js', ['log', 'hostname'], [log, hostname]);
		const pollCoordinator = await loadModule(RES + '/fwlive/poll-coordinator.js', [], []);
		const renderPolicy = await loadModule(RES + '/fwlive/render-policy.js', [], []);
		const renderScheduler = await loadModule(RES + '/fwlive/render-scheduler.js', [], []);
		const chips = await loadModule(RES + '/fwlive/chips.js', ['log'], [log]);
		const proto = await loadModule(RES + '/fwlive/proto.js', ['document'], [document]);
		const table = await loadModule(RES + '/fwlive/table.js', ['log', 'links', 'hostname'], [log, links, hostname]);
		const logging = await loadModule(RES + '/fwlive/logging.js', ['log', 'links', 'E', '_'], [log, links, E, gettext]);

		const viewSrc = await fetch(RES + '/view/status/fwlive.js').then(function(r) {
			return r.text();
		});
		const viewBody = "'use strict';\n" + viewSrc;
		const viewFn = new Function(
			'view', 'poll', 'rpc', 'log', 'constants', 'css', 'tint', 'chips', 'logging',
			'table', 'links', 'buffer', 'hostname', 'proto', 'pollCoordinator', 'renderPolicy', 'renderScheduler', 'E', '_', 'document', 'window', 'localStorage',
			viewBody
		);
		const viewDesc = viewFn(
			view, poll, rpc, log, constants, css, tint, chips, logging, table, links, buffer, hostname, proto,
			pollCoordinator, renderPolicy, renderScheduler, E, gettext, document, window, localStorage
		);

		await viewDesc.load();
		const mount = document.getElementById('fwlive-app');
		const root = viewDesc.render();
		mount.appendChild(root);
		viewDesc.addFooter();
		viewDesc.renderRows(true);

		window.fwliveView = viewDesc;
		window.dispatchEvent(new Event('fwlive-harness-ready'));
	}

	boot().catch(function(err) {
		const el = document.getElementById('fwlive-boot-error');
		if (el) {
			el.style.display = 'block';
			el.textContent = String(err && err.stack ? err.stack : err);
		}
		throw err;
	});
})();
