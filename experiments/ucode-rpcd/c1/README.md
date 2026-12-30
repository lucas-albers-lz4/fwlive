# C1 executable dispatcher lab (#1662, #1663)

The [private native cut](../../../docs/developer/upstream-openwrt.md#complete-c1-files-in-the-private-cut)
selects five files from this directory by default. The shell comparison adds
`dispatcher.uc` and `wan.sh`. See the [source inventory](../../../docs/developer/repository-inventory.md#sources-of-the-submitted-pair).
The public feed does not install these files. Keep the proven recovery implementation until qualification.
Use only disposable guests for the tests below.

## Process and trust boundaries

rpcd starts the fixed launcher. It checks the ABI and guard and applies the
status memory limit. Both exec transitions retain the original PID. The
compiled guard checks its parent, sets the existing read-method death signal
and executes the ucode dispatcher. The native package compiles the
guard for `fwlive.uc`. Only the archived overlay lab aliases that name to
the older guard's `fwlive.sh` entry. It loads the method table
from `dispatcher.uc` in that process. If the module or a static import
cannot load, discovery emits `{}` and calls fail without a reply. There is no stock companion.

- Poll reads at most 128 KiB plus one byte, checks both grants against the
  supplied session and passes the bounded window to the existing owner in
  process. No request argument supplies a command or path. Two private lock
  slots limit concurrent owners. A marker mismatch and a missing poll worker give
  different errors. A worker that starts is never retried by the dispatcher.
- Rules and resolve share a separate two-slot pool. Only fixed reader paths
  reach popen. Resolve keeps stdin and checks adaptive shedding. A missing
  reader gives exit 124 for rules or resolve_unavailable for PTR.
- Status loads the installed worker in process. The two writes invoke the
  installed WAN transaction through a fixed adapter with enable or disable.
  Preflight and restoration stay with that helper.

The [lifetime probes](../../../docs/developer/ucode-rpc-validation.md#c1-worker-lifetime)
exercise both pools, hot-state PTR suppression and a WAN reload held
across rpcd stop. They run after the worker trace is removed. Use
`--installed` to repeat the probes with the packaged dispatcher.

## Replay

From this directory, run `UCODE_BIN=/absolute/path/to/ucode ./test.sh`
with jq and the host ucode build with fs. This exercises the schema, unknown
method, invalid input, simulated access checks, window and marker policy.
Set `UCODE_MODULE_DIR` if fs is outside the default module path.
PR CI runs this suite in `native-host` with the pinned interpreter.

Use Python with pexpect, mkfs.ext4 and QEMU as for
`scripts/qemu-installed-native-smoke.py`. The x86 default needs KVM. Use `--tcg` for
software-emulated x86 functional checks only. For the default overlay use the
archived private #1665 renamed pair, its signed index and public verification
key, the matching base index and resolver, and the pinned raw 25.12.5 image.
The two manifests identify exact inputs. A rebuilt index has different bytes.

```sh
python3 smoke.py x86_64 "$X86_IMAGE" "$X86_BASE" "$FEED" "$NEW_RESULTS"
python3 smoke.py aarch64_generic "$ARM_IMAGE" "$ARM_BASE" "$FEED" "$OTHER_RESULTS"
```

For the [installed C1 checks](../../../docs/evidence/issue-1667/installed.md),
add `--installed`, point `FEED` at the archived #1667 private 1-r6 feed
and choose fresh result directories. Only the default mode stages the
seven source files. All C1 modes exercise missing components.

For the [fallback comparison](../../../docs/developer/ucode-rpc-validation.md#installed-fallback-comparison),
use `--public` with the archived public v0.1.67 feed. This runs standalone
and optional-runtime guests. Use `--skew` with `--installed` or `--rebuilt`
to test present but incorrect Poll fingerprints in a separate C1 guest.

For the [#1685 rebuild](../../../docs/evidence/issue-1667/rebuilt.md),
use `--rebuilt` with its private feed in either `smoke.py` or `migration.py`.
It shares version strings with the archived installed pair. The runner
checks distinct package, index and key hashes. The smoke also checks the
installed launcher before exercising the corrected discovery response.

Add `--services` to `--installed` or `--rebuilt` for the
[service recovery checks](../../../docs/evidence/issue-1667/installed.md#service-recovery).
This adds the temporary nft command and daemon pauses.
The probes keep rpcd and one authenticated reader session running.

To compare with the submitted build, use the same invocation with
`--submitted`, the private #1662 feed and another new result directory.
The runner checks the original guest driver and package inputs against
the [x86](../../../docs/evidence/issue-1662/smoke-x86.sha256) or
[ARM](../../../docs/evidence/issue-1662/smoke-arm.sha256) reference manifest
before inserting the common transport probes. It leaves those packages
unmodified apart from temporary instrumentation in the guest.

All profiles [wait for session registration](../../../docs/evidence/issue-1667/installed.md#bounded-login-check)
before starting the HTTP login attempts. The missing-guard check still
requires the fwlive object to disappear. The source overlay and rebuilt pair expect
`{}\n` on a refused list, so rpcd can finish discovery without registering
any methods. The archived installed pair expects its original zero bytes.
All C1 profiles must exit 125 and keep calls silent. Registration failures and HTTP
login failures have separate diagnostics.

The runner reuses the networkless boot and optional test branch, which allows
installation of the required library. The disposable guest verifies packages
before applying any instrumentation. The signed index covers the archived
packages only. The results manifest also records the
guest driver and any overlay. Status is verified by its reply, poll by its filter
child and reply. The [transport matrix](../../../docs/developer/ucode-rpc-validation.md#c1-transport-checks)
distinguishes direct, local bus and HTTP replies. Keep serial output private.

These are functional checks. See the separate [poll comparison and limitations](../../../docs/evidence/issue-1667/poll.md).
