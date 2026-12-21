#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Print the trusted private fixture-only guest bundle.
set -eu
cd "$(dirname "$0")"
tar --dereference --owner=0 --group=0 --numeric-owner --mode=u=rw,go= -cf - installed-fixture.uc installed-map.uc direct.uc wan-policy.uc lifecycle.uc state.uc lock.uc guest-rpc-overlay.sh guest-applied-worker.sh
