# Testing the installed C1 pair

The private OpenWrt 25.12.5 build combines `luci-app-fwlive` 0.1.67-r1
and `luci-lib-fwlive` 1-r6. These are the packages from the
[poll comparison](poll.md). Use the [x86](pair-x86.sha256) and
[ARM](pair-arm.sha256) manifests to identify the archived inputs. They
include the SHA-256 of the disposable public key file and signed index.
The pair manifests pin the package inputs only. The runner records the
generated `guest.sh` hash in each result directory’s `SHA256SUMS`.
This exercise makes no claim about public feed signatures.

## Replay

From the repository root, use the [host prerequisites and pinned images](../issue-1623-installed-rpc.md)
and [C1 runner](../../../experiments/ucode-rpcd/c1/README.md#replay).
Point `PAIR` at the directory with `fwlive-feed.rsa.pub` and `25.12/all/`.
The base directories contain the matching base index and resolver APK.
Use new result directories and keep the serial logs private.

```sh
runner=experiments/ucode-rpcd/c1/smoke.py
python3 "$runner" --installed x86_64 "$X86" "$XBASE" "$PAIR" results-x86
python3 "$runner" --installed aarch64_generic "$ARM" "$ABASE" "$PAIR" results-arm
```

The runner checks the image and staged files against the pins before boot.
Each guest gets a read-only fixture, a fresh writable disk layer and no NIC.
The shared driver calls its install branch `optional`. In this mode it requests
only the app. The signed package metadata requires the library, which pulls
in the resolver. The guest checks the actual versions, loader, ABI marker,
guard and matching poll fingerprints before exercising the backend.

## Host checks

With the lab APK tool, `apk verify` accepted the signed index with the
pinned key and rejected it with an empty key directory. Regenerating an
unsigned index with `apk mkndx` over the archived APKs gave identical
`packages` arrays from `apk adbdump --format json`, including the hashes
of all four records. The fourth APK is the separate Spanish translation
(`luci-i18n-fwlive-es-0.261219.62701-noarch.apk`, SHA-256
`f2f1dc333a86bbd16eea96981a30b9e6c73c2d3d98ba3c52f5d8b6f6e365626c`).
The smoke test stages only the app and the target library from that feed.

Manual staging checks on both targets rejected the 1-r5 feed and an
app APK with one byte appended. The pinned base driver stayed unchanged.
Both C1 modes gained progress messages with the phase and a fixed
component name. All three generated profiles now wait for the session
object before login.

## Functional observations

The first x86 KVM run exited 1 after the ABI repair and before the
guard check reported completion. The serial log cannot identify the
failing assertion. ARM64 and a separate x86 software-emulated run passed
with this driver (SHA-256 `729a96ce4a33395cd9db99641bf8837d24bdf3cdc9dc749b6a6318f1b19096dc`).

With the phase messages (SHA-256 `b60415c15d1bce1704211895a6e51fd1cd375bbcc296cc2e4a6ccf7c64456f19`),
both x86 Q35 KVM and ARM64 passed the full functional run.
Keep the initial failure open. The observations below describe completed
runs only.

- The [installed checks](../../../experiments/ucode-rpcd/c1/installed.inc)
  verified regular files and modes before instrumentation. The fixture
  contained no replacement C1 sources. Later probes temporarily trace child
  processes, remove components and hold workers inside the disposable guest.
- The [transport checks](../../developer/ucode-rpc-validation.md#c1-transport-checks)
  exercised direct calls, ubus and HTTP. Poll required both grants.
  Read-only sessions could not enable or disable WAN logging. Five methods
  had child traces. In-process status was checked by its response.
- The [lifetime checks](../../developer/ucode-rpc-validation.md#c1-worker-lifetime)
  observed saturation, cleanup, slot reuse and recovery in both pools.
  A committed WAN change completed one reload across rpcd stop. A fresh
  disable restored the mask and nft rules.
- The [component checks](../../developer/ucode-rpc-validation.md#c1-component-failures)
  covered missing poll and peer components, ABI and guard loss, restart
  and restored registration. Removing the app also removed the library.
  The guest checked configuration and APK world against the baseline.

## Restart diagnostics

Two additional manual x86 KVM probes used fresh overlays and the same
five-attempt login helper. They recorded attempt numbers, availability
of the session object and rpcd process counts on failure. They never
logged credentials or session IDs.

1. Repeat the ABI and guard removal and repair loop up to four times
   after the full C1 workload. The second cycle stopped after rpcd
   restarted without the guard. All five HTTP login attempts failed.
   The first saw no rpcd process. The last four saw one rpcd process
   and the session object. This prevented the absent-object assertion.
2. On the base image, skip package installation and run only the test
   login setup followed by 16 rpcd restarts and fresh reader logins.
   Twelve first attempts across setup and restarts failed with no
   session object visible. All logins recovered within the helper limit.

The plain control lacks the preceding workload and component changes.
It shows that early attempts can fail during startup. It cannot explain
the exhausted login attempts or prove that C1 caused them. The diagnostic
failure is consistent with the initial KVM exit, whose precise stage is
unknown.

### Matched login checks

Six fresh x86 Q35 KVM guests ran the same transport, authorization,
worker and WAN checks, followed by 16 rpcd restarts per guest. Three
started paired local ubus and HTTP logins immediately. Three waited
until the session object appeared in a bounded listing loop. The third
guest in each group alternated removing and restoring the C1 guard.
Two pilot boots ended early because the guest rejected fractional
shell sleeps. All six comparison boots used the corrected observer.

| Build and guard | Immediate HTTP misses | Immediate local misses | Misses after registration, either path |
|---|---:|---:|---:|
| Submitted | 15/16 | 16/16 | 0/16 |
| C1 intact | 14/16 | 16/16 | 0/16 |
| C1 removed | 8/8 | 8/8 | 0/8 |
| C1 restored | 4/8 | 7/8 | 0/8 |

Counts refer to first attempts. All 41 immediate HTTP misses returned
JSON-RPC −32000 with local exit 4. All recovered on attempt two.
The observer first saw the session object 20–60 ms after restart
began. This includes sampling delay. The common workload excluded the
C1-only saturation and interruption checks. A separate full C1 replay
completed four cycles of ABI and guard removal and repair.

### Bounded login check

The [generated login helper](../../../experiments/ucode-rpcd/c1/session.inc)
uses `ubus -t 3 wait_for session` once before the five-attempt loop.
It deliberately permits an absent fwlive object. A registration failure
stops login before HTTP. After an HTTP login failure, a separate probe
waits up to one second to report session visibility on stderr. The five
HTTP attempts, request timeouts and backoff schedule stay unchanged.

The updated driver passed on the submitted x86 pair and on installed
C1 under x86 KVM and ARM64. The installed script had SHA-256
`ba5ae6370bb9e70a8e6e4caa8ff627af1c7fd74ec2722494ccb611e2297c29bc`.
A separate manual KVM replay repeated the ABI and guard cycle four
times. None of these runs reported an HTTP login retry.

A manual negative probe issued stop immediately after restart. Its
absence assertion failed because the session object reappeared. The
stubbed HTTP call failed five times as designed. With the preceding
restart removed and rpcd stopped, the wait failed after 3.01 seconds
without reaching the HTTP stub.

The earlier five-attempt failure remains unexplained. Early registration
misses alone cannot account for the attempts that failed with a visible
session object. Keep this exception open before promotion.

These checks do not measure performance or establish upgrade, reboot or
forwarding behavior. The two [poll exceptions](poll.md#matched-medians)
remain open.

## Service recovery

Use the [replay inputs](#replay) and new private results directories.
Add `--services` to both `--installed` commands. The
[service probe](../../../experiments/ucode-rpcd/c1/services.inc)
runs after guard repair and before package removal.
It keeps the same rpcd process and authenticated reader session.
The [lifetime checks](../../developer/ucode-rpc-validation.md#c1-worker-lifetime)
separately exercise rpcd interruption.

Both pilots stopped during the DNS check. A separate x86 probe showed
that `pidof dnsmasq` listed both the daemon and its jail supervisor.
The corrected fixture selects exactly one matching executable.
It checks the PID and start time before sending signals.
It allows one second to observe each pause and resume.

On 2026-12-19 the corrected checks passed on x86 Q35 KVM with 128 MiB
and ARM64 Cortex-A57 TCG with 512 MiB. Each guest used one vCPU.
Both runs restored the guest configuration and APK world after removal.
The generated guest script had SHA-256
`d78f6a3e43dcc00f2e847fb4e1889678084c63272871311b9ee72297e247e4f0`.

| Fault in the disposable guest | Observed result and recovery |
|---|---|
| Bind a command over nft that emits one rule and exits 1. | Rules reports `no_backend` and backend `unknown`. It retains the UCI label `Allow-Ping` and drops both spellings of the partial label. Unmounting restores the nft hash and backend. |
| Pause dnsmasq during a loopback PTR query. | The address has an empty name. The same query returns localhost before and after the pause. |
| Pause logd, start a 50-row Poll and resume logd after two seconds. | The successful read produces hot feedback. Resolve returns empty names and `disabled` set to `load`. |
| Pause logd again until the next Poll fails. | Poll reports `log_read_failed`, no rows, zero received messages and no effective limit. The hot feedback file stays byte-identical. |
| Resume logd and emit a fresh firewall marker. | Three requests for 2,000 rows all include the marker. The first reports shedding at 50 rows. The second clears shedding at 50. The third increases the limit. PTR succeeds again. |

At each checkpoint, both slots in each pool must accept a lock on the
original inode. The fixture compares rpcd identity and slot device and
inode numbers with the initial snapshot. These checks establish slot
availability. They do not track every descendant or measure service latency.
The earlier restart and Poll exceptions remain open.
