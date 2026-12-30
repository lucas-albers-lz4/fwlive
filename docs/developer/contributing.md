# Contributing

## Principles

- Change one behavior at a time.
- For UI changes, make sure that the CLI and LuCI in QEMU both work.
- For classifier changes, use the [parser procedure](#parser-sync--codegen).
- In every renderer, put untrusted values in DOM text nodes, even if the values appear to have limits.
- Never send untrusted values to an HTML sink. Refer to the [security invariants](security-model.md#invariants).
- Keep unrelated changes separate. The minimum viable product (MVP) is complete. The [roadmap](../ROADMAP.md) lists the remaining work.

## Tabs (shell + shipped JS)

Use tabs for indentation in the shell scripts under `root/usr/libexec/`
and the JavaScript files under `htdocs/`. Prettier enforces tabs for
JavaScript with `useTabs: true` in [`.prettierrc.json`](../../.prettierrc.json).
Editors use [`.editorconfig`](../../.editorconfig) for these paths.

The shell check examines each physical line without a parser. It rejects
any line that starts with a space (`/^ /`). This includes lines with only
spaces and heredoc text that starts with a space. Empty lines, lines with
only tabs and lines with alignment spaces after tabs pass.

Before you commit, run both commands.

```sh
npm run lint:format                # shipped JS tabs (Prettier useTabs)
./scripts/fwlive-shellcheck.sh     # shipped shell: tab indent + ShellCheck
```

## Change workflow

Use a **Linux x86_64** host for builds and tests. Refer to
[Environment](environment.md). Start with the [focused local checks](build-and-test.md#focused-local-checks)
for your component. See the [review procedure](pr-cycle.md) for issue triage and PR review.

1. Edit the applicable files in `core/`, the LuCI package or both.
2. Run `./scripts/fwlive-test.sh`.
3. Run `./scripts/validate-baseline.sh`.
4. If you changed the JavaScript in the LuCI package, run `npm run test:view`. Refer to [Build and test](build-and-test.md).
5. If you changed LuCI or rpcd, install the changes on the running guest.
   ```sh
   ./scripts/qemu-install-fwlive.sh    # sync to running guest
   ```
6. If you changed LuCI or rpcd, examine the result at http://localhost:8080/cgi-bin/luci/admin/status/fwlive.
7. For release validation, run this command.
   ```sh
   ./scripts/validate-openwrt.sh --version 24.10 --skip-build
   ```

## Changelog entries

If a pull request (PR) changes important behavior that users can see,
update [`CHANGELOG.md`](../../CHANGELOG.md) in that PR.

1. Under `## [Unreleased]`, briefly describe each change that users can see.
2. Include a reference to the issue or PR.

PRs for tests, tools or internal code changes can omit this entry.
If these changes affect user or maintainer procedures, include an entry.

## Parser sync / codegen

The `fwlive-test.sh` script compares classifier results with expected
values and compares the shell and JavaScript results. It also makes sure
that the generated files are current.

1. Edit `CLASSIFY_SPEC` in `core/fwlive-log.js`.
2. Copy the same object to `htdocs/.../fwlive/log.js`.
3. Keep the presentation code in the preserve regions consistent.
4. Run `./scripts/gen-all.sh`.
5. If the script reports a difference in LuCI, correct the LuCI file.
6. After a correction, run `./scripts/gen-all.sh` again.
7. Commit both source files, the generated shell, AWK and ucode files, and the app and runtime fingerprints.

The SDK uses the committed files. Do not edit the generated shell
classifier by hand.

| Script | Function |
|--------|----------|
| `gen-shell-classifier.js` | Generates `fwlive-is-firewall-event.sh` from `CLASSIFY_SPEC`. |
| `gen-luci-wrapper.js` | Compares the complete LuCI `CLASSIFY_SPEC` object with the core object. It examines the preserve markers and rejects `Array.includes` and `Object.values` in the shipped `log.js`. It writes the committed bytes of `log.js` without changes to the shared logic. |

ESLint uses **`ecmaVersion: 2020`** for the LuCI view and
`luci-static/resources/fwlive/**`. Use only ES2020 or earlier syntax in
these files. Later syntax fails the mandatory lint step in
`scripts/fwlive-test.sh`.

The two API restrictions apply only to the shipped `log.js`. They are
part of the wrapper contract and do not set the syntax limit. Before you
remove or rename this check, validate the wrapper contract and the minimum
browser versions again.

## Feed / package changes

- In `Makefile`, update `LUCI_DEPENDS`, the version and the maintainer as applicable.
- Keep `PKG_VERSION` in `Makefile` equal to `APP_VERSION` in `fwlive/constants.js`.
- In `menu.d`, use the path `admin/status/fwlive`.
- In `rpcd/acl.d`, keep read and write permissions separate.

| Access | Methods |
| --- | --- |
| Read | `fwlive.rules`, `fwlive.poll`, `fwlive.resolve`, `fwlive.logging_status` |
| Write | `fwlive.enable_wan_logging`, `fwlive.disable_wan_logging` |

**Do not grant `ubus log.read` in the fwlive ACL.** The rpcd plugin runs
as root and filters the log for `poll`. The caller needs a separate
System Log grant.

## Security-relevant changes

Renderers, the rpcd plugin, shell helpers and the release pipeline cross
trust boundaries. Before you change these components, read the
[security model](security-model.md). Report vulnerabilities privately as
specified in [`SECURITY.md`](../../SECURITY.md). Do not open a public issue.

Refer to the [package README](../../openwrt-feed/luci-app-fwlive/README.md).

## Documentation

| Audience | Update |
|----------|--------|
| End user | [`../user/`](../user/README.md) |
| Developer | [`../developer/`](../developer/README.md) and reference documents in `docs/` |
| Both | Root [`README.md`](../../README.md) |
| Screenshots | `node scripts/capture-fwlive-screenshots.mjs` as specified in [`../user/assets/capture-screenshots.md`](../user/assets/capture-screenshots.md) |

Keep QEMU and SDK details out of user documentation. Keep marketing
language out of developer documentation.

Use [ASD-STE100 Issue 9](https://www.asd-ste100.org/assets/files/ASD-STE100_ISSUE9.pdf)
for prose. Use the imperative form and one action per sentence for
instructions. Put the condition before the action. Limit instructions to
20 words per sentence. Limit descriptions to 25 words per sentence.

Use the dictionary to check the meaning and part of speech. Keep the
applicable technical terms. Keep commands, output, and UI labels exact.

### Single source of truth

Each rule has one **owner** document. In other documents, link to the
owner. Copies can become incorrect. For example, developers used an
incorrect statement about output encoding in `architecture.md` (#137).

| Owner | Rules it owns |
|-------|---------------|
| [security-model.md](security-model.md) | Trust boundaries, output encoding, untrusted inputs, ACL scope, supply-chain surface |
| [security-review.md](security-review.md) | Review state — surface coverage, proof class per control, open findings, accepted residuals |
| [test-approach.md](test-approach.md) | Defect-driven test selection, evidence states, fidelity levels, and coverage-review criteria |
| [contributing.md](contributing.md) | Contributor procedures, parser synchronization, code generation, packages, versions, indentation and documentation conventions |
| [build-and-test.md](build-and-test.md) | Commands, what each gate covers, test caveats |
| [architecture.md](architecture.md) | Module split, data path, design rationale |
| [maintenance-handoff.md](maintenance-handoff.md) | Backup coverage and the information to pass to the next maintainer |
| [pr-cycle.md](pr-cycle.md) | Issue triage, independent PR reviews by risk level, action on findings and conditions for merge |
| [upstream-openwrt.md](upstream-openwrt.md) | Cut into `openwrt/luci`, FormalityCheck, `.pot`/Weblate, dual-track feed |
| [coderabbit.md](coderabbit.md) | CodeRabbit draft/Ready behavior, rate limits, round completion protocol |
| [issue-authoring.md](issue-authoring.md) | Format, policy, optional labels and example for issues from review findings. Implementation issues can use any format. |
| `.cursor/skills/security-audit/SKILL.md` | Audit procedure and re-verification commands |
| [`../../CHANGELOG.md`](../../CHANGELOG.md) | Release history only |

When a rule changes, edit its owner. If the same rule occurs in another
file, replace the copy with a link.

You can repeat information only in these three forms.

| Form | Permitted content |
|---------|-------|
| Instruction at the point of use | One command sentence, such as the `log.read` warning next to the ACL table. Omit reasons, mechanisms and examples. |
| Entry in [`AGENTS.md`](../../AGENTS.md) | One line with the rule name and a link |
| Check command | A procedure can specify how to confirm a condition that it needs. |

Keep reasons, code samples, upstream behavior, threat descriptions and
procedures with multiple steps in the owner document only.

## Before publishing

[`../github-publish-checklist.md`](../github-publish-checklist.md)

## Backlog (not MVP)

Refer to the [roadmap](../ROADMAP.md) for DNS hover, the digest and server-sent events in stages 6 and 7.
