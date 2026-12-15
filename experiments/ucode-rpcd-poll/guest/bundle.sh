#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Print a guest fixture archive with the current trusted core spec.
set -eu
cd "$(dirname "$0")/.."
here=$PWD
work=$(mktemp -d)
trap 'rm -f "$work/spec.json" "$work/recovery-count.uc"; rmdir "$work"' EXIT
node -e 'process.stdout.write(JSON.stringify(require("../../core/fwlive-log").CLASSIFY_SPEC))' > "$work/spec.json"
sed 's/fw1502[.]dispatch/fw1502.recovery/' guest/count.uc > "$work/recovery-count.uc"
tar chf - poll-contract.uc poll-rows.uc adaptive.uc adaptive-policy.uc dispatch.uc render.uc summary.uc shared-feedback.uc recovery.uc test-feedback.uc \
	reply-budget.uc read-reply.uc guarded-reply.uc \
	-C "$here/../ucode-rpcd" classifier.uc \
	-C "$here/guest" count.uc verify.uc roles.sh shared.uc probe.uc reply-overlay.sh owner-overlay.sh owner-lifecycle.sh owner-pair.sh reply-memory.sh \
		admission.sh admission-check.sh admission-compare.sh mixed-peers.sh \
	-C "$here/.." ucode-rpcd-poll/filter-stdin.uc ucode-rpcd-poll/poll-contract.uc ucode-rpcd-poll/poll-rows.uc \
		ucode-rpcd-poll/poll-filter.uc ucode-rpcd-poll/classifier.uc ucode-rpcd-poll/summary.uc ucode-rpcd/classifier.uc \
	-C "$work" spec.json recovery-count.uc
