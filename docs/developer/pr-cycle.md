# Agent review and merge gate

This document owns the review policy for issues and pull requests. It applies
across development hosts and agent harnesses; companion summaries must link
here rather than require a particular model or bot. CodeRabbit operation details
are in [coderabbit.md](coderabbit.md). OpenWrt LuCI publication is covered by
[upstream-openwrt.md](upstream-openwrt.md).

## Goal

Every issue receives scope triage, and every PR receives an independent review
of the final diff before merge. Review depth follows risk. A reviewer or bot
being unavailable never counts as a completed review; use the fallback for that
risk tier and record the substitution. Do not merge on CI-green alone.

## Issue review

Before implementation, have the issue owner or a delegate triage each issue
for current state, scope, acceptance criteria, ownership, and risk. Record the
disposition on the issue. The issue author cannot be the sole approver of their
own scope. For an issue proposing elevated-risk work, have an independent
reviewer examine the proposed approach and acceptance criteria before
implementation begins. A review can happen in the issue, a linked plan, or a
design PR, as long as its scope and outcome are recorded.

## Pull request review tiers

Every PR needs an independent review of its final head SHA before merge. The
reviewer must not be the author. Review can be done by a capable human or an
independent code-review agent available on the current host. Luna, Grok, and
Bugbot are preferred options when available; they are not individually
required. A PR review from the platform's required reviewer also counts when it
examines the diff and findings are triaged.

| Tier | When to use it | Required review |
| --- | --- | --- |
| Routine | Narrow, low-risk change with no runtime, security, release, or process effect; examples include typo, link, metadata, or formatting fixes | One lightweight independent review of the final diff |
| Standard | All other changes | One independent technical review of the final diff |
| Elevated | Security boundaries or ACLs; rpcd or shell privilege paths; untrusted-data rendering; state, concurrency, or lifecycle behavior; build, release, deployment, or supply-chain controls; broad cross-cutting behavior | Two reviews by distinct independent reviewers. Request CodeRabbit as one of the two when configured and available; otherwise use a second independent reviewer and record why CodeRabbit was unavailable |

Use the highest applicable tier. File count alone does not determine the tier:
a multi-file documentation correction can be routine, while a one-line ACL or
release change can be elevated. If risk is unclear, use the higher tier.

CodeRabbit is available for a PR only when it can complete a review of that
PR's current head. A disabled integration, failed trigger, rate limit, or
review stuck on an older head makes it unavailable for this gate. A queued or
incomplete round is not a completed review. If the PR is otherwise ready to
merge and CodeRabbit has not completed a current-head review, treat it as
unavailable, finish the fallback review, and record the reason; do not wait
indefinitely or repeatedly trigger the bot. If a completed review arrives,
triage its findings before merge.

Reviews may be performed on the feature branch or a draft PR. A draft can be
filed before reviews finish; it cannot merge until its required reviews and
checks pass. CodeRabbit runs only after a PR exists; see
[coderabbit.md](coderabbit.md) for triggering and tracking a review round.

## Required review record

For each required review, record the reviewer, reviewed head SHA, scope, and
outcome in the PR. Triage findings as follows:

| Label | Meaning |
| --- | --- |
| `CONFIRMED` | Real issue — fix it or record an explicit owner-approved acceptance with rationale |
| `DISMISS` | False positive — record the evidence |
| `FOLD` | Already addressed or duplicate — identify where it was addressed |

Before merge:

- All required reviews must cover the current PR head. A substantive change
  after review requires review of the changed diff; a new head cannot inherit a
  stale approval without reviewer confirmation.
- Resolve or explicitly accept every actionable `CONFIRMED` finding. Unresolved
  human change requests or substantive comments block merge.
- Required CI and repository checks must be present and passing.
- If a required reviewer or service is unavailable, obtain the tier's fallback
  review and record the unavailability and substitute. Do not waive the tier.

Do not apply a bot suggestion without checking it against the code, tests, or
real API behavior. Plan-mode execution and author self-review do not replace an
independent review.

## PR checks and sign-off

The maintainer verifies the checks on the proposed head before merging.
Record the SHA, a link to the PR’s checks page, which conditional steps
ran or were omitted, and the [review record](#required-review-record)
in the PR. If a check fails, is cancelled or goes missing, inspect the run
and obtain a passing result for applicable work. A previous head's result
cannot cover a later change.
For a path exclusion, record why the work was outside scope. For a release,
follow the [release procedure](../release.md) separately.

### What GitHub enforces

On 2026-12-30 the GitHub API for `master` returned no required status
contexts, no required PR reviews, administrator enforcement disabled and
no applicable branch rules. The repository therefore relies on maintainer
sign-off for these checks and independent reviews. A green merge button
alone cannot establish sign-off. Recheck the settings when changing jobs
or branch rules.

```sh
gh api repos/lucas-albers-lz4/fwlive/branches/master/protection \
  --jq '{required_status_checks,required_pull_request_reviews,enforce_admins}'
gh api repos/lucas-albers-lz4/fwlive/rules/branches/master
gh pr checks "$pr" --json name,state,link
```

### Check inventory

Use the workflow logs to verify the steps that ran. Keep links to the
coverage or failure artifacts used for the merge decision. Check names
can change independently of job identifiers.

[PR #1765](https://github.com/lucas-albers-lz4/fwlive/pull/1765/checks)
at `18513b42` reported every check below except `ucode`. The changed
paths did not select that workflow. Its packaging job built and inspected
the SDK payloads. The TLC and Quint steps ran. CodeRabbit reported a
neutral result because it rate-limited the documentation follow-up.
The independent review of that commit is recorded in the PR.

| Check | Trigger and evidence to verify |
| --- | --- |
| `test` | Every PR. Host contracts, release-specific jshn, BusyBox parity, lint and links. Check the runner skip count and the individual suite reports. |
| `test-view-mock` | Every PR. Chromium renders the mocked LuCI view. Installed service behavior needs separate evidence. |
| `test-ipk-payload` | Every PR. Check the path decision. The four SDK builds and payload inspections run on packaging changes or an uncertain diff. A confirmed unrelated diff can pass without building packages. |
| `z3-verify` | Every PR. Check the [full verification suite](z3-verification.md) and BusyBox replay. |
| `actionlint`, `zizmor` | Every PR. Both workflow checks must pass. |
| `native-host` | Every PR. Verify the [pinned host build and contracts](build-and-test.md#required-native-host-contracts) and check for prerequisites or skips. |
| `formal-tlc`, `formal-quint` | Every PR has a path decision. Check whether TLC models, rollback replay and induction or the Quint model and polling traces actually ran. Consult the job's diagnostics on failure. |
| `dependency-review` | Every PR. Inspect the runtime and development dependency comparison. |
| `ucode` | Runs on changes to feed ucode, package recipes and preparation scripts, or the extraction tools, fixtures and workflow listed in its path filters. Check the [feed inventory and extraction report](ucode-rpc-validation.md#ucode-codeql-coverage). A native-only change can skip the workflow. |
| `Analyze (actions)`, `Analyze (c-cpp)`, `Analyze (javascript-typescript)`, `Analyze (python)`, `CodeQL` | GitHub default setup. Inspect the language jobs and aggregate result when reported. A neutral result warrants checking the details before claiming coverage. These jobs do not establish ucode coverage. |
| `CodeRabbit` | Follow the [review tiers](#pull-request-review-tiers) and [round procedure](coderabbit.md). Confirm the review covers this SHA. A draft skip or quota response is not a review. |

[Main workflow](../../.github/workflows/fwlive-test.yml) ·
[Native host](../../.github/workflows/fwlive-native-host.yml) ·
[TLC](../../.github/workflows/formal-tlc.yml) ·
[Quint](../../.github/workflows/formal-quint.yml) ·
[Dependency review](../../.github/workflows/dependency-review.yml) ·
[Ucode](../../.github/workflows/fwlive-ucode-codeql.yml)

A [job skipped by a condition](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-jobs-with-conditions)
reports success. Filtering out an entire workflow can leave a
[required check pending](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks).
Keep the packaging decision visible on every PR and condition only the
expensive steps.

## CodeRabbit and upstream OpenWrt

For elevated-risk PRs, CodeRabbit is one of the two required reviewers when
configured and available. For routine and standard PRs, use it when useful; it
is not a universal merge gate. When unavailable on an elevated PR, use another
independent reviewer and record the substitution. CodeRabbit's quota, trigger,
and round completion procedure is in [coderabbit.md](coderabbit.md).

CodeRabbit comments on the **fwlive** PR never go into an `openwrt/luci` PR.
Apply confirmed code findings in fwlive, re-run `./scripts/upstream-cut.sh` if
shipped package files changed, and refresh the luci branch from the cut. The
upstream PR must meet its host's required review and CI rules. Where CodeRabbit
is not configured upstream, use the elevated-tier fallback reviewers; do not
copy fwlive bot comments into the upstream discussion. See
[upstream-openwrt.md](upstream-openwrt.md).
