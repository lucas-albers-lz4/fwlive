# Native logging status prototype

`fwlive-logging-status-worker.uc` reads firewall zones using a fresh native UCI
cursor, then prints the ten fields in the existing `logging_status` reply.
It runs without subprocesses. It loads the effective firewall package
including saved UCI deltas and reads only the network logger, address, legacy
table, and hardware probes used by the shell. It selects the first qualifying
zone and preserves the ordered candidate list through that match.

Before merging changes to the native status reader or its tests, run both host
suites with Node.js, a native UCI CLI, and a ucode interpreter with `fs` and
`uci` modules. The CLI and ucode module must use the same libuci revision.
A standalone CLI build is described in the
[build and test guide](../../docs/developer/build-and-test.md#formal-models-tlatlc).
Set the optional module path to a pattern passed literally to ucode's `-L` option.
It must find both modules. Without it ucode uses its built-in module paths.
The runner invokes both suites when `FWLIVE_NATIVE_UCI` is set and reports a
skip otherwise. `UCODE_BIN` defaults to `ucode`. Broken configured tools
fail the run. This optional lane does not change the existing logging suite's zero-skips gate.

```sh
export UCODE_BIN=/path/to/ucode
export UCODE_MODULE_DIR='/path/to/modules/*.so'
export FWLIVE_NATIVE_UCI=/path/to/uci
node tests/fwlive-logging-status-package-input.test.js "$UCODE_BIN" -L "$UCODE_MODULE_DIR"
node tests/fwlive-ucode-logging-status.test.js "$UCODE_BIN" -L "$UCODE_MODULE_DIR"
```

Record the tested commit, tool and libuci versions, commands, and passing
results for both suites in the PR's validation evidence. A skipped lane is
not evidence for this pre-merge requirement.

The shell side uses the shipped v0.1.61 implementation with a separate
temporary config, overlay, and saved delta directory. The test requires
`/tmp/.uci/firewall` to be absent because libuci can consult its default delta
path alongside a fixture savedir. The fixtures cover mixed named and anonymous
zone indexing, absent and renamed zones, staged bindings and log bits,
readiness, blockers, legacy-table warnings, and procfs cap behavior. The staged
fixture verifies the config and delta files are unchanged afterward.

On a disposable 25.12.5 x86/64 guest with `ucode-mod-uci` and `ucode-mod-fs`
already present, run the worker from a temporary directory alongside its
module. Compare parsed replies under a stable firewall configuration.

```sh
ubus -t 5 call fwlive logging_status '{}'
LC_ALL=C ucode ./fwlive-logging-status-worker.uc
```

The two replies matched on the guest's existing configuration, including
`@zone[1]`, candidates `["lan","wan"]`, and `ready:true`. The ucode worker
ran standalone. The existing rpcd registration served the shell response.

### Installed RPC source overlay

On the same OpenWrt 25.12.5 x86/64 guest (`r33051-f5dae5ece4`), temporarily
replacing only the installed executable's `logging_status` branch with a
fixed exec of the native worker preserved all six `fwlive` method
signatures. The direct ubus status reply matched all ten stock fields.
The guest ran `luci-app-fwlive-0.1.61-r1` and ucode with its fs and UCI modules
at `2026.01.16~85922056-r2`.

The repository's `scripts/qemu-acl-session-smoke.sh` passed through uhttpd
with the temporary source overlay. The fwlive-only session could call
`logging_status` and was denied raw `log.read`. The session without either
grant was denied `logging_status`. Poll allowed the session with both grants,
returned an app denial with the fwlive grant alone, and was denied at the
HTTP boundary with the log grant alone or neither grant. The unchanged WAN
write methods were exercised by the script. Its checks establish HTTP method
access, while the direct comparison covers the status response.

The smoke restored the rpcd configuration, but its writer cleanup left the
WAN log option disabled. The pre-test firewall bytes were recovered and
verified against their saved SHA-256, then restored and reloaded. The
original plugin bytes and mode, original ACL and configuration hashes,
staged-change checks, direct status and six method signatures were verified
after cleanup. This run used a source overlay on the release APK.

Procfs reads have per-file byte limits. An oversized logger selector counts
as unavailable, an oversized IPv6 inventory requires the IPv6 logger, and
an oversized hardware probe yields the existing unknown-device default of
`weak_device:false`. The native cursor still loads the full effective
firewall package. Large UCI inputs, ambiguous or malformed CLI output, and
changes during a shell call can differ from the single native snapshot.
In particular, the shell may take an eight-zone fallback path after a text
framing or freshness failure. The package candidate preserves the eight-zone
refusal for detected framing and list quoting cases. WAN logging writes,
rollback and reload use the shipped shell path.

## Package candidate

The 25.12 executable RPC entry point replaces itself with the ucode reader
for status calls and sets a 32 MiB virtual memory ceiling before exec. The
reader preflights the effective firewall file and saved delta together at
256 KiB. Refused preflight, failed libuci load, detected input changes or
a JSON reply over 64 KiB now yield the `wan_status_unavailable` blocker
with independent procfs diagnostics (#1719). In this case `wan_log:false`
is a placeholder and the logging state is unknown. Only a completed scan can
report `no_wan_zone`. Earlier APK results below predate this diagnostic.
libuci can silently ignore a saved delta that it cannot open. The metadata
recheck is best effort for root-managed files and uses second-resolution
timestamps. The memory ceiling still applies if a file
grows between checks. Address-space exhaustion can end the RPC without a
structured reply. The ceiling does not bound storage or libuci lock waits.

The shipped modules live under `root/usr/libexec/`. Older feed builds keep
the shell status method at this stage. The package explicitly depends on
`ucode-mod-uci`. The `0.1.61-r2` test build keeps the application version
at 0.1.61 and uses the package revision for upgrade and downgrade tests.

The candidate APK was built from `9e26a5e9ac79a0669effaec8b2971dc24b3f26ed`
using the OpenWrt 25.12.5 x86/64 SDK image at
`sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2`.
The test artifact `luci-app-fwlive-0.1.61-r2.apk` has SHA-256
`132006a2db76cca0dc26046c80dd35e8473517e42db164851b23149f48e4f2f9`.

The native reader and shell writer agree on the selected zone in the
real-UCI parity matrix. One malformed `list name 'local lan'` diagnostic
can include literal quote characters in the native candidate label. Zone
selection and readiness agree for that case.

On the disposable 25.12.5 x86/64 guest (`r33051-f5dae5ece4`), the APK
declared `ucode-mod-uci` and installed the same ACL bytes as v0.1.61-r1.
All six method signatures and the four HTTP session combinations passed.
An authenticated `logging_status` request returned a ten-field status
object, and removing the worker temporarily produced ubus status 5 without
a success object. The worker was restored after the check.

The guest passed installation from package absence with an existing legacy
marker, r1-to-r2 upgrade with staged UCI, same-version reinstall,
r2-to-r1 downgrade, and removal. The lifecycle
check verified v2 marker restoration and preservation of a later operator
change to the log mask. The downgrade preserved a separate v2 marker
and mask. The guest was restored to r1 with matching firewall, rpcd, ACL
and executable hashes, its original marker, and no staged firewall or
rpcd changes.

With a temporary effective firewall override on the same installed APK,
a 262,144-byte input returned the WAN and `ready:true`. At 262,145 bytes
the ubus reply reported no WAN and `ready:false` while still reporting the
independent logger diagnostics. The override was removed without editing
the committed firewall config or restarting the firewall.

Five serial stock-config ubus calls took 0–10 ms at 10 ms timer resolution
on the two-vCPU guest (488,120 KiB of RAM, 2,548-byte firewall config).
These measurements describe ubus round-trip wall time.

### Fresh install and stock rpcd timeout

The same APK installed for the first time on a fresh official 25.12.5
x86/64 guest. The guest had no fwlive package files, ACL or WAN marker.
Its stock ucode modules met the package dependencies. Installation
registered all six methods and returned the typed status for the stock
firewall. The image SHA-256 was
`c8ee59ce7b0f635a6b50c1b7307b07ee7785214a6faf2af42280dd4ef4310290`.
[OpenWrt image checksums](https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/sha256sums)

A lab-only file lock on a temporary UCI override blocked the installed
status worker. With a 40-second client deadline, ubus returned
`No response` after 30.02 seconds. The first run confirmed later recovery.
An independent repeat observed the worker waiting on the same inode as
the exclusive lock holder. It verified that the worker PID was gone
immediately after the client result while the exclusive lock was still
held. The unrelated `session.list` call remained responsive. After lock
release and override removal, the first status reply matched the baseline
byte for byte. The firewall and rpcd configuration hashes also matched.

### Review follow-up

The oversized procfs defaults and the broader native CPU-line pattern
are compatibility cases for target coverage before release. The native
UCI API returns strings for scalar options and arrays of strings for lists.
The host fixtures deliberately use that real API. Run the [host parity
and resource checks](logging-status-validation.md) with native UCI and
the ucode modules installed.
