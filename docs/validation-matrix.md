# Validation matrix (versions × architectures)

The validation scripts use the same procedure as the original
end-to-end test on OpenWrt 23.05.5 for x86.

Use [PR checks and sign-off](developer/pr-cycle.md#pr-checks-and-sign-off)
to identify which jobs ran for a particular change. This matrix describes
the available validation procedures.

## Principles

1. Start with the parser and script checks in `validate-baseline.sh`.
2. Build all versions. For OpenWrt 25.12, the published configuration builds a runtime APK for each SDK target.
3. Run `smoke-x86` on x86 KVM for each version with a lab image.
4. Run the same tests separately on armsr. Boot time with TCG is approximately 15 to 30 minutes.
5. For each OpenWrt 25.12 guest, install the app and the runtime for that architecture from the signed feed.

## Matrix

| OpenWrt | Release patch | SDK image tag | QEMU lab |
|---------|---------------|---------------|----------|
| **snapshot** | *(latest)* | `armsr-armv8` / `x86-64` | **build only** (minimal image, no LuCI) |
| **25.12** | 25.12.5 | `*-25.12.5` | x86 + armsr |
| **24.10** | 24.10.8 | `*-24.10.8` | x86 + armsr |
| **23.05** | 23.05.5 | `*-23.05.5` | x86 + armsr |

The project no longer builds or publishes packages for **21.02** or **22.03**.
Refer to [supported releases](supported-releases.md) for historical lab notes.

| QEMU target | Script | Boot |
|-------------|--------|------|
| **x86** (default) | `run-openwrt-x86-qemu.sh` | KVM, ~1–2 min |
| **armsr** | `run-openwrt-armsr-armv8-qemu.sh` | TCG, ~15–30 min |

## Commands

Select the commands for your target. The `build`, `build-full` and
`smoke-x86` commands in `validate-openwrt-all.sh` include the baseline
checks. For a single version, select one of the examples in step 4.

```sh
# 1. Always run first
./scripts/validate-baseline.sh

# 2. Build (see sdk-build-matrix.md for full details)
./scripts/docker-sdk.sh build --target x86-64 --version 24.10

# 3. Fast smoke: each version on x86 KVM (sequential — stops QEMU between runs)
./scripts/validate-openwrt-all.sh smoke-x86

# 4. Single cell
./scripts/validate-openwrt.sh --version 24.10
./scripts/validate-openwrt.sh --version 25.12 --qemu-target armsr
./scripts/validate-openwrt.sh --version 23.05 --skip-build   # ipk already built

# 5. List cells
./scripts/validate-openwrt-all.sh list
```

For compatibility, `./scripts/validate-openwrt-23.05.sh` calls
`validate-openwrt.sh --version 23.05`.

## Installed 25.12 RPC qualification

The OpenWrt 25.12.5 test uses signed indexes to install packages offline
on x86-64 and ARM64. It calls all six RPC methods through HTTP with a LuCI
session. It confirms worker selection with the app alone and with the
matching runtime.

The release feed test validates installation from the published feed on
the configured reference target. Refer to the [installed RPC report](evidence/issue-1623-installed-rpc.md)
for evidence and commands to repeat the tests.

## What each smoke step checks

For one guest, `qemu-smoke-fwlive.sh` covers these items.

- SSH access, OpenWrt release and guest architecture
- `ubus fwlive poll`, `ubus fwlive rules` and `ubus fwlive resolve`
- LuCI static JavaScript and dispatcher access (HTTP 403 for login is acceptable)
- Optional processing of nft ping logs by the parser

For formal compatibility approval on both architectures, do these steps.

1. Start both lab guests with the ports in the table below.
2. Install the package on each guest.
3. Run `scripts/qemu-smoke-matrix.sh`.

The script runs the single-guest test with `--require-log-pipeline` on
both guests. If either guest fails, the script fails. This includes a
failure if `uname -m` differs from the expected value.

| Matrix leg | Expected `uname -m` | SSH | HTTP |
|------------|---------------------|-----|------|
| x86_64 | `x86_64` | 2222 | 8080 |
| armsr-armv8 | `aarch64` | 2223 | 8081 |

These ports match `lab/compose.yml`. For a single guest, the
`run-openwrt-*-qemu.sh` scripts use ports 2222 and 8080 by default
for both architectures.

The armsr/armv8 guest uses TCG and takes much longer to start than the
x86_64 guest. For this reason, the two-guest test is a manual check.
CI does not require it for each pull request. Release approval also
depends on the status of known bugs.

## Phased rollout (recommended)

| Phase | Command | When |
|-------|---------|------|
| A | `validate-baseline.sh` | Every PR / before publish |
| B | `validate-openwrt-all.sh build` | After feed/package changes |
| C | `validate-openwrt.sh --version 24.10` | Reference target |
| D | `validate-openwrt-all.sh smoke-x86` | Before release tag |
| E | `validate-openwrt.sh --version 24.10 --qemu-target armsr` | Production target sign-off |

## Environment

| Variable | Default | Purpose |
|----------|---------|---------|
| `OWRT_VALIDATE_VERSION` | `24.10` | Version key for `validate-openwrt.sh` |
| `OWRT_VALIDATE_QEMU_TARGET` | `x86` | `x86` or `armsr` |
| `OWRT_VALIDATE_SDK_TARGET` | `armsr-armv8` | SDK used to build the package |
| `OWRT_VALIDATE_SSH_WAIT_X86` | `300` | SSH wait (seconds) |
| `OWRT_VALIDATE_SSH_WAIT_ARMSR` | `1800` | SSH wait for TCG (seconds) |

## Measured job times (Phase 5 / #276 + C2 / #240, 2026-09-05)

Use these measurements to estimate the time before a merge. A cold run
starts with a clean checkout and ends when the job passes. A warm run
includes only the smoke test.

The QEMU C2 measurements used a running OpenWrt 24.10.5 x86_64 guest
(`root@127.0.0.1:2222`) with fwlive installed. These historical times
do not measure the current 24.10.8 release.

| Job | Runner | Cold | Warm | Date |
|-----|--------|------|------|------|
| `test-view-mock` (Tier 2, per PR) | GitHub-hosted `ubuntu-latest` | About 25 s for the steps and 28 s for the full job | About 3 s (`npm run test:view`) | 2026-09-05, run 33940847911 |
| Local `test:view` | x86_64 container with cached browsers | Not applicable | About 2 s | 2026-09-05 |
| `qemu-playwright-lab-smoke.sh` | Local x86 lab with running guest | Not applicable | **32 s** for three tests in one Chromium session | 2026-09-05 |
| `qemu-smoke-fwlive.sh` | Local x86 lab with running guest | No measurement | **5 s** | 2026-09-05 |
| Full QEMU smoke test on armsr | No guest in this run | No measurement | — | — |

In the cold `test-view-mock` run, `npm ci` took about 1 second.
Chromium installation took about 21 seconds and the smoke test took
about 3 seconds.

For the next x86 measurement, start with a stopped guest. Measure the
time for `validate-openwrt.sh --version 24.10`. For armsr, measure the
next full run on this host. Include the boot times from the matrix above.

## Z3 full verification timing

The local measurement on 2026-09-09 used commit
`58f76e3bb910605a931f25941314e3bcad4aaa47`. The host had an AMD Ryzen 7
5800X with 16 logical CPUs and 32 GB of RAM. The software versions were
Python 3.14.6 and z3-solver 4.16.0.

```text
/usr/bin/time -f 'elapsed=%e user=%U sys=%S exit=%x' python3 scripts/z3-verify.py --full
elapsed=31.02 user=30.49 sys=0.58 exit=0
```

This measurement applies only to the local host. If a comparable run
takes more than approximately 2 minutes, investigate the cause.
Do not set a CI failure limit without a separate decision.

## Flake history (`test-view-mock` since required)

All 30 recent `fwlive-test.yml` runs from 2026-09-04 to 2026-09-05 passed.
These runs included all branches for phases 1 through 4. No intermittent
browser failures occurred. Under issue #240, section 8, keep this check
mandatory unless new measurements justify a change.

## Playwright consolidation (Wave C2)

Since 2026-09-05, `tests/fwlive-lab-playwright-bundle.mjs` and
`scripts/qemu-playwright-lab-smoke.sh` use one Chromium context.
After one login, the tests run in this sequence.

1. `chip-invert`
2. `proto-ui`
3. `ui-reliability`

You can still run `tests/fwlive-*-smoke.mjs` and `scripts/qemu-*-smoke.sh`
separately. The `theme-tint` test needs a theme change through SSH and
two sessions. The `i18n-spotcheck` test needs a language change. Both
tests stay separate.

The `fwlive-test.yml` workflow excludes the lab bundle. The per-PR test
uses one Playwright file (`tests/fwlive-view-smoke.mjs`) and starts one
browser. It runs the harness server (`scripts/serve-view-harness.mjs`)
in the same process on localhost.

## Related

- [`sdk-build-matrix.md`](sdk-build-matrix.md) — Docker SDK builds
- [`fwlive-acceptance.md`](fwlive-acceptance.md) — acceptance criteria
- [`supported-releases.md`](supported-releases.md) — per-release lab notes (21.02 / 22.03 / 23.05)
