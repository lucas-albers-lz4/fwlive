# AGENTS.md

Shipped surface: `openwrt-feed/luci-app-fwlive/`. Rules live in the linked owner — edit that file, not this one. Ownership: [contributing.md § Single source of truth](docs/developer/contributing.md#single-source-of-truth).

- Untrusted values (logs, hostnames, URL-hash, UCI) MUST reach the DOM as text nodes, never an HTML sink. [security-model.md](docs/developer/security-model.md)
- `CLASSIFY_SPEC` MUST be edited in `core/` **and** the LuCI mirror, then `./scripts/gen-all.sh`. Do not hand-edit the shell classifier or `css.js`. `gen-luci-wrapper.js` is a gate: it reports drift and will not fix it.
- The fwlive ACL MUST NOT grant `ubus log.read`. Polling requires a separate system-log grant. Keep read/write ACL scopes separate.
- `PKG_VERSION` MUST match `APP_VERSION` (bump both in lockstep; see [release.md](docs/release.md)).
- Renderer tests do not render — a green run is not XSS proof. [build-and-test.md](docs/developer/build-and-test.md)
- rpcd / ACL / shell helpers / release pipeline: update [security-review.md](docs/developer/security-review.md) in the same PR; audit via `.cursor/skills/security-audit` (see Multi-model pass and the surface steps).
- Releases: bump `PKG_VERSION`/`APP_VERSION` and fold CHANGELOG. Complete [ucode sign-off](docs/release.md#ucode-sign-off-before-tagging) and the rest of the [release procedure](docs/release.md) before tagging `v0.1.N`.
- Vulnerabilities go to a private advisory ([SECURITY.md](SECURITY.md)), not a public issue.
- Issues require scope triage; every PR requires an independent review of its final head. Review depth follows risk; Luna, Grok, Bugbot, and CodeRabbit are preferred when available, with documented reviewer fallbacks. [pr-cycle.md](docs/developer/pr-cycle.md)
- For elevated-risk PRs, use CodeRabbit as a second reviewer when configured and available; otherwise document the fallback reviewer. For any CodeRabbit review that is required or requested, check quota, wait for its round, batch fixes, and review the resulting head before merge. [coderabbit.md](docs/developer/coderabbit.md)
- Upstream into `openwrt/luci`: cut with `./scripts/upstream-cut.sh`, FormalityCheck commit, `.pot` only first; CodeRabbit comments stay on fwlive — apply code only. [upstream-openwrt.md](docs/developer/upstream-openwrt.md)
- Cross-repo auto-close trap: never pair a GitHub closing keyword (`fix`/`fixes`/`closes`/`resolves`/…) with `owner/repo#N` (or a github.com URL) in **any** fwlive PR title, body, or commit text — that closes the foreign PR (hit by #255 squash on openwrt/luci#8992). Use `Refs owner/repo#N` only. [Upstream merge safety](docs/developer/upstream-openwrt.md#upstream-merge-safety). Reply≠resolve and CI `action_required`: [Review waves](docs/developer/upstream-openwrt.md#review-waves-after-luci-pr-is-open).
- Tabs in shell and shipped JS. Workflow: [contributing.md](docs/developer/contributing.md). Commands: [contributing.md § Tabs (shell + shipped JS)](docs/developer/contributing.md#tabs-shell--shipped-js).
- Review findings filed as issues: [issue-authoring.md](docs/developer/issue-authoring.md).
