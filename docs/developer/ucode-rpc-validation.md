# Validating the native RPC paths

For the isolated executable prototype, see the [C1 test procedure](../../experiments/ucode-rpcd/c1/README.md).
Its [installed mode](../evidence/issue-1667/installed.md) checks the private 1-r6 pair without a source overlay.

## C1 transport checks

The [offline runner](../../experiments/ucode-rpcd/c1/smoke.py) tests the
submitted #1662 pair, C1 overlay and installed C1 pair in separate boots. All register
one object with four argument-free methods and an Array named `addresses`
on Poll and Resolve. The companion consumes raw stdin. A local call without
a session cannot authorize Poll. HTTP success below uses both read grants.

| Probe | Companion | Local ubus | HTTP JSON-RPC |
| --- | --- | --- | --- |
| Unknown method | Exit 1 and `{"error":"Method not found"}` | CLI exit 253 | Error −32002 |
| Missing, false or empty addresses | Sessionless Poll denied, Resolve returns empty names | Same, CLI exit 0 | Status 0, Poll defaults to 50, Resolve returns empty names |
| Incomplete JSON | Poll `poll_auth_unavailable`, Resolve `invalid_input` | CLI exit 244 | Error −32700 |
| Oversized request | Poll accepts 131,072 bytes, Resolve accepts 16,384. One more byte gives the respective malformed-input reply | Oversized array via the ucode binding gives the same errors | POST over 64 KiB fails before entry |
| Missing either grant | Poll denies access | Local calls have no implicit System Log grant | App only gets `poll_access_denied`. Without the app grant the transport returns −32002 |

A separate guest-only bind mount maps one known method to a fixed unknown
call by exec. The launcher retains its rpcd parent and emits the same error
body. The shim briefly stops that parent so the guest can read the child's
wait status from procfs before reaping. It checks normal exit 1, resumes
rpcd and checks CLI exit 251. Ordinary unknown calls run before this probe.

An oversized POST can yield a JSON parse error (−32700) or close the
connection during upload. A temporary launcher records entry without
arguments. It must see no call between two successful requests on the
same session. A bodyless failure must also report a connection error
well before the client timeout. No response body or session is printed.

### C1 component failures

With the object registered, removing the guard or `abi-1` makes the launcher
exit 125. The C1 source launcher writes an empty JSON object and a newline
for `list` so rpcd can finish parsing the signature without waiting for EOF.
It writes nothing for calls. The archived 1-r6 launcher also stayed silent
for discovery, which can stall rpcd even after session registration.
Rules against the cached schema fails with local exit 251 and HTTP result
`[5]`. Restarting rpcd leaves the object absent (local exit 4 and HTTP
error −32000). Restoring the component and restarting restores the schema
and an nft reply. The 25.12 feed still selects its stock companion.

The C1 overlay also checks the companion and interpreter before exec on
`list`. The companion loads the dispatcher in the guarded PID. If the
dispatcher cannot load, initialize or return a nonempty signature during
discovery, the companion
returns `{}` and exits 125. Calls never run a second time. The overlay
tests a missing companion, an empty dispatcher and a malformed policy import,
with a new login after every restart. The earlier installed profiles retain
their original probes. This does not cover arbitrary executable corruption
or replacement between a file check and exec.

Removing `peers-1` disables both peers. Removing just the Rules reader
gives exit 124 with no output and the same RPC failure `[5]`, while PTR
still answers. The LuCI Rules declaration uses `reject: true` so a failed
RPC enters the retry path and retains the previous map. Missing the PTR
reader or resolver module gives `resolve_unavailable` with empty names
and leaves Rules available. A missing Poll fingerprint gives
`poll_runtime_mismatch` only after authorization. Missing Poll workers give
`poll_runtime_unavailable`. Neither condition enables shell reads in C1.

### Installed fallback comparison

Run the [offline lab](../../experiments/ucode-rpcd/c1/README.md#replay)
on each pinned OpenWrt 25.12.5 image. Use separate result directories and
the [public v0.1.67 archive](upstream-openwrt.md#replaying-the-1-r5-switch)
and [rebuilt private pair](../evidence/issue-1667/rebuilt.md#package-identity).

```sh
lab=experiments/ucode-rpcd/c1/smoke.py
python3 "$lab" --public "$ARCH" "$IMAGE" "$BASE" "$PUBLIC" "$NEW_PUBLIC_RESULTS"
python3 "$lab" --rebuilt --skew "$ARCH" "$IMAGE" "$BASE" "$PAIR" "$NEW_C1_RESULTS"
```

| Condition | Public feed with optional runtime | Installed C1 |
|---|---|---|
| Matching markers and resolver present | Native Poll owner, Rules and PTR workers | Native Poll filter, Rules and PTR workers |
| Different valid Poll fingerprints | Guarded shell Poll returns the injected event | Poll returns `poll_runtime_mismatch` with an empty log |
| Missing resolver module | Guarded shell PTR resolves loopback | PTR returns `resolve_unavailable` with empty names |

The public run boots first without the runtime to trace all three stock
shell functions, then boots a fresh overlay with the runtime. Only the
guarded companion receives the two fallback trace labels. C1 also checks
two identical malformed fingerprints to catch an equality-only test.
For mismatched fingerprints, both profiles require `poll_access_denied`
for an app-only session, check both peers and trace native Poll after
repair. These probes simulate component skew with temporary files in the
guest. Package upgrades require separate checks.

## Shipped routes

For OpenWrt 25.12, `current/prepare.sh` installs `current/fwlive-entry` at
`/usr/libexec/rpcd/fwlive`. It also prepares two companion scripts.

- If the runtime guard is executable and `abi-1` is a regular file, the entry point starts the guard.
  The guard uses the guarded companion. The `abi-1` marker must not be a symbolic link.
- Otherwise, the entry point starts the stock companion.

Both companions use the same rpcd object and the read and write permissions
in the app ACL. For `poll`, rpcd also makes sure that the caller has a
separate System Log grant.

### Worker selection on OpenWrt 25.12

| RPC | Native worker selection | Fallback or refusal |
| --- | --- | --- |
| `poll` | The guarded companion prepares the request window and gets an admission slot. If the two `poll-native-1` files match, it starts `poll-owner.uc`. This worker starts the bounded source and filter stages of the guard. | The stock companion uses the shell poll helper. If the fingerprints do not match, the guarded companion uses the guarded shell helper. Admission control can refuse the call. |
| `rules` | If the guarded companion finds the `peers-1` marker, it selects `reader-rules`. This reader starts `rules.uc`. | Without peer support, the companion uses the shell Rules helper. If the selected reader fails, the caller gets an error. |
| `resolve` | If the guarded companion has peer support and can load the resolver module, it selects `reader-resolve`. This reader starts `resolve-peer` and `resolve-stdin.uc`. | Without peer support or the resolver module, the companion uses the shell PTR helper. Admission control, load shedding or reader failure can cause an unavailable or disabled reply. |
| `logging_status` | Both companions start `fwlive-logging-status-worker.uc`. | The legacy packages use the shell status helper. |
| `enable_wan_logging` | Both companions use `toggle.sh` and `preflight-entry.uc` with the enable action. | The WAN fallback rules below apply. |
| `disable_wan_logging` | Both companions use the same scripts with the disable action. | The same WAN fallback rules apply. |

### WAN recovery boundaries for the next LuCI cut

The submitted LuCI pair at `689efdddab66` and the 25.12 feed at `6977ad0`
install `current/wan/toggle.sh` as `/usr/libexec/fwlive-wan-native/toggle.sh`.
The C1 dispatcher work in #1662 must preserve the following recovery routes
until a replacement demonstrates equivalent behavior (#1664).

- **Enable and disable.** Only a successful, explicit `fallback` from
  `preflight-entry.uc` starts shell capture. A capture error or refusal by
  `installed-entry.uc --check` can select the shell writer with the captured
  state. If the firewall snapshot changes after the check, the adapter
  refuses the operation. A failed preflight or transaction may already have
  committed. Report the failure without trying another writer.
- **Removal.** The package removal hook sources `/usr/libexec/fwlive-logging.sh`.
  If `/usr/libexec/fwlive-wan-native/toggle.sh` is missing or unreadable, the
  hook calls `restore_wan_log_baseline` directly. With the adapter present,
  `native_wan_restore` uses the native transaction only when
  `/etc/fwlive/wan-log-baseline-v2` is a regular file and
  `installed-entry.uc --check restore` succeeds. The same shell helper can
  restore a valid v2 marker when the worker is missing or cannot pass this
  check. Keep both selections for incomplete native installations. They
  require the shell helper to be present.
- **Failed restore.** A failed native transaction returns to the hook for
  logging. A reload failure can leave the restored mask committed, with
  the v2 marker and native reload intent available for retry. The hook
  exits successfully so removal can finish. An explicit retry can reload
  the verified mask and retire both records.
- **Legacy marker.** Without a v2 file or after a refused restore check,
  the adapter calls the shell restore helper. The helper refuses to restore
  a legacy `/etc/fwlive/wan-log-baseline` because it lacks a zone identity.
  If both marker files exist, the native restore check refuses and the
  shell helper retains both for manual recovery.
- **Operator edits.** The native check and shell restore both refuse when
  firewall changes are staged. A committed mask whose off value differs
  from the saved mask also blocks restoration. Removal leaves the
  configuration and saved marker available for recovery.
- **Package replacement.** The hook skips restore on the opkg `upgrade`
  action and when `PKG_UPGRADE=1`. APK uses post-upgrade for version changes
  and same-version reinstall. The earlier 0.1.61 shell-package tests recorded
  APK keeping the marker on reinstall and opkg running the removal hook on
  forced reinstall. See the [installed APK](../../experiments/wan-contract/README.md#installed-apk-transitions-1505)
  and [opkg](../../experiments/wan-contract/README.md#installed-opkg-transitions-1505)
  transition evidence for those revisions.

Run `sh tests/fwlive-wan-recovery.test.sh` and
`busybox ash tests/fwlive-wan-recovery.test.sh` for the staged host checks.
They exercise the prepared adapter and extracted removal hook with stubbed
workers and UCI. The legacy and malformed-marker cases use the real shell
restore helper. The native host suite also runs
`tests/fwlive-wan-native-prerm.test.sh` under dash and BusyBox with
`FWLIVE_NATIVE_UCI`, `UCODE_BIN` and `UCODE_MODULE_DIR`. It runs the prepared
hook and native restore worker with real UCI in private directories and a
reload stub. It checks the two upgrade guards, recovery when the worker or
adapter is missing, refusal with operator changes or unbound markers,
and a failed reload followed by an explicit retry.

The [installed C1 transition test](../evidence/issue-1664/wan-transitions.md)
uses two private APK pairs with different versions and the same recovery
code. It checks actual hook dispatch on upgrade, same-version reinstall,
downgrade and removal, including removal with a staged edit or a committed
operator mask. It compares UCI state to the live nftables rule before and
after a failed restore reload and an explicit retry. This complements the
host traces that distinguish shell fallback from replay. Keep both shell
recovery routes for incomplete installations. The package tests use
working adapters and workers.

### C1 worker lifetime

The [guest fixture](../../experiments/ucode-rpcd/c1/lifetime.inc) runs
inside the [C1 smoke](../../experiments/ucode-rpcd/c1/README.md) after
the worker trace is removed. It checks the following in a networkless
guest. The feed does not install this instrumentation.

1. Bind a synthetic hot state over the guest's normal state, check PTR
   returns `disabled: load` with no names, then remove the mount.
2. Pause logd and admit two authenticated Poll requests. A third returns
   `poll_busy` while Rules still returns nft data. In a separate round,
   block both peer namespace programs on a private lock. Keep the installed
   readers. A further Rules call returns status 5 and PTR returns
   `resolve_unavailable`.
3. Before and after the extra calls, check process identities, inherited
   slot descriptors and contention. Stop rpcd with the work held. Check
   that the original processes and peer namespaces disappear and both
   original slot inodes accept a lock. Finish within 450 centiseconds
   for Poll and 270 for the peers, measured from before the requests.
   These bounds distinguish cancellation from the five-second source
   timeout and the three-second PTR deadline. They are fixture guards,
   separate from the proposed performance budgets. Restart, log in again
   and check all three reads.
4. Hold the guest firewall reload after Enable commits mask 3. Stop rpcd
   and check the same transaction worker, firewall hash, baseline and
   reload intent. Release the lock. Check one reload, intent retirement
   and the active nft rule. A new writer session disables logging and
   restores mask 2. The fixture never repeats an interrupted Enable.

In `lifetime.inc`, the fixture checks elapsed ticks immediately after
`await_state gone`, before waiting for either HTTP client.
The process and lock probes establish cancellation of the held reads.
The separate `interrupted()` check rejects a successful reply, but a
client timeout with no body also passes. It cannot establish the cause
of the interruption or bound client completion time.

This covers one post-commit point. Reload failures, package transitions,
other interruption points and resource qualification remain open.

### Operations to validate

| RPC | Checks |
| --- | --- |
| `poll` | Session access, log source selection, limits on `ubus log read`, process and reply spools, adaptive state |
| `rules` | Read limits for the firewall configuration and the nft ruleset |
| `resolve` | Request decoding, address validation, resolver calls and reply limits |
| `logging_status` | Reads from the UCI configuration and procfs |
| `enable_wan_logging` | WAN identity, pending changes, locked state, saved log mask, UCI commit and firewall reload |
| `disable_wan_logging` | Clearing of the logging bit, retirement of the eligible baseline, UCI commit, firewall reload and rollback |

### OpenWrt 23.05 and 24.10

The IPKs for these releases use the legacy shell entry point for RPCs.
Both packages contain the status ucode sources, but the entry point bypasses
them. Both packages include the legacy ucode helper for `poll`. Only
OpenWrt 24.10 includes the helper for configured log files.

## Package evidence

When the CI path filter selects the SDK matrix, `test-ipk-payload` builds
the four combinations below. Counts apply to v0.1.72. The [verifier](../../tests/fwlive-ucode-payload.test.py)
compares all extracted `.uc` paths and file contents with the Git blobs at
`HEAD`. The SDK job sets `FWLIVE_PAYLOAD_RELEASE` for the app. For OpenWrt
25.12, it validates one copy of the noarch app and both runtime APKs.

| SDK target | OpenWrt | App modules | Runtime modules |
| --- | --- | ---: | ---: |
| x86/64 | 23.05.5 | 3 | — |
| x86/64 | 24.10.8 | 4 | — |
| x86/64 | 25.12.5 | 12 | 14 |
| armsr/armv8 | 25.12.5 | Same noarch app as on x86/64 | 14 |

The four combinations contain 28 different source files. The
[host fixture](../../tests/fwlive-ucode-payload-host.test.sh) uses the
committed sources to make all four package layouts without an SDK.
The fixture makes sure that the verifier rejects extra, changed or missing
modules and symbolic links to modules. For an IPK fixture with the source
layout and no release label, the verifier skips the full app inventory comparison.

### Local checks

Use the source checkout that matches the package. For a package from a
signed feed, use the feed procedure to check its integrity before extraction.

To do the host check without an SDK, use this command.

```sh
bash tests/fwlive-ucode-payload-host.test.sh
```

To compare an extracted runtime with the source files, specify the directory
that contains the extracted runtime.

```sh
python3 -B tests/fwlive-ucode-payload.test.py 25.12-runtime /path/to/extracted-runtime
```

The verifier compares only `.uc` files. It excludes the `poll-native-1`
fingerprints, the `abi-1` and `peers-1` markers, executable helpers, and
inline ucode. Use the feed procedure to check package integrity.

1. Use guest tests with installed packages to validate worker selection, authorization and fallback behavior.
2. Record the OpenWrt patch release, source commit, architecture and package hashes with the results.
3. When you add support for an OpenWrt series, qualify the native paths again.

## Ucode CodeQL coverage

The [v0.1.72 feed run](https://github.com/lucas-albers-lz4/fwlive/actions/runs/51142648671)
extracted all 28 selected source modules once with zero extraction errors.
The retained `coverage-packages-openwrt.json` records each path, source
SHA-256 and extraction count. The older [v0.1.65 run](https://github.com/lucas-albers-lz4/fwlive/actions/runs/49988792674)
covered 27 modules. Use the [payload verifier](../../tests/fwlive-ucode-payload.test.py)
to compare release-specific installed paths and bytes with Git. Count shared
sources once across releases. Neither architecture adds another copy to
the source count.

### Native coverage gap

On v0.1.72 the local native pair contained the same 38 ucode modules
on x86-64 and ARM64.

| Module source | Count |
| --- | ---: |
| Exact feed matches by path and bytes | 20 |
| Generated `classify-spec.uc`, differing from the feed only in its banner | 1 |
| Files from `native/` | 13 |
| Selected C1 sources, including `entry.uc` installed as `fwlive.uc` | 4 |

The [workflow path filters](../../.github/workflows/fwlive-ucode-codeql.yml)
and [source manifest](../../scripts/check-ucode-codeql.py) cover the public
feed. A native-only edit can be absent from both.

For a native coverage claim, compare the actual `--local-native` export
with each package's installed paths and hashes. Record the source path,
installed path, source and installed digests, and extraction count for
each module. Keep separate results when two layouts install different
bytes at the same path. A matching file inventory alone does not prove
that the native export was extracted. Shell-embedded snippets and test
fixtures remain outside the production module count.

### What the queries check

The released suite runs the `ucode/m4/direct-rpc-shell-word` rule.
The local [source contract checks](build-and-test.md#ucode-codeql-checks)
also verify the following observations with the pinned analyzer.

| Source contract | Shipped observations | Fixture observations |
| --- | ---: | ---: |
| Poll source, filter and publish calls | 3 | 15 |
| Rules helper and fixed UCI and nft read commands | 3 | 10 |
| Resolver load, PTR query, bounded parse and possible local flow to the resolver call | 4 | 32 |
| Logging Status UCI cursor, load and iteration | 3 | 23 |
| WAN reload commands in the two entry modules | 2 | 5 |
| WAN UCI write and transaction arguments | 6 | 15 |
| Private state file opens and reopens | 6 | 7 |
| Poll collector and filter argument comparisons and indexed reads | 7 | 12 |
| **Total** | **34** | **119** |

These eight source contract queries have positive and negative controls.
A separate fixture query checks extraction of six WAN call sites.
The file percentage measures extraction. The observation counts measure
the source patterns that the queries check. Each query has a specific scope.

### Installed handoffs and test selection

The app owns the rpcd entry point and both companion scripts. The
optional package owns the guards and readers in `fwlive-poll-runtime/`.
Paths in the table are relative to `/usr/libexec/`. A bare filename
belongs to the component in the same row. The payload verifier compares
extracted `.uc` paths and bytes with Git blobs. Guest tests exercise
installed dispatch.

| Method | Installed native handoff | Runtime evidence |
| --- | --- | --- |
| `poll` | `fwlive-poll/admission.sh` starts `fwlive-poll-runtime/poll-owner.uc` with the window size. The owner calls the C guard for source, filter, and publish stages. `poll-filter-worker.uc` reads the spool on stdin. The guarded compatibility collector uses `guarded-reply.uc`. | Session grants, admission, deadlines, worker cleanup, source and filter transfer, row order, and summaries. |
| `rules` | The companion selects `fwlive-poll-runtime/reader-rules` through `fwlive-poll/peer-dispatch.sh`. The reader starts `rules.uc`. | Capability selection, shared reader slots, reply limits and cleanup. |
| `resolve` | Peer dispatch selects `fwlive-poll-runtime/reader-resolve`. The reader starts `resolve-peer`, which starts `resolve-stdin.uc` with the request on stdin. | Module availability, request transfer, DNS results and load shedding. |
| `logging_status` | Either companion starts `fwlive-logging-status-worker.uc`. The worker uses the app's status module for the firewall reads and logger state. | Read permissions, UCI and procfs results, status with and without the runtime. |
| `enable_wan_logging` | `fwlive-wan-native/toggle.sh` passes `enable` to `preflight-entry.uc`. After an explicit fallback, it can send the captured zone and identity to `installed-entry.uc`. | Write permissions, WAN binding, logger readiness, saved mask, commit and reload. |
| `disable_wan_logging` | The same app files pass `disable` through the native capture or compatibility path. | Write permissions, marker retirement, rollback and recovery after failure. |

1. **Detect Poll argument changes in CI.** A changed argument count or index can break the handoff. CI counts `length(ARGV) != N` comparisons and direct `ARGV` subscripts in each worker. Fixtures cover changed arity, wrong and dynamic indices, duplicate sites, and shadowed names.
2. **Exercise actual transfer in guests.** The count check covers the source expressions. Use host and guest tests for argument order, argument roles, byte transfer, session grants, process behavior, and UCI effects. The [Clang inventory](../../experiments/ucode-rpcd-poll/static-handoff/README.md) compares the two direct C launches in the lab.
3. **Expand the model for other handoffs when it can establish them.** The pinned resolver flow check ends at the imported call. Imported bodies, runtime callbacks, and shell or C handoffs need analyzer changes with their own positive and negative controls.

The [installed RPC evidence](../evidence/issue-1623-installed-rpc.md) records
the exact OpenWrt patch, image hashes, and package versions for both
25.12.5 architectures. Before enabling a later series, repeat the
payload and installed RPC checks for its applicable architectures.
Include the app with and without the optional runtime.
