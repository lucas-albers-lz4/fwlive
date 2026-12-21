# WAN worker production readiness (#1716, #1721)

**Keep the candidate private.** The separate owner can finish compensation
after the dispatcher goes away. One slot per action bounds workers waiting
in a transaction while allowing an explicit Disable during a slow Enable.
There is still no deadline for a hung reload. A dead owner releases its
slot even if a child is still applying rules.

## What the experiment changes

In a 128 MiB guest, the [earlier package](reload-ownership.md) left eight
owners waiting after eight Disable calls timed out. All eight finished
when the test released the fw4 lock. How often requests overlap on
deployed routers is unknown.

The bounded variant uses two slots independent of the logging lock.
Each worker locks a root-owned private directory before preflight.
Close-on-exec prevents background hooks from retaining the lock.
`test-reload-admission.py` covers concurrent creation, acquisition, a
surviving hook and a negative control with an inherited descriptor.

A refused duplicate reports `wan_logging_unavailable` and `changed: false`
for that invocation. An earlier request may still be changing the firewall.
Short-lived workers can still start before admission.

The former 4 KiB reply limit could hide a successful commit with a long
section ID. Preflight now requires an ASCII selector shorter than 16 KiB.
The pipe allows another 256 bytes for fixed fields, an error and a final tab.
Optional zone suggestions have a separate 4 KiB budget.

The reader checks the child exit, framing, canonical encoding, fields and
result types. Truncated, contradictory and unsupported frames cannot
trigger replay. The protocol assumes both package files are trustworthy.
It cannot detect an intentionally false but valid response.

The private build starts with the reviewed WAN fixes. It keeps the UI,
status and rollback changes together. It scans the final LuCI sources
for translations. The fixture removes group and other write permissions
from the staged app files. It never changes shared directories on the
host or a deployed router.

## Reproduce the installed test

Use the [native host prerequisites](recovery-study.md#host-reproduction).
Keep every artifact local. Set these variables to absolute paths.

* Set `stack` to a clean detached checkout of the WAN fixes at
  `18953c9f5bade547f02da4db762ed04c5d5889ea`.
* Set `scratch` to a private working directory.
* Set `luci` to the LuCI checkout that supplies the scanner.

The assembler requires the LOCAL-ONLY marker. It refuses to overwrite
an existing destination.

```sh
d=experiments/wan-contract/dispatcher
python3 -B "$d/test-owner-pipe.py"
python3 -B "$d/test-reload-admission.py"
python3 -B "$d/test-reload-interruption.py"
(cd "$stack" && ./scripts/upstream-cut.sh --local-native "$scratch/native")
export FWLIVE_I18N_SCAN="$luci/build/i18n-scan.pl"
python3 -B "$d/prepare-native-pair.py" --bounded "$scratch/native" "$scratch/bounded"
```

Build the bounded pair in the offline 25.12.5 SDK. Use Python with
pexpect, qemu-img, system QEMU and mkfs.ext4.

* Set `image` to the raw stock image.
* Set `base` to the directory with the archived base index and resolver APK.
* Set `feed` to the private directory with packages.adb and fwlive-feed.rsa.pub.
  The same directory must contain the noarch 0.1.69-r1 app and 1-r9 target library.
* Use the public key and APK digests recorded by the trusted build.
  Never put a private signing key in the fixture.
* Set `arch` to `x86_64` or `aarch64_generic`. On x86-64, optionally add
  `--kvm`. ARM64 requires the QEMU EFI image.

```sh
python3 -B "$d/test-owner-guest.py" "$arch" "$image" "$base" "$feed" "$scratch/results" \
    --key-sha256 "$public_key_digest" --app-sha256 "$app_digest" --lib-sha256 "$lib_digest"
```

For a second run, use a new results directory. Add `--both-timeout` to
hold the lock until both clients lose their replies. The test restarts
rpcd and checks system and logging status calls. It repeats both requests
while the owners are blocked. It compares the saved state before release.

The runner verifies the image, base packages and candidate pins. The
offline guest checks the signed index, installs the packages and verifies
ownership and modes. It holds the fw4 lock past the 30-second rpcd
timeout. It tests both action orders and checks UCI, marker, generation
and live nft rules before and after release.

The test removes the package while logging is active. The runner discards
the guest overlay at exit. Do not run the shell fragment on a router.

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

On x86-64 both request orders recovered after an rpcd restart following
the timeout. The cases covered late success and simulated failure.
Chromium exercised normal and lost replies in both directions at widths
of 1,366 and 390 pixels.

## Additional qualification

Both architectures handled a restart after two timeouts in either order.
Duplicate actions left the committed configuration, generation, marker
and intent unchanged. When the lock was released, both owners finished.
The intent was gone and nft matched the second action.
Recovery from a permanent hang remains unproven.

The 20 scenarios covered delayed success and failure, worker loss after
rendering, explicit recovery, reboot and conflicting markers. They also
covered staged edits, long selectors, hook lifetime, upgrade and removal.
All 20 x86-64 scenarios passed. ARM64 passed 19 as written.

The rule-count test required `oom_kill` in `/proc/vmstat`. The ARM64
guest lacks that counter. Every toggle, live rule count and cleanup check
passed. A diagnostic rerun confirmed the missing counter and found no
out-of-memory event in the kernel log.

With 900 added rules, Enable and Disable each took 1.14 seconds on x86-64
KVM. The same actions took 20.71 and 20.86 seconds on emulated ARM64.
Do not extrapolate these single samples to physical routers.

A local SDK build changed only the app package revision from 0.1.69-r1
to 0.1.69-r2. That revision forced a real upgrade from simplified C1.
The extracted application files matched the tested candidate. No release
version changed.

On both targets the upgrade preserved idle and enabled settings, pending
operator edits and other mask bits. Reinstall, reboot and removal without
the transaction worker passed. Explicit Disable with empty binding
elements also passed.

## Repeated use on x86-64

A 25-cycle guest test issued Enable, unchanged Enable, Disable and
unchanged Disable each round. It verified nft state and read back status.
The test restarted rpcd after round four. All 26 descriptor samples
including the initial reading were 11.

A separate one-hour session used the same 128 MiB guest configuration.
It alternated Enable and Disable once per minute and read logging status
every five seconds. All 60 changes and 720 reads passed. Each round
checked the live rules, marker, intent and generation. Active removal was
tested separately. The session ended with logging off and clean removal.

| Observation | Result |
| --- | --- |
| rpcd open file descriptors | 11 at all 61 samples |
| rpcd resident memory | 1,888–1,896 KiB, ending at 1,892 KiB |
| Guest available memory | 34,860–39,388 KiB |
| Toggle time including reply checks | 60–390 ms, 70 ms median |

The test sampled guest uptime in 10 ms units. Timing included the test client
and reply validation. One guest-hour cannot rule out long-term leaks.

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
