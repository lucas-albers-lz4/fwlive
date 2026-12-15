// SPDX-License-Identifier: Apache-2.0
// Extractor-only controls. Calls are never executed.
import { open } from 'fs';

open('/tmp/sample-state', 'wx', 0600);
open('/tmp/sample-state', 'wx', 0644);
open('/tmp/sample-state', 'w', 0600);
open('/tmp/sample-state', 'wx');
open('/tmp/sample-state', 'r+');
open('/tmp/sample-state', 'r+', 0600);
