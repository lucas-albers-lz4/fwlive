// SPDX-License-Identifier: Apache-2.0
'use strict';

// Disposable guest only. Use the same trusted ingress for both methods.
import { createDispatcher } from 'fw1502.dispatch';
import { renderSample } from 'fw1502.render';
import { createClassifier } from 'fw1502.classifier';
import { readfile } from 'fs';
import { connect } from 'ubus';
import { timer } from 'uloop';

const spec = json(readfile('/usr/share/ucode/fw1502/spec.json'));
const matches = createClassifier(spec);
const bus = connect(null, 1);
const dispatch = createDispatcher(
	(object, method, args, callback) => bus.defer(object, method, args, callback),
	(reply, full, plan) => renderSample(reply, full, (observe) => observe ? createClassifier(spec, observe) : matches, plan),
	null, null, null, timer
);

return {
	fw1502: {
		count: { args: { ubus_rpc_session: '' }, call: (request) => dispatch(request, false) },
		sample: { args: { ubus_rpc_session: '' }, call: (request) => dispatch(request, true) }
	}
};
