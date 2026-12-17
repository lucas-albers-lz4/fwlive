// SPDX-License-Identifier: Apache-2.0
// Extractor fixtures only.
import { stdin } from 'fs';
import { REQUEST_BYTES, resolve } from './resolve.uc';

let dns = require('resolv'); require('resolv');
require('other');
function reverse_owner(address) { return address; }
function ptr(address, timeout) {
	const owner = reverse_owner(address);
	const options = { type: ['PTR'], retries: 1, timeout };
	dns.query(owner, options);
	const other = { type: ['A'], retries: 1, timeout };
	dns.query(owner, other);
	const repeat = { type: ['PTR'], retries: 2, timeout };
	dns.query(owner, repeat);
	dns['query'](owner, options);
	dns.query?.(owner, options);
	dns.query(address, options);
	{
		let dns = otherResolver;
		dns.query(owner, options);
	}
}
function matched() {
	let raw = stdin.read(REQUEST_BYTES + 1);
	if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES && index(raw, chr(0)) < 0) {
		try { return json(raw); } catch (e) { return null; }
	}
}
function unguarded() {
	let raw = stdin.read(REQUEST_BYTES + 1);
	return json(raw);
}
function alternative() {
	let raw = stdin.read(REQUEST_BYTES + 1);
	if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES && index(raw, chr(0)) < 0 || flag)
		return json(raw);
}
function otherLocal() {
	let raw = stdin.read(REQUEST_BYTES + 1);
	if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES && index(raw, chr(0)) < 0)
		return json(other);
}
function replaced() {
	let raw = stdin.read(REQUEST_BYTES + 1);
	if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES && index(raw, chr(0)) < 0) {
		raw = other;
		return json(raw);
	}
}
function unbounded() {
	let raw = stdin.read();
	if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES && index(raw, chr(0)) < 0)
		return json(raw);
}
function missingNulCheck() {
	let raw = stdin.read(REQUEST_BYTES + 1);
	if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES)
		return json(raw);
}
function shadowedInput(stdin) {
	let raw = stdin.read(REQUEST_BYTES + 1);
	if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES && index(raw, chr(0)) < 0)
		return json(raw);
}
function localTimeout() {
	function ptr(address) {
		const timeout = 1000;
		const owner = reverse_owner(address);
		const options = { type: ['PTR'], retries: 1, timeout };
		dns.query(owner, options);
	}
}
function overwrittenTimeout() {
	function ptr(address, timeout) {
		timeout = 1000;
		const owner = reverse_owner(address);
		const options = { type: ['PTR'], retries: 1, timeout };
		dns.query(owner, options);
	}
}
function shadowedTimeout() {
	function ptr(address, timeout) {
		const owner = reverse_owner(address);
		{
			const timeout = 1000;
			const options = { type: ['PTR'], retries: 1, timeout };
			dns.query(owner, options);
		}
	}
}
// Only the first argument of the named import should receive the parse result.
let raw = stdin.read(REQUEST_BYTES + 1);
let request = null;
if (type(raw) == 'string' && length(raw) <= REQUEST_BYTES && index(raw, chr(0)) < 0) {
	try { request = json(raw); } catch (e) { request = null; }
}
resolve(request, !!dns, false, ptr); resolve(request, !!dns, false, ptr);
const copy = request;
resolve(copy, !!dns, false, ptr);
resolve(null, request, false, ptr);
resolve(request, !!dns, false);
{
	const request = null;
	resolve(request, !!dns, false, ptr);
}
{
	const resolve = other;
	resolve(request, !!dns, false, ptr);
}
request = null;
resolve(request, !!dns, false, ptr);
const unchecked = json(raw);
resolve(unchecked, !!dns, false, ptr);
