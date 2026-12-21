# WAN worker production readiness (#1716, #1721)

**Keep the candidate private.** The separate owner can finish compensation
after the dispatcher goes away. One slot per action bounds workers waiting
in a transaction while allowing an explicit Disable during a slow Enable.
There is still no deadline for a hung reload. A dead owner releases its
slot even if a child is still applying rules.

## What the experiment changes

The [earlier package](reload-ownership.md) could leave eight live owners
after eight Disable calls timed out behind the same fw4 lock in a
128 MiB guest. The calls drained on release. This is a controlled overlap
test. The frequency of this condition on deployed routers is unknown.

In the bounded variant both slots are independent of the logging lock.
The worker locks a stable, root-owned private directory before preflight.
Opening it with close-on-exec prevents a background hook from keeping the
lock. Slot creation and acquisition races, a surviving hook and a negative
control with an inherited descriptor are covered by test-reload-admission.py.
A refused duplicate reports wan_logging_unavailable and changed false
for that invocation. An earlier request may still be changing the firewall.
There can still be short-lived workers waiting to attempt admission.

The former 4 KiB limit could turn an ordinary committed result into an
unknown outcome with a long section ID. Private preflight now bounds the
required ASCII selector below 16 KiB before transaction entry. The pipe
allows another 256 bytes for fixed fields, an error and a final tab.
Optional zone suggestions keep a separate 4 KiB budget. The reader checks
the child exit, framing, canonical encoding, fields and result types.
Truncated, contradictory and unsupported frames cannot trigger replay.
Both ends are trusted package files. This validates a private protocol
and cannot detect a worker deliberately reporting a well-formed lie.

The private build starts with the reviewed WAN stack. It keeps its UI,
status and rollback fixes together, avoids copying the feed template over
the LuCI export and scans the final translated sources. The fixture strips
group and other write bits from the staged app payload. No permission
changes run against shared directories on the host or a deployed router.

## Reproduce the installed test

Use the [native host prerequisites](recovery-study.md#host-reproduction),
a clean detached checkout of the WAN fixes at
`18953c9f5bade547f02da4db762ed04c5d5889ea` in `stack`, an absolute
`scratch` directory and the absolute path to a LuCI checkout in `luci`.
Keep every artifact local. The assembler expects the LOCAL-ONLY marker
and refuses to overwrite a destination.

```sh
d=experiments/wan-contract/dispatcher
python3 -B "$d/test-owner-pipe.py"
python3 -B "$d/test-reload-admission.py"
python3 -B "$d/test-reload-interruption.py"
(cd "$stack" && ./scripts/upstream-cut.sh --local-native "$scratch/native")
export FWLIVE_I18N_SCAN="$luci/build/i18n-scan.pl"
python3 -B "$d/prepare-native-pair.py" --bounded "$scratch/native" "$scratch/bounded"
```

Build the bounded pair in the offline 25.12.5 SDK. Supply the raw stock
image, archived base index and resolver APK directory, and a private feed
directory containing packages.adb, fwlive-feed.rsa.pub, the noarch
0.1.69-r1 app and 1-r9 target library. Use the public key and APK digests
recorded by the trusted build. Never put a signing key in the fixture.
Run with Python including pexpect, qemu-img, system QEMU and mkfs.ext4.
Use x86_64 with optional --kvm or aarch64_generic with the QEMU EFI image.

```sh
python3 -B "$d/test-owner-guest.py" "$arch" "$image" "$base" "$feed" "$scratch/results" \
    --key-sha256 "$public_key_digest" --app-sha256 "$app_digest" --lib-sha256 "$lib_digest"
```

For a second run use a new results directory and add `--both-timeout`.
This keeps the lock until both clients have lost their replies. It
restarts rpcd, checks system and logging status calls, repeats each
request while the two owners are still blocked, and compares the saved
state before permitting either reload to finish.

The runner reuses the existing offline guest setup, verifies source image,
base packages and candidate pins, and checks the signed index in the guest.
It installs the packages, checks ownership and modes, holds the real fw4
lock past the 30-second rpcd timeout, observes both actions in both orders,
and checks UCI state, marker, generation and live nft logging before and
after drain. It also removes the package while logging is active. An
offline guest overlay is discarded at exit. Do not run the shell fragment
on a router.

## Installed results

The private 0.1.69-r1 SDK builds for x86-64 and ARM64 produced identical
81,449-byte app APKs, 5,973 bytes below simplified C1. The app SHA-256 is
`c3793c9b76bf74407f79ed4665be1f1d083ffdeb8d24c55b03f5d4d40043d9b0`.
The unmodified target libraries matched the original private builds.
The shell count stays at 1,315 helper lines plus a 13-line adapter.
Only the experiment assembly and documentation change in this PR.

Both architectures passed the installed contention test. During the first
run a test variable overwrote the library package name at removal. Using a
distinct name let both complete the entire cleanup check. Earlier lab
permission probes also assumed a stat CLI missing from the stock guest.
The checked-in test uses ucode lstat.

On x86-64 both request orders recovered after restarting rpcd following
the timeout, for a late success and for a simulated late failure. A separate
25-cycle test issued Enable, unchanged Enable, Disable and unchanged Disable
each round, verified actual nft state and read back status. All 26 rpcd
descriptor samples including the initial reading were 11, with a service
restart after round four. This short check cannot exclude long-term leaks.
Chromium exercised normal and lost replies in both directions at widths
of 1,366 and 390 pixels.

## Additional qualification

Both architectures handled a restart after two timeouts in either order.
Duplicate actions left the committed configuration, generation, marker
and intent unchanged. After release the owners drained, the intent was
gone and nft matched the second action. This is evidence for recovery
when the underlying service resumes. It does not prove recovery from a
permanent hang.

The final 20-scenario matrix included delayed reload success and failure,
worker loss after rendering, explicit recovery and reboot, conflicting
markers, staged edits, long selectors, hook lifetime, and upgrade and
removal. All 20 x86-64 scenarios passed. ARM64 passed 19 as written.
The final assertion of the rule-count run required oom_kill in
/proc/vmstat. The ARM64 guest lacks this counter. Every toggle, live rule
count and cleanup check passed. A diagnostic rerun confirmed the absent
counter and found no out-of-memory event in the kernel log. The missing
measurement remains unavailable. On the 900-rule case, Enable and Disable
took 1.14 seconds each on x86-64 KVM and 20.71 and 20.86 seconds on
emulated ARM64. Do not extrapolate these single samples to real routers.

A separate local SDK build changed only the app package revision from
0.1.69-r1 to 0.1.69-r2 to force a real upgrade from simplified C1.
Extracted application files were identical to the tested candidate.
On both targets the upgrade preserved idle and enabled settings, pending
operator edits, and other mask bits. Reinstall, reboot, removal without
the transaction worker and explicit Disable with empty binding elements
also passed. These were offline packages with local indexes. No release
version was changed.

## Promotion criteria

* Decide how long either action may remain blocked. Do not automatically
  replay, roll back, or retire evidence based solely on a timeout. A
  worker deadline by itself cannot establish the outcome of an orphaned
  firewall reload. Preserve manual intervention and operator edits.
* Keep independent v2 removal and current production input limits. The
  512 KiB allowance for status and Disable remains experimental.
* Port the selected sources through a separately reviewed packaging change.
  The Python fixture transformations are for comparison only. Keep feed
  compatibility and avoid adding a second launcher around the feed's
  existing worker. Verify versioned upgrades, permissions, source manifests,
  translation references and normal UI use on the actual release packages.
* Keep ACLs unchanged. The four reads and two explicit writes remain separate.
  The application still needs a separate system log grant for polling.
