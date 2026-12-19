# Testing the installed C1 pair

The private OpenWrt 25.12.5 build combines `luci-app-fwlive` 0.1.67-r1
and `luci-lib-fwlive` 1-r6. These are the packages from the
[poll comparison](poll.md). Use the [x86](pair-x86.sha256) and
[ARM](pair-arm.sha256) manifests to identify the archived inputs. They
include the SHA-256 of the disposable public key file and signed index.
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
app APK with one byte appended. The submitted driver stayed unchanged. Both C1 modes gained
progress messages for component checks. They print the phase and a
fixed component name.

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
unknown. Before promotion, compare local session availability and HTTP
login with the same preceding workload on both builds. Record transport
status and timing without logging credentials. Keep the retry limit.

These checks do not measure performance or establish upgrade, reboot or
forwarding behavior. The two [poll exceptions](poll.md#matched-medians)
remain open.
