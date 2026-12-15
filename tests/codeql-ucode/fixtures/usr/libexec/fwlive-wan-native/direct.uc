// SPDX-License-Identifier: Apache-2.0
// Extractor-only controls. Calls are never executed.
function capture(writer, staged, another, id, value, config) {
	writer.set('firewall', id, 'log', value);
	writer.delete('firewall', id, 'log');
	writer.save('firewall');
	writer.revert('firewall');
	staged.revert('firewall');
	staged.commit('firewall');
	writer.set('network', id, 'log', value);
	writer.delete('firewall', id, 'input');
	writer.save(config);
	staged.commit('network');
	another.commit('firewall');
	staged.commit('firewall', id);
	writer.set('firewall', ...[id], 'log', value);
	writer?.set('firewall', id, 'log', value);
	staged.commit?.('firewall');
}
