# Developer guide

Documentation for **building, testing, and extending** `luci-app-fwlive` and the fwlive repository.

## Start here

Use the [maintainer guide](../../MAINTAINERS.md) to locate the code for a change.
For a first change, [select a local check](build-and-test.md#select-a-check).
See the [maintainability plan](maintainability.md) for the work tracked in #1753.

| Step | Guide |
|------|-------|
| 1 | [Environment setup](environment.md) — Linux x86_64 host, Docker SDK, QEMU |
| 2 | [Architecture](architecture.md) — modules, data path, design choices |
| 3 | [Build & test](build-and-test.md) — SDK matrix, validation, smoke scripts |
| 4 | [Contributing](contributing.md) — parser sync, acceptance criteria, workflow |
| 5 | [Security model](security-model.md) — trust boundaries, invariants, audit procedure |

## Repository map

Use the [repository inventory](repository-inventory.md) before moving sources, tests or tools.
It maps experiment consumers and [decision and security evidence](repository-inventory.md#where-to-look-for-decisions).

| Path | Role |
|------|------|
| [`openwrt-feed/luci-app-fwlive/`](../../openwrt-feed/luci-app-fwlive/) | Shipped OpenWrt package |
| [`native/`](../../native/) | Submitted dispatcher, WAN policy and recovery inputs |
| [`experiments/ucode-rpcd/c1/`](../../experiments/ucode-rpcd/c1/) | Submitted launcher, loader and access checks |
| [`openwrt-feed/fwlive-poll-runtime/`](../../openwrt-feed/fwlive-poll-runtime/) | Runtime sources shared with the LuCI library |
| [`core/fwlive-log.js`](../../core/fwlive-log.js) | Parser source of truth (Node tests + CLI) |
| [`openwrt-feed/.../fwlive/log.js`](../../openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js) | LuCI copy — must stay in sync |
| [`tests/`](../../tests/) | Host tests, browser harness and regression fixtures |
| [`scripts/`](../../scripts/) | SDK driver, QEMU lab, install, smoke |
| [`lab/`](../../lab/) | QEMU images and console logs |

## Deep-dive references

### Plan

| Topic | Document |
|-------|----------|
| Architecture assessment and performance baseline | [v0.1.75 maintenance decisions](architecture-assessment.md) |
| UI design target & OPNsense parity | [`../fwlive-ui-design-target.md`](../fwlive-ui-design-target.md) |
| Roadmap & development plan | [`../ROADMAP.md`](../ROADMAP.md) |
| Acceptance criteria | [`../fwlive-acceptance.md`](../fwlive-acceptance.md) |
| Agent orientation (invariants, commands) | [`../../AGENTS.md`](../../AGENTS.md) |

### Build

| Topic | Document |
|-------|----------|
| Event schema | [`../openwrt-fwlive-schema.md`](../openwrt-fwlive-schema.md) |
| SDK version matrix | [`../sdk-build-matrix.md`](../sdk-build-matrix.md) |
| Feed layout (no submodule split) | [architecture.md § Feed layout decision](architecture.md#feed-layout-decision) |

### Validate

| Topic | Document |
|-------|----------|
| Test approach and coverage decisions | [test-approach.md](test-approach.md) |
| App and library compatibility coverage | [M36 host audit](../evidence/issue-1759-compatibility.md) |
| Validation matrix | [`../validation-matrix.md`](../validation-matrix.md) |
| QEMU lab (x86 + armsr) | [qemu-lab.md](qemu-lab.md) |

### Secure

| Topic | Document |
|-------|----------|
| Trust boundaries & security invariants | [security-model.md](security-model.md) |
| Z3 verification (host/CI; #120/#121) | [z3-verification.md](z3-verification.md) |
| Security review state (coverage, proofs, open findings) | [security-review.md](security-review.md) |

### Publish

| Topic | Document |
|-------|----------|
| Backup responsibilities and release handoff | [Maintainer handoff](maintenance-handoff.md) |
| Publish checklist | [`../github-publish-checklist.md`](../github-publish-checklist.md) |
| Issue and PR review tiers, findings, and merge gate | [pr-cycle.md](pr-cycle.md) |
| Review findings filed as issues | [issue-authoring.md](issue-authoring.md) |
| Upstream to `openwrt/luci` (see [Maintenance model](upstream-openwrt.md#maintenance-model)) | [upstream-openwrt.md](upstream-openwrt.md) |
| CodeRabbit protocol | [coderabbit.md](coderabbit.md) |

## User documentation

Installing on a router without building from source: **[User guide](../user/README.md)**.
