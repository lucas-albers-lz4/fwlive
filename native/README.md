# Private WAN package integration

The private two-package export for OpenWrt 25.12.5 selects the native
WAN transaction owner by default. The public feed and standard export
keep their existing launchers. Do not publish the private APKs.

## Ownership

The public feed retains both shell launchers and native_wan_toggle.
The local native export takes complete package sources from this directory.
Use --wan-shell-control with --local-native to compare the former C1
dispatcher and wan.sh. The previous --wan-owner flag remains a compatible
alias for the default. The two selectors are mutually exclusive.
No test assembler, generated dispatcher or line-based RPC
substitution runs during export.

Both layouts take the status module, direct writer, transaction lifecycle,
mapper, lock and state from the feed. The native owner selects a complete
restore-only installed entry. The feed keeps its toggle and restore entry.
The ACL, guarded RPC entry, library, hooks and UI stay common to both
C1 exports.

The installed wan-policy.uc determines how to read zones and format list
values. The feed keeps its full UCI scan and original list format. The
owner selects zones only, quotes lists like the CLI and forecasts writes
and rollback. Its dispatcher refuses a feed policy before starting a
transaction. Neither layout accepts policy choices from RPC arguments.

The feed worker reads a stamp with a 256 KiB default. The owner worker
requests the stamp and byte count together with a 512 KiB limit and
supplies the pending Disable check. Enable admits 256 KiB and Disable
admits 512 KiB. Each action counts committed and staged input together
and separately checks projected output. The shared UI offers Retry Disable
only on a matching status blocker.

Each package retains a self-contained shell recovery library. Removal
sources it directly, including on systems without the native worker.
The export test compares 39 function bodies across both copies. Five
owner functions specialize zone lookup, identity and baseline restore.
Review changes to those five separately.

## Removal and recovery

Keep the standalone [shell library](luci-app-fwlive/root/usr/libexec/fwlive-logging.sh).
The native export sources it from the [package removal hook](../openwrt-feed/luci-app-fwlive/Makefile).
Normal RPC calls do not source it. The public feed still has shell RPC callers.

| Removal state | Expected behavior |
|---|---|
| Upgrade or package build | Skip recovery. |
| No baseline | Leave the firewall alone. |
| v2 baseline and successful [adapter](luci-app-fwlive/root/usr/libexec/fwlive-wan-native/toggle.sh) check | Run native restore once. A failure after launch never triggers shell replay in that invocation. |
| Missing adapter or unsuccessful native check | Try independent shell recovery. Recheck identity, mask, lock, runtime overrides and staged changes before writing. |
| Legacy marker alone or alongside v2 | Warn and retain both the firewall configuration and any markers. The old marker cannot identify the original zone. |
| Shell restore commits | Release the lock for reload. Reacquire it and verify the marker and current configuration before retiring the baseline. |

At v0.1.70 the 1,305-line library matched the copies extracted from the
x86-64 and arm64 lab APKs. A one-time audit ran 35 isolated removal scenarios
under both Dash and BusyBox ash, then repeated them with a function-entry
trace under Dash. All 44 functions ran across the matrix. That measures
function reachability, not branch coverage. Cases included anonymous
zones, absent options, failed commits, foreign staging and marker changes
during reload. None of these paths requires supporting a package downgrade.

The hook discards restore stdout, including JSON error replies. A disposable
trial removed the JSON helpers and redundant identity bookkeeping, keeping
the generation failure warning. It saved 79 lines and about 734 bytes in
a gzip estimate for the script alone. The observed outcomes matched across
the 35 cases on each shell. This small saving would reduce the number of
identical function bodies shared by the feed and owner from 39 to 35.
Keep the shared code for now.

Two limits deserve separate consideration. The library itself must still
be present for the hook to source it. In a separate invocation after a
failed native reload, a successful shell retry can retire v2 while leaving
the native reload intent in place. The audit did not establish the effect
of that leftover intent on subsequent operations.

## Host checks

Use a clean checkout on Linux with Git, Node, Python, Bubblewrap,
strace, native ucode and libuci. Set UCODE_BIN, UCODE_MODULE_DIR
and FWLIVE_TEST_UCI_NATIVE to absolute paths for the native build.
The host test copies the export into a temporary directory before
injecting faults. The test never changes the export.

```sh
scratch=$(mktemp -d)
d=experiments/wan-contract/dispatcher
./scripts/upstream-cut.sh --local-native "$scratch/owner"
python3 -B "$d/test-integration.py" "$scratch/owner"
bash tests/fwlive-upstream-cut.test.sh
```

The required native host suite also runs the removal hook with both
feed and owner sources. To repeat this subset, set FWLIVE_NATIVE_UCI
to the absolute path of the native UCI CLI and set UCODE_BIN and
UCODE_MODULE_DIR. This subset does not need FWLIVE_TEST_UCI_NATIVE.
The fixture uses the shared hook and prepared transaction modules, then
selects the owner library, adapter, entry and policy for the second layout.
It uses temporary configuration, a simulated reload and real libuci.

```sh
for layout in feed owner; do
	dash tests/fwlive-wan-native-prerm.test.sh "$layout"
	busybox sh tests/fwlive-wan-native-prerm.test.sh "$layout"
done
```

## Public feed transition

A same-version switch can leave the public app installed. With the
0.1.69-r1 public app installed, APK simulated a no-op. Even an explicit
reinstall could skip the app while selecting a different runtime.
Never use a same-version reinstall to migrate. Use a higher app revision
and inspect the complete simulated transaction first.

To repeat the historical upgrade test, start from a clean checkout of
[2e07adf](https://github.com/lucas-albers-lz4/fwlive/commit/2e07adf2714ba336770c54941040bc0a09fe786a).
Run the export and the guest harness from that checkout. The fixture
expects the signed public `0.1.69-r1` app and a local `0.1.69-r2` candidate.
Changing only the release number on a later version produces a different
package.

For the isolated test only, copy the native export and set `PKG_RELEASE`
to `2` in the copied app Makefile. Verify that `PKG_VERSION` is `0.1.69`.
Leave the source at revision 1. Use the 25.12.5 SDK for each architecture.
Verify that both SDK builds
produce identical noarch app APKs. Create a signed lab
index with the single noarch app and both architecture-specific libraries.
Keep the public feed and its verification key separate.

The test uses a stock disposable guest with a read-only fixture. Supply
the archived public feed root, pinned guest image, base package directory,
lab feed directory and digests. Use a fresh results directory for each run.
Add --kvm on x86-64 hosts with KVM available.

```sh
python3 -B "$d/test-owner-guest.py" "$arch" "$image" "$base" "$feed" "$results" \
    --key-sha256 "$key_digest" --app-sha256 "$app_digest" --lib-sha256 "$lib_digest" \
    --public-from "$public_feed"
```

The test installs the signed public 0.1.69-r1 app with its optional
runtime. It enables logging and stages an unrelated firewall edit.
It requires exactly three APK operations. APK replaces the old runtime
with luci-lib-fwlive and upgrades the app. Only the old runtime runs
its removal hook. The test verifies the marker, generation, edit,
firewall configuration and live rule. It then exercises both actions
and uninstall. By default the runtime is a dependency.

Add --pin-runtime alongside --public-from to request the old runtime at
1-r7 explicitly. The guest first requires the simulated upgrade to fail
with a conflict against that APK world entry. It simulates removing the
explicit runtime request, then applies the change only if the plan
contains zero package operations. The public app keeps the runtime
installed as a dependency. The guest verifies the world change,
unchanged inventory, active rule and pending edit. It then simulates
and applies the three-operation upgrade. A different plan needs separate review.
This is a disposable lab test, never an automatic package hook.

Replace --public-from and its argument with --budget recovery to test
rollback and interrupted retries. Use --budget dense or --budget lists
to measure reloads with 150 active rules and different disabled rules.
Use --reorder-recovery to reverse two pending reloads. For the old native
pair use --upgrade-from with the archived 0.1.67-r1 C1 feed root.

## Interpretation

A saved on-mask still displays Disable when interruption precedes the
write. A saved off-mask with matching unconfirmed intent displays Retry
Disable. A missing reply never causes an automatic write. An interruption
between generation advancement and intent publication can leave no
matching retry evidence. Independent removal remains available.

In Chromium, unauthenticated visits to LuCI Overview and Firewall Live
View both produced the same uci/get denial for the luci configuration.
Both the configuration read and change query succeeded after login.
No fwlive permission change is needed for this login-page behavior.
