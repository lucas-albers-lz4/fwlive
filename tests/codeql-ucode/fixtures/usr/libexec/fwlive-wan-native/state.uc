// SPDX-License-Identifier: Apache-2.0
// The matching arguments should reject a binding from another module.
import { open } from './adjacent.uc';

open('/tmp/sample-state', 'wx', 0600);
