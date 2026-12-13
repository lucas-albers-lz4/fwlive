#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Print a guest fixture archive with the current trusted core spec.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work/spec.json" "$work/recovery-count.uc"; rmdir "$work"' EXIT
node -e 'process.stdout.write(JSON.stringify(require("../../core/fwlive-log").CLASSIFY_SPEC))' > "$work/spec.json"
sed 's/fw1502[.]dispatch/fw1502.recovery/' guest/count.uc > "$work/recovery-count.uc"
tar cf - poll-contract.uc adaptive.uc dispatch.uc render.uc summary.uc shared-feedback.uc recovery.uc test-feedback.uc -C ../ucode-rpcd classifier.uc -C ../ucode-rpcd-poll/guest count.uc verify.uc roles.sh shared.uc probe.uc -C "$work" spec.json recovery-count.uc
