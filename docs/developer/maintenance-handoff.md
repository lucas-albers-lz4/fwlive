# Maintainer handoff

Use this page when a maintainer steps away or a release changes hands.
The [release workflow](../release.md) owns publication steps.
The [review procedure](pr-cycle.md) owns merge decisions.
This page maps those responsibilities to people and gives an example handoff.

## Who covers the work?

Both the [app](../../openwrt-feed/luci-app-fwlive/Makefile) and
[runtime](../../openwrt-feed/fwlive-poll-runtime/Makefile) name Lucas Albers as package maintainer.
No backup maintainer or alternate publisher is recorded here.
Until someone accepts coverage, contributors can prepare changes and evidence.
Leave merges and publication to a maintainer with the necessary authority.

| Responsibility | Who takes it | What to pass on |
| --- | --- | --- |
| Issue triage and repairs | Package maintainer or designated backup | Affected package, reproduction, scope decision, tests and owner of the next action |
| PR review and merge | Independent reviewers and an authorized maintainer | Exact head SHA, [review record](pr-cycle.md#required-review-record), open findings and [check results](pr-cycle.md#pr-checks-and-sign-off) |
| LuCI integration | Maintainer handling the [upstream tracker](https://github.com/lucas-albers-lz4/fwlive/issues/209) | Last submitted source and LuCI revisions, independent edits, translations and pending feedback |
| Release preparation | Maintainer preparing the release commit | Previous tag, candidate SHA, app and runtime versions, changelog and [pre-flight results](../release.md#pre-flight) |
| Tag and publication | Authorized publisher | Sign-off for the exact commit, tag, workflow run, release assets, feed manifest and installation result |
| Vulnerability reports | Maintainer with private advisory access | Use the [private reporting route](../../SECURITY.md#reporting-a-vulnerability). Keep report details out of public handoffs. |

If you accept coverage, identify the tasks you can take and the tasks that still need an owner.
Use your own authorized account. A handoff grants no access.
Keep credentials, signing material, private reports and infrastructure details out of the record.

## Where to resume a release

Start with the latest completed step you can verify.
Check the [release workflow](../release.md#release-steps-automated-ci) before taking any action that publishes a package.

| Evidence at handoff | Next decision |
| --- | --- |
| A candidate exists without verified sign-off | Return to [formal sign-off](../release.md#formal-sign-off-before-tagging). A successful PR run cannot establish release sign-off. |
| Sign-off covers a different commit | Repeat the checks for the candidate. Leave the tag uncreated until the SHA matches. |
| The tag already exists | Compare its target commit with the sign-off and workflow run. Investigate discrepancies before proceeding. |
| Release assets exist but the feed still serves an earlier version | Check the failed job and the [release recovery instructions](../release.md#release-steps-automated-ci). Use the same verified tag for a deployment retry. |
| The feed is live | Compare the [manifest](../binary-feed.md#release-manifest) with the selected release. Check the installation job and [post-publication items](../release.md#after-publish). |

The public feed and the proposed LuCI pair have different package layouts.
A public release does not update LuCI. Review [upstream work](upstream-openwrt.md#maintenance-model) separately.

## Practice without publishing

The following example uses a [completed release](https://github.com/lucas-albers-lz4/fwlive/releases/tag/v0.1.75).
Use a checkout with the tag, Git, Python 3 and the GitHub CLI with read access.
The example reads public metadata and downloads packages into a new temporary directory.

```sh
repo=lucas-albers-lz4/fwlive
tag=v0.1.75
run=52031934258
git rev-parse "$tag^{commit}"
gh run view "$run" --repo "$repo" --json headSha,conclusion,jobs \
  --jq '{headSha,conclusion,jobs: [.jobs[] | [.name,.conclusion]]}'
gh release view "$tag" --repo "$repo" --json isDraft,publishedAt,assets \
  --jq '{isDraft,publishedAt,packages: (.assets | length)}'
```

Compare the tag commit with `headSha`. Check both `build-publish` and `smoke-from-feed`.
To check package names and digests, run the following commands from the repository root in the same shell.

```sh
assets=$(mktemp -d) &&
gh release download "$tag" --repo "$repo" --dir "$assets" --pattern '*.ipk' --pattern '*.apk' &&
GITHUB_REPOSITORY="$repo" python3 scripts/guard-release-assets.py "$tag" "$assets"
```

The expected result is `published`. The guard compares the downloaded files with GitHub's asset metadata.
Check the matching [historical feed manifest](https://github.com/lucas-albers-lz4/fwlive-packages/blob/90f2a5944f8343cc69ac19b24d41cb281b289552/manifest.json) separately.
The [manifest guide](../binary-feed.md#release-manifest) explains the filename differences.
This exercise does not verify signing authority, reproduce a build or authorize a new release.

## Example handoff record

Copy the applicable fields into the tracking issue. Use public links only.
For a completed example, see the [handoff exercise](../evidence/issue-1759.md).

```text
Coverage period and accepted tasks
Acting maintainer, authorized publisher and uncovered tasks
Issue or PR, affected package layout and exact revision
Completed checks, review links, omissions and open findings
Release candidate, sign-off link and tag target if present
Publication run, assets, feed revision and smoke result
Last verified step, next action and owner
```
