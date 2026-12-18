# Working with CodeRabbit

This repo runs CodeRabbit as an automated PR reviewer. The protocol below keeps
review cycles efficient — one coherent review round over a stable diff, no
fragmented re-reviews, no findings landing after the gate was declared green.

**Role:** CodeRabbit is a preferred second reviewer for elevated-risk PRs when
it is configured and available. It is optional for routine and standard PRs.
The independent review tiers and fallback when CodeRabbit is unavailable are
defined in [pr-cycle.md](pr-cycle.md). CodeRabbit can only review a filed PR.

**Upstream scope:** **fwlive** CodeRabbit comments never go into an
`openwrt/luci` PR; apply code only
([upstream-openwrt.md](upstream-openwrt.md)). If luci itself is configured for
CodeRabbit, that is separate — do not paste this repo’s review threads.

## How the repo is configured

`.coderabbit.yaml` sets `auto_review.drafts: false`. Consequences:

- **Draft PRs are never automatically reviewed.** Marking the PR **Ready for
  review** makes it *eligible* for automatic review — it does not guarantee a
  run when auto-review is paused or the shared review allowance is exhausted.
- `auto_incremental_review` stays on: every eligible push to a reviewed PR
  starts a new incremental round covering the commits since the last review
  (skipped while auto-review is paused or when the plan/rate limit is hit).
- Manual commands can be used as manual triggers, even on drafts and
  regardless of auto-review configuration, but they consume the same plan/rate-limit
  allowance as automatic reviews and are subject to availability:
  - `@coderabbitai review` — incremental review on demand
  - `@coderabbitai full review` — full re-review from scratch
  - `@coderabbitai pause` / `@coderabbitai resume` — stop / restart auto-reviews
    (auto-pause kicks in after many reviewed commits)
  - `@coderabbitai rate limit` — quota status only (does **not** consume a review)

### Intentionally disabled: docstring coverage

CodeRabbit’s default pre-merge check requires ~80% docstring coverage on
functions touched by the diff. That gate is **off** here
(`reviews.pre_merge_checks.docstrings.mode: off`), and the “generate
docstrings” finishing touch is disabled too.

**Why:** fwlive is BusyBox ash (rpcd/libexec), host Bash CI scripts, and LuCI
JS — not a Python/JSDoc public library. The check false-positives on shell
`function` / JS helpers and would push boilerplate docs that CI and tests do
not use as a proof gate. Prefer substantive path_instructions findings over
coverage nits. Do not re-enable without a concrete, language-scoped need.

### Tool-level configuration

CodeRabbit's bundled tools are enabled by default and only run against
changed files of the types they handle. Three tool-level facts apply here:

- **Keys are hyphenated where the tool name is.** The ast-grep key is
  `ast-grep`, not `ast_grep`. A misspelled key is silently ignored: it does not
  appear in the effective configuration (`@coderabbitai configuration`) and
  cannot carry that tool's options (`rule_dirs`, `util_dirs`, `packages`).
  A **known** key with the wrong type is not silent: `ast-grep: true` fails
  schema validation (`expected object, received boolean`) and CodeRabbit
  discards the entire repository YAML, falling back to defaults. The value
  must be an object (`enabled`, `rule_dirs`, `essential_rules`, `packages`).
  This config sets `enabled: true` and `essential_rules: false` so the
  Node/Express essentials package does not run here.
- **`biome` is off** (`reviews.tools.biome.enabled: false`). Biome cannot parse
  a LuCI AMD module — every shipped file ends in a top-level
  `return baseclass.extend({ ... })`, which the LuCI loader supports by
  evaluating the module inside a function wrapper. Biome aborts on those files
  and has never produced a finding in this repo; Oxlint and ESLint parse the
  same files, and CI's `lint:js` remains the gate.
- **There is no `bullseye` tool.** It appears nowhere in CodeRabbit's
  configuration reference or in this repo's effective configuration. The
  rpcd/frontend security intent is served by semgrep/opengrep (default) and the
  `path_instructions` for `openwrt-feed/.../libexec/**`. Do not re-add it.

The ast-grep *essentials* package adds nothing to this repo today (553 rules,
of which 7 target JavaScript — Node/Express libraries — and none target shell),
so it is off (`reviews.tools.ast-grep.essential_rules: false`). Any value
there must come from repo-authored rules via `rule_dirs`.

## Efficient trigger path (prefer this)

Goal: **one review slot per stable head**, not a fixed one-hour sleep.

1. **Finish a stable branch diff first.** Obtain the first independent review
   required by [pr-cycle.md](pr-cycle.md), and run the applicable checks. For
   elevated-risk work, CodeRabbit is the preferred second review when
   configured and available. Stay in draft while pushing.
2. **Pre-flight quota** — comment `@coderabbitai rate limit` on the draft.
   If allowance is `0`, do not trigger a review. If CodeRabbit is required and
   the PR is otherwise ready to merge, complete and record the fallback in
   [pr-cycle.md](pr-cycle.md); do not hold the merge for a future quota window.
   Otherwise, wait until quota is available if the review is still useful.
   Do **not** mark Ready just to “use up” an empty slot.
3. **One trigger only** — when quota is available, either:
   - `gh pr ready` (preferred; starts auto-review), **or**
   - `@coderabbitai review` while still draft  
   **Never both** on the same head — that can burn two slots for one diff.
4. **Poll for completion, don’t wall-clock guess.** Record trigger time + head
   SHA. Watch until either:
   - a new `COMMENTED` review from `coderabbitai[bot]` with matching
     `commit_id`, or a [verified clean summary](#clean-summary-evidence)
     establishing first coverage of that commit (round done), or
   - a rate-limit issue comment / `Review rate limited` check (terminal —
     head was **not** reviewed; follow step 5).
5. **If rate-limited after Ready** — leave the PR Ready (do not bounce
   draft↔ready). If CodeRabbit is required and the PR is otherwise ready to
   merge, complete and record the fallback in [pr-cycle.md](pr-cycle.md).
   Otherwise, you may retry once quota refreshes; use the bot's rate-limit text /
   next `@coderabbitai rate limit`, not a fixed “wait an hour then hope.”
6. **Fixes** — collect the full round, batch into **one** push, then wait for
   the incremental round (or `@coderabbitai review` if auto-review is paused /
   limited). Repeat until the latest round has no actionable `CONFIRMED`
   findings.

## The 4 rules

1. **Keep the PR in draft until the work is final.** Push everything, run the
   done gate, then mark Ready. A single review over a stable diff is better
   than three incremental rounds over a moving one — cross-file consistency
   findings only surface on a complete PR.

2. **After any trigger (marking ready, pushing a fix, `@coderabbitai review`),
   wait for the round to complete before touching the branch.** CodeRabbit
   takes ~5–10 min to write a round. Record the trigger time, head SHA and
   last CodeRabbit review ID. Check for a new bot `COMMENTED` submission with
   the matching `commit_id` and a `submitted_at` after the trigger. A
   [verified clean summary](#clean-summary-evidence) can establish first
   coverage of a previously unreviewed head. For a repeat review on the same
   commit, require a new formal submission. Check threads before merging.
   **Rate limit is a terminal state, not a wait state:** if the bot posts a
   rate-limit comment and the `Review rate limited` check passes, the trigger
   head was NOT reviewed — mark it unreviewed. If CodeRabbit is required and
   the PR is otherwise ready to merge, complete and record the fallback in
   [pr-cycle.md](pr-cycle.md) when CodeRabbit is unavailable or rate-limited.
   Otherwise, retry `@coderabbitai review` when quota is available instead of
   polling for review evidence.

3. **Batch all fixes into ONE push, then wait again.** Each eligible push can
   spawn a new incremental round (skipped while auto-review is paused or the
   plan/rate limit is hit). Pushing mid-round fragments the review and can
   trip auto-pause. Fix → push → wait for the next round → repeat until a
   round returns no actionable comments. If auto-review is paused, use
   `@coderabbitai review` (or `@coderabbitai full review` after many rounds)
   to trigger the round manually.

4. **Declare the gate green only after the last round has fully landed.**
   Check that every finding from the latest round carries a resolution marker
   (`✅ Addressed in commit <sha>` / `✅ Confirmed as addressed` /
   `✅ Review thread resolved` / withdrawal) and that no newer review
   submission exists for your head. Marking the gate green while a round is
   still writing is how findings end up landing *after* "all addressed".

## Working from agent tooling (Hermes / Cursor)

When an agent drives a CodeRabbit-required or voluntarily requested review:

- **Quota before trigger** — `@coderabbitai rate limit` first; only then
  `gh pr ready` (or a single manual review). Never Ready + manual review on
  the same SHA. If CodeRabbit is required, unavailable, and the PR is otherwise
  ready to merge, complete and record the fallback in [pr-cycle.md](pr-cycle.md).
- Record the trigger time and full head SHA. Poll `pulls/<n>/reviews` for a
  matching bot submission or `issues/<n>/comments` for a
  [verified clean summary](#clean-summary-evidence) establishing first
  coverage. For a repeat round on an already reviewed commit, wait for a
  new bot `COMMENTED` submission matching the SHA with `submitted_at` after
  the trigger. Check for a rate limit before making fixes.
- Do not auto-push per-finding as the bot posts comments. Collect the full
  round, fix in one batch, push once.
- After a push, repeat both completion checks for the new SHA. Read
  `pulls/<n>/comments` and compare findings with the previous round.
- Rate limits are plan-specific rolling allowances (e.g. Free 1/hr, Pro 5/hr,
  Pro+ 10/hr — check the plan's limits). They apply to automatic and manual
  triggers alike; prefer batching over `@coderabbitai review` spam.
- On rate-limit: stay Ready. If CodeRabbit is required and the PR is otherwise
  ready to merge, complete and record the fallback in [pr-cycle.md](pr-cycle.md).
  Otherwise, sleep until the reported refresh (or re-check
  `@coderabbitai rate limit`), then one `@coderabbitai review` — do not flip
  draft state to “retry” auto-review.

### Long-running watch script

`scripts/coderabbit-pr-watch.sh` spends at most **one review slot per hour**
(shared plan quota across `CODERABBIT_WATCH_REPOS`, default fwlive then usrmanage).

- **Done** requires a `COMMENTED` review from `coderabbitai[bot]` on the current
  head or a [verified clean summary](#clean-summary-evidence).
- **Drafts:** `gh pr ready` only; do **not** post `@coderabbitai review` on the
  same head in the same pass (see “Never Ready + manual review” above).
- **Queue:** rate-limit streak rotation, optional `CODERABBIT_WATCH_PRIORITY_PRS`,
  post-trigger bot comments scoped to `triggered_at`.
- **State / lock:** `~/.cache/fwlive/coderabbit-pr-watch.state` and
  `coderabbit-pr-watch.lock` (single instance).
- **Retries** require a fresh affirmative probe and the shared cooldown. After
  Ready or three successful manual requests on a head, the watcher keeps
  checking for completion but leaves further action to the operator. A new
  commit starts a fresh queue entry.
- **Operation** requires Bash, gh, flock and GNU coreutils. `--once` runs one
  pass without sleeping through cooldown. Unreadable or exhausted queues
  return a failure. Continuous mode retries after the polling interval.
- **Tests** run offline via `scripts/fwlive-test.sh` with jq and ShellCheck.

Restart the background watcher after changing the script.

## Clean summary evidence

CodeRabbit sometimes records a clean review only in its edited walkthrough,
as on [#1657](https://github.com/lucas-albers-lz4/fwlive/pull/1657#issuecomment-7830916641).
If the formal review lookup succeeds without a match, the watcher checks
all pages of PR comments. Exactly one CodeRabbit bot walkthrough must contain
the clean notice in its recent review status block and one final risk coverage
marker. The marker must say `kind=reviewed`. Both `sourceCommitId` and
`coveredCommitId` must equal the full current head SHA.

The watcher checks whether a commit has already been reviewed, regardless
of trigger time. Editing a walkthrough can change `updated_at` while leaving
old coverage intact. A summary cannot prove a repeat review on the same SHA.
If previous coverage is uncertain, require the new formal submission.

An unrecognized format stays pending. A failed page makes the lookup
unreadable, even after an earlier match. The watcher checks again before
requesting review. Completion saves a quota slot and does not replace
independent review or findings triage.
