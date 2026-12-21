#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
set -eu
cd "$(dirname "$0")/.."
tar --dereference --owner=0 --group=0 --numeric-owner --mode=u=rw,go= -cf - \
 installed-fixture.uc installed-map.uc direct.uc wan-policy.uc lifecycle.uc state.uc lock.uc test-lifecycle.uc \
 -C current-apk-applied guest-run.sh hook worker.sh
