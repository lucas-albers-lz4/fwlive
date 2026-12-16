// SPDX-License-Identifier: Apache-2.0
// Extractor fixtures only.
function wanSelection(config) {
	config?.foreach('firewall', null, (row) => row);
	config?.foreach('network', null, (row) => row);
	config?.foreach('firewall', 'zone', (row) => row);
	config.foreach('firewall', null, (row) => row);
	config.set('firewall', id, 'log', 1);
	other['commit']('firewall');
}
function different(config) {
	config?.foreach('firewall', null, (row) => row);
}
