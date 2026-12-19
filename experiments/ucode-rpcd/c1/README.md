# C1 executable dispatcher lab (#1662, #1663)

This directory is outside the feed. No package installs these files. Keep the
legacy implementation as a recovery baseline until qualification. Do not copy
these files to a live router.

## Process and trust boundaries

rpcd starts the fixed launcher. It checks the ABI and guard and applies the
status memory limit. Both exec transitions retain the original PID. The
compiled guard checks its parent, sets the existing read-method death signal
and executes the ucode dispatcher. The lab uses the guard's existing
`fwlive.sh` pathname for the ucode shebang. There is no stock companion.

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
across rpcd stop. They run after the worker trace is removed. Repeat
these checks on the final packages before treating the lifetime and
cancellation requirements as qualified.

## Replay

From this directory, run `UCODE_BIN=/absolute/path/to/ucode ./test.sh`
with jq and the host ucode build with fs. This exercises the schema, unknown
method, invalid input, simulated access checks, window and marker policy.

Use Python with pexpect, mkfs.ext4 and QEMU as for
`scripts/qemu-installed-native-smoke.py`. The x86 host needs KVM. Use the
archived private #1665 renamed pair, its signed index and public verification
key, the matching base index and resolver, and the pinned raw 25.12.5 image.
The two manifests identify exact inputs. A rebuilt index has different bytes.

```sh
python3 smoke.py x86_64 "$X86_IMAGE" "$X86_BASE" "$FEED" "$NEW_RESULTS"
python3 smoke.py aarch64_generic "$ARM_IMAGE" "$ARM_BASE" "$FEED" "$OTHER_RESULTS"
```

The runner reuses the networkless boot and optional test branch, which allows
installation of the required library. The disposable guest verifies packages
before overlaying reviewed source from the read-only fixture. The signature
covers the archived packages only. The results manifest also records the
overlay and guest driver. Status is verified by its reply, poll by its filter
child and reply. The missing rules reader probe checks the executable exit
directly. Keep serial output private.

This is functional evidence only. Registration failures, cancellation and
slot lifetime under load, malformed-input parity at each transport, packaged
export and the proposed #1667 budgets still need separate qualification.
