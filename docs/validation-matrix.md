# Validation matrix (versions × architectures)

End-to-end validation reuses the flow proven on **23.05.5 x86** — generalized into shared scripts.

## Principles

1. **Baseline first** — parser tests + script sanity (`validate-baseline.sh`).
2. **Build all versions**. The published 25.12 split profile builds both SDK targets. Each runtime APK matches its target.
3. **Smoke on x86 KVM** — fast loop per version (`smoke-x86`).
4. **Smoke armsr separately** — same scripts, longer TCG boot (~15–30 min).
5. **Check both 25.12 runtime builds**. Use the signed app and runtime pair in the matching guest architecture.

## Matrix

| OpenWrt | Release patch | SDK image tag | QEMU lab |
|---------|---------------|---------------|----------|
| **snapshot** | *(latest)* | `armsr-armv8` / `x86-64` | **build only** (minimal image, no LuCI) |
| **25.12** | 25.12.5 | `*-25.12.5` | x86 + armsr |
| **24.10** | 24.10.8 | `*-24.10.8` | x86 + armsr |
| **23.05** | 23.05.5 | `*-23.05.5` | x86 + armsr |

Legacy **21.02** / **22.03** are out of the active build/publish matrix; see [supported-releases.md](supported-releases.md) for historical lab notes.

| QEMU target | Script | Boot |
|-------------|--------|------|
| **x86** (default) | `run-openwrt-x86-qemu.sh` | KVM, ~1–2 min |
| **armsr** | `run-openwrt-armsr-armv8-qemu.sh` | TCG, ~15–30 min |

## Commands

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

Back-compat: `./scripts/validate-openwrt-23.05.sh` → `validate-openwrt.sh --version 23.05`.

## Installed 25.12 RPC qualification

The signed-package harness checks all six RPC worker selections over authenticated HTTP on OpenWrt 25.12.5 x86-64 and ARM64. It covers a standalone app install and an app install with the matching runtime. The release feed smoke checks the published install on its configured reference cell. [Signed-package evidence and rerun commands](evidence/issue-1623-installed-rpc.md)

## What each smoke step checks

Via `qemu-smoke-fwlive.sh`:

A formal two-architecture compatibility sign-off requires running both lab
architectures with `scripts/qemu-smoke-matrix.sh` after starting and installing
the package in each guest. This technical matrix sign-off is distinct from
release approval based on known-bug status. The wrapper keeps the existing
single-guest smoke unchanged and fails if either guest fails, including when
`uname -m` does not match the leg (`x86_64` vs `aarch64`). x86_64 is the fast
lab path; armsr/armv8 runs under TCG and is substantially slower, so the
two-architecture check is manual compatibility validation rather than a
required pull-request CI job.

| Matrix leg | Expected `uname -m` | SSH | HTTP |
|------------|---------------------|-----|------|
| x86_64 | `x86_64` | 2222 | 8080 |
| armsr-armv8 | `aarch64` | 2223 | 8081 |

Single-guest `run-openwrt-*-qemu.sh` still defaults both architectures to
2222/8080. Dual-guest ports above match `lab/compose.yml`.

- SSH, OpenWrt release, guest arch
- `ubus fwlive poll`, `ubus fwlive rules`, `ubus fwlive resolve`
- LuCI static JS + dispatcher (HTTP 403 login = OK)
- Optional nft ping log → parser pipeline

## Phased rollout (recommended)

| Phase | Command | When |
|-------|---------|------|
| A | `validate-baseline.sh` | Every PR / before publish |
| B | `validate-openwrt-all.sh build` | After feed/package changes |
| C | `validate-openwrt.sh --version 24.10` | Known-good reference cell |
| D | `validate-openwrt-all.sh smoke-x86` | Before release tag |
| E | `validate-openwrt.sh --version 24.10 --qemu-target armsr` | Production target sign-off |

## Environment

| Variable | Default | Purpose |
|----------|---------|---------|
| `OWRT_VALIDATE_VERSION` | `24.10` | Version key for `validate-openwrt.sh` |
| `OWRT_VALIDATE_QEMU_TARGET` | `x86` | `x86` or `armsr` |
| `OWRT_VALIDATE_SDK_TARGET` | `armsr-armv8` | SDK used to build the package |
| `OWRT_VALIDATE_SSH_WAIT_X86` | `300` | SSH wait (seconds) |
| `OWRT_VALIDATE_SSH_WAIT_ARMSR` | `1800` | SSH wait for TCG |

## Measured job times (Phase 5 / #276 + C2 / #240, 2026-09-05)

Merge-latency decisions rest on these numbers, not tribal estimates.
Cold = clean checkout through green; warm = smoke binary only.
QEMU C2 numbers are from a **pre-booted** 24.10.5 x86_64 guest
(`root@127.0.0.1:2222`, fwlive already installed). That guest predates the
validated **24.10.8** pin; treat the row as a historical merge-latency
reference, not a measurement on the current pin.

| Job | Runner | Cold | Warm | Date |
|-----|--------|------|------|------|
| `test-view-mock` (Tier-2, required) | `ubuntu-latest` GH-hosted | ~25 s (`npm ci` ~1 s + Chromium install ~21 s + smoke ~3 s; job ~28 s end-to-end) | ~3 s (`npm run test:view`) | 2026-09-05, run 33940847911 |
| `test:view` local | x86_64 container, cached browsers | n/a (browsers pre-seeded) | ~2 s | 2026-09-05 |
| QEMU x86 Playwright lab bundle (`qemu-playwright-lab-smoke.sh`) | local x86 lab, guest already up | n/a (needs a booted guest + fwlive) | **32 s** (one Chromium; chip-invert + proto-ui + ui-reliability) | 2026-09-05 |
| QEMU x86 `qemu-smoke-fwlive.sh` | local x86 lab, guest already up | unmeasured (add KVM boot ~1–2 min per matrix above); next measurement: time `validate-openwrt.sh --version 24.10` from a stopped guest | **5 s** | 2026-09-05 |
| QEMU armsr full smoke | — | unmeasured (TCG boot ~15–30 min per matrix above); next measurement: when an armsr cell is next run on this host | — | no armsr guest this pass |

QEMU boot-inclusive and armsr rows stay unmeasured until those cells run.

## Z3 full verification timing

Measured locally on 2026-09-09 at commit
`58f76e3bb910605a931f25941314e3bcad4aaa47` (AMD Ryzen 7 5800X, 16 logical
CPUs, 32 GB RAM; Python 3.14.6; z3-solver 4.16.0):

```text
/usr/bin/time -f 'elapsed=%e user=%U sys=%S exit=%x' python3 scripts/z3-verify.py --full
elapsed=31.02 user=30.49 sys=0.58 exit=0
```

This is a host-local reference, not a CI promise. Investigate if a comparable
run exceeds roughly 2 minutes; do not turn that soft budget into a CI failure
without a separate decision.

## Flake history (`test-view-mock` since required)

30/30 green across the 30 most recent `fwlive-test.yml` runs
(2026-09-04 → 2026-09-05, incl. all Phase 1–4 wave branches). Zero
failures attributable to browser flake rather than real failure. Per
#240 §8: no revisit of required-now without numbers to the contrary.

## Playwright consolidation (Wave C2)

**Landed 2026-09-05.** Lab Playwright smokes share one Chromium context
via `tests/fwlive-lab-playwright-bundle.mjs` /
`scripts/qemu-playwright-lab-smoke.sh`. Sequence after one login:
chip-invert → proto-ui → ui-reliability. Individual
`tests/fwlive-*-smoke.mjs` and `scripts/qemu-*-smoke.sh` stay callable.
theme-tint stays separate (SSH theme switch + two sessions).
i18n-spotcheck stays separate (lang switch). Not on `fwlive-test.yml`.

The required path is unchanged: one Playwright file
(`tests/fwlive-view-smoke.mjs`) with one browser launch and one
in-process harness server (`scripts/serve-view-harness.mjs` on
localhost).

## Related

- [`sdk-build-matrix.md`](sdk-build-matrix.md) — Docker SDK builds
- [`fwlive-acceptance.md`](fwlive-acceptance.md) — acceptance criteria
- [`supported-releases.md`](supported-releases.md) — per-release lab notes (21.02 / 22.03 / 23.05)
