# Contributing

## Principles

- **Small steps** — one behavior per change. For UI changes, make sure that it works in CLI and QEMU LuCI.
- **Parser sync** — edit `CLASSIFY_SPEC` in `core/fwlive-log.js`, mirror the same object in `htdocs/.../fwlive/log.js`, then run `./scripts/gen-all.sh`. Commit the regenerated shell and ucode assets and both package fingerprints. Keep preserve-region presentation in parity.
- **Output encoding** — untrusted values must reach the DOM as text nodes, never through an HTML sink; applies to every renderer, including values that look constrained — see [Security model § Invariants](security-model.md#invariants)
- **No scope creep** — MVP is done; backlog items are in [`../ROADMAP.md`](../ROADMAP.md)

## Tabs (shell + shipped JS)

Use tab characters, not spaces, for indentation in shipped shell under
`root/usr/libexec/` and shipped JavaScript under `htdocs/`. Prettier enforces
tabs for JS via [`.prettierrc.json`](../../.prettierrc.json) (`useTabs: true`).
Editors follow [`.editorconfig`](../../.editorconfig) on those shipped paths.

The shell gate is a physical-line check, not a parser: a line whose indent
prefix starts with a space (`/^ /`) fails, including space-only lines and
space-leading heredoc text. Empty lines, tab-only lines, and tabs followed
by alignment spaces pass.

Verify before commit:

```sh
npm run lint:format                # shipped JS tabs (Prettier useTabs)
./scripts/fwlive-shellcheck.sh     # shipped shell: tab indent + ShellCheck
```

## Change workflow

Use a **Linux x86_64** host for build and test commands — see [Environment](environment.md).

1. Edit code (`core/` and/or LuCI package)
2. Run `./scripts/fwlive-test.sh`
3. Run `./scripts/validate-baseline.sh`
4. If shipped LuCI JavaScript changed, run `npm run test:view` (see [build-and-test.md](build-and-test.md))
5. If LuCI or rpcd changed:
   ```sh
   ./scripts/qemu-install-fwlive.sh    # sync to running guest
   # manual check: http://localhost:8080/cgi-bin/luci/admin/status/fwlive
   ```
6. For release-level confidence:
   ```sh
   ./scripts/validate-openwrt.sh --version 24.10 --skip-build
   ```

## Changelog entries

Each PR that changes a notable user-visible behavior must update
[`CHANGELOG.md`](../../CHANGELOG.md) under `## [Unreleased]` in that same PR.
Describe the observable outcome concisely and include an issue or PR reference;
cover each distinct user change in a bundled PR. Test-only, tooling, and
internal refactor changes can omit a user changelog entry unless they change a
user or maintainer workflow.

## Parser sync / codegen

`fwlive-test.sh` includes classify goldens, shell↔JS parity, and freshness checks:

| Script | Role |
|--------|------|
| `gen-shell-classifier.js` | **Codegen** — emits `fwlive-is-firewall-event.sh` from `CLASSIFY_SPEC` |
| `gen-luci-wrapper.js` | **Gate** — deep-equals full LuCI `CLASSIFY_SPEC` to core, checks preserve markers / bans `Array.includes` and `Object.values` in shipped `log.js`; re-emits committed `log.js` bytes (does not transform shared logic) |

Update both `core/fwlive-log.js` and the LuCI `CLASSIFY_SPEC` mirror before running `./scripts/gen-all.sh`. The generator updates the shell and ucode classifiers and the app and runtime fingerprints. Fix any LuCI drift the generator reports and commit the updated assets. SDK package builds use the checked-in files.

Shipped LuCI JavaScript (view and `luci-static/resources/fwlive/**`) is linted
with ESLint **`ecmaVersion: 2020`** — treat that as the enforced syntax ceiling
for new code in those paths. Syntax above ES2020 fails the required lint run in
`scripts/fwlive-test.sh`.

The `Array.includes` / `Object.values` check in `gen-luci-wrapper.js` bans those
two API names in shipped `log.js` only; it is a wrapper contract, not the syntax
floor. Remove or relabel it only after the wrapper contract and supported browser
floor are revalidated.

## Feed / package changes

- `Makefile` — `LUCI_DEPENDS`, version, maintainer. `PKG_VERSION` and `APP_VERSION` in `fwlive/constants.js` must match
- `menu.d` — path `admin/status/fwlive`
- `rpcd/acl.d` — grant `fwlive.rules`, `fwlive.poll`, `fwlive.resolve`, `fwlive.logging_status` (read); `fwlive.enable_wan_logging`, `fwlive.disable_wan_logging` (write). Do **not** grant `ubus log.read` — poll performs filtered log reads inside the root rpcd plugin

## Security-relevant changes

Renderers, the rpcd plugin, shell helpers, and the release pipeline all sit on a
trust boundary. Read [Security model](security-model.md) before changing them,
and report vulnerabilities privately per [`../../SECURITY.md`](../../SECURITY.md)
rather than opening an issue.

Package README: [`../../openwrt-feed/luci-app-fwlive/README.md`](../../openwrt-feed/luci-app-fwlive/README.md)

## Documentation

| Audience | Update |
|----------|--------|
| End user | [`../user/`](../user/README.md) |
| Developer | [`../developer/`](../developer/README.md) + deep refs in `docs/` |
| Both | Root [`README.md`](../../README.md) |
| Screenshots | `node scripts/capture-fwlive-screenshots.mjs` — see [`../user/assets/capture-screenshots.md`](../user/assets/capture-screenshots.md) |

Keep user docs free of QEMU/SDK detail; keep developer docs free of marketing language.

### Single source of truth

Every rule has exactly one **owner** document. Everything else links to it
instead of restating it. A stale copy of a rule is worse than no copy — an
inverted claim about output encoding survived in `architecture.md` long enough
to be built against (#137).

| Owner | Rules it owns |
|-------|---------------|
| [security-model.md](security-model.md) | Trust boundaries, output encoding, untrusted inputs, ACL scope, supply-chain surface |
| [security-review.md](security-review.md) | Review state — surface coverage, proof class per control, open findings, accepted residuals |
| [test-approach.md](test-approach.md) | Defect-driven test selection, evidence states, fidelity levels, and coverage-review criteria |
| [contributing.md](contributing.md) | Contributor workflow, parser sync / codegen, package and version rules, tabs in shell and shipped JS, documentation conventions (not the agent PR gate — see pr-cycle.md) |
| [build-and-test.md](build-and-test.md) | Commands, what each gate covers, test caveats |
| [architecture.md](architecture.md) | Module split, data path, design rationale |
| [pr-cycle.md](pr-cycle.md) | Issue triage, independent risk-tiered PR reviews, finding disposition, and merge gate |
| [upstream-openwrt.md](upstream-openwrt.md) | Cut into `openwrt/luci`, FormalityCheck, `.pot`/Weblate, dual-track feed |
| [coderabbit.md](coderabbit.md) | CodeRabbit draft/Ready behavior, rate limits, round completion protocol |
| [issue-authoring.md](issue-authoring.md) | Review findings filed as issues — body skeleton, policy, optional label hints, example; implementation issues stay free-form |
| `.cursor/skills/security-audit/SKILL.md` | Audit procedure and re-verification commands |
| [`../../CHANGELOG.md`](../../CHANGELOG.md) | Release history — a record, never a rule source |

When a rule changes, edit its owner. If the edit forces prose changes in a second
file, that second copy is drift — consolidate it.

**Restating is allowed in exactly these forms:**

| Allowed | Shape |
|---------|-------|
| Imperative at the point of action | One sentence where the work happens (e.g. the `log.read` warning beside the ACL grant list). No rationale, no mechanics, no examples |
| Router entry | A rule named in one line plus a link — [`../../AGENTS.md`](../../AGENTS.md) |
| Check command | The procedure that needs a fact may own *how* to make sure that fact holds |

Everything else stays single-sourced: rationale, code samples, upstream
behaviour, threat descriptions, and multi-step procedures. If a restatement
needs a "because", it belongs in the owner document.

## Before publishing

[`../github-publish-checklist.md`](../github-publish-checklist.md)

## Backlog (not MVP)

Stages 6–7: DNS hover, digest/SSE — see [ROADMAP.md](../ROADMAP.md).
