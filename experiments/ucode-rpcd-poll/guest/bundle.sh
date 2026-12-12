#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Print a guest fixture archive with the current trusted core spec.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work/spec.json"; rmdir "$work"' EXIT
node -e 'process.stdout.write(JSON.stringify(require("../../core/fwlive-log").CLASSIFY_SPEC))' > "$work/spec.json"
tar cf - poll-contract.uc adaptive.uc dispatch.uc render.uc summary.uc test-feedback.uc -C ../ucode-rpcd classifier.uc -C ../ucode-rpcd-poll/guest count.uc verify.uc roles.sh -C "$work" spec.json
