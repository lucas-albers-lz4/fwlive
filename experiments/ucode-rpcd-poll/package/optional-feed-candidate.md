# Optional Poll runtime candidate

This local follow-up removes the 25.12 noarch app's hard dependency on
`fwlive-poll-runtime`. Its one fixed rpcd entry selects the guarded companion
only when the root-owned runtime's `abi-1` marker and executable guard are
present. Otherwise it executes a packaged stock shell companion. That fallback
preserves the original Poll source and same-session authorization; only its
fixed helper paths change to support relocation. The 23.05 and 24.10 feed
selectors remain unchanged. No runtime test modes or configurable source paths
are introduced into the shipped entry.

The stock OpenWrt 25.12.5 SDK does not emit `install-if` metadata from a
package recipe. The SDK build helper now applies the separately verified
runtime-only metadata stage described below. Direct recipe builds remain raw.
No signed-feed packaging, active transition safety, runtime upgrade or broad
architecture coverage is claimed.
The earlier trial used `0.1.61-r2`, the pinned local stock variant's
revision. The published v0.1.61 release uses `r1`. The current split
recipe uses `r3`.

## SDK metadata interface boundary

In the pinned SDK, `include/package-pack.mk` constructs `apk mkpkg` near the
`--info provides` and `provider-priority` arguments and before `APK_SCRIPTS`.
It has no install-if argument. A suitable upstream extension would accept a
structured `Package/<name>/APK_INSTALL_IF` field, validate package names and
version operators, and pass each validated value to `apk mkpkg` as metadata,
without evaluating shell text. For this runtime, the intended conditions are
the **exact new app package version** and an installed base package such as
`libc`; APK's architecture selection then chooses an available matching runtime.
The implemented runtime-only repack verifies payload manifest, permissions,
all hook scripts, metadata, architecture and timestamps before output. It
uses literal argv data, creates no signing keys and does not alter the app.
The feed must also use architecture-distinct runtime filenames and qualified
indexes; do not put an x86-only runtime behind a universal hard dependency.

On a separate 25.12.5 Q35 probe, an optional companion was purged before the
app downgrade. A harmless failing runtime pre-deinstall reported an error, but
apk returned zero and changed both package payloads. That serial SHA-256 was
`61e9c341b5a20d2f538164872263f07e22d7ec6cfc3102074bf49db8896c4ffa`.
A hook return code therefore cannot ensure retirement; independent retention
and cleanup or a managed drain before package action remains a release gate.
Runtime upgrade, app replacement with workers in flight and guard/slot lifetime
are also unproven in this candidate.

## Local checks

The pinned offline 25.12.5 SDK compiled the actual recipe with
`SOURCE_DATE_EPOCH=1765584000`. Its unsigned noarch app had SHA-256
`f1d57669a0976d2e7a2d79acd0c65a6a101ac3a967f7dc2ca7db762833a2d441`
and no runtime dependency. The x86/64 runtime, including the ABI marker, had
SHA-256 `6b8f1a71f961e30bed0d94fafe187628477205843548ed40d287526ac1d00c91`;
its raw SDK recipe metadata had no install-if field. Both were copied from the real feed
recipe into the SDK `package/` tree; they were not published or signed.

A fresh networkless Q35 guest installed the app alone. Its original status,
six signatures, authorized Poll and five-role HTTP checks passed using the
stock fallback; r2 bytes, ACL, configuration and package world matched after
forced same-version restoration. The guest exited zero and powered down. The
fixture-image and serial SHA-256 values were
`f87a4a956365ad8b3e9bc6e7a22f53a54a419751231b5eebe5230e42931440c2` and
`1655f0cd2df8a6e2e122ef242ed5b63a549ff4e66aefc716a7ce4d78cd46acff`.

Another fresh guest installed both packages explicitly. The same role and
status checks passed, including log-source failure and feedback preservation.
The local-only `optional-native-pin.sh` then created a trusted session, briefly
paused the guest's identified logd, and observed the installed guarded ucode
collector during an authorized Poll. It resumed logd and verified the reply.
After stopping rpcd, the fixture restored r2 and removed the explicitly
installed runtime; stock checks passed and the guest powered down with exit
zero. Its fixture-image and serial SHA-256 values were
`0499b89de0be0d0cc9dcfb793a89c56f423fb1282731ab1dd2d6f8c1bed74101` and
`aaa34681395fbbe35658661ee90dbff00b7f614a837b60ad0d35a3cd9b605570`.
The collector pin helper SHA-256 was
`d6125fd39f2ceb0e39ebf0485444e43bccdb87b8c1789e41d30486bc457966d4`.
Neither guest exercised a version-changing package operation or a live runtime
purge. The runtime must be installed explicitly for the native path here.


## Runtime-only metadata stage

The 25.12 SDK build helper inspects the noarch app ADB metadata and requires
the fixed app name, a version-shaped string and no hard runtime dependency.
It inspects the native runtime name and requested architecture, refuses an
existing `install-if`, and adds exactly `libc` plus the **inspected app
version**. It extracts and repacks only the runtime in a private workspace.
The script checks that all other ADB fields, full path/file manifest including
hashes, modes, ownership and timestamps, and hook scripts match exactly. It
repeats the repack and requires identical bytes before publishing the new
unsigned file. Apk is called with argv arrays, not generated shell text.
The SDK wrapper uses fakeroot to preserve package ownership. A plain
non-root extraction failed the manifest comparison, as intended.

Raw recipe builds remain available: the stage runs after both SDK artifacts
are built, and the standard SDK wrapper performs it only when both the 25.12
split recipe and metadata tool exist in the checked-out tree. This preserves
older app-only and pre-metadata checkouts. It uses no signing key. Negative
host tests cover identity, architecture, hard dependency, pre-existing
condition, timestamps, altered manifest, nondeterminism and existing output.

Two complete networkless SDK builds from the same source and epoch produced
the same app SHA-256
`39526f3189ae03c3eed5d76c096ba14c09a337fc1f23dfae068bdf97fa77d5d4` and
metadata-staged runtime SHA-256
`fa3ae134758293e9c4d3df361dd4c235fb9f5716e2f21a6b42397c1b2bf7dee0`.
The app remained the SDK output at `0.1.61-r2`; it was not repacked or bumped.
The runtime metadata contains `libc` and `luci-app-fwlive=0.1.61-r2`. The
metadata tool SHA-256 was
`117b18d365bb88c3277dbe881f6ea13fb389c3ea34d3e14b66eac3bb5cb87247`.
The SDK wrapper was also exercised directly on a separate actual pair, yielding
the same runtime bytes while retaining the original app bytes. A prior Q35
trial with a distinct lab app version validated auto-install and downgrade;
it does not convert this r2 collision into release-safe metadata.

**Do not publish this pair:** the currently inspected version equals stock r2,
so an install-if index could select the companion for the old stock app too.
Choose a distinct app release and qualify its package lifecycle and all feed
architectures first. `install-if` does not make a failed retirement hook an
atomic veto; the live purge and upgrade safety gates above remain open.

## Cross-target signed feed check

With the same copied-source cutoff and `SOURCE_DATE_EPOCH=1765584000`, the
25.12.5 x86/64 and ARM64 SDKs produced byte-identical noarch app and German,
Russian and Simplified Chinese translations. OpenWrt's packaging overrides
`SOURCE_DATE_EPOCH` with its package epoch; the marked optional SDK recipe
therefore supplies the validated value as `PKG_SOURCE_DATE_EPOCH`. The lab
helper also normalizes the copied source tree before LuCI computes translation
versions. No tracked source is touched. A previous pair without this cutoff
had matching file contents but differing timestamps and was rejected by the
strict comparison.

The trial app `0.1.61-r1603` SHA-256 was
`fb9b2a40b42fcff7ac3ddb8db4b430dc486044e62f33ce660c5972ea0f9a1ebb`.
The x86/64 and ARM64 runtime SHA-256 values were
`c664c901f7fc17e1edf4d7b6a8bba3ac32466a95aec10bddef0d6f4893073f96` and
`003d8e84f3e0da8c5fb1b3454864696dafe0c197251d5e1de5e707946a557895`.
The local stager accepted the real packages, verified its disposable-key
signature and checked the index against both runtime manifests. On a fresh
networkless 25.12.5 x86/64 Q35 overlay, the signed index upgraded stock r2 to
r1603 and selected the runtime; downgrade to r2 removed it. The guest exited
0 and powered off. Serial SHA-256:
`3703ca33c84abd511690079c6f3be609cbb4994434889d13726c55d8d07a0716`.
The baseline direct APK commands attempted stock repository refreshes, which
failed without a network interface; the signed-index install explicitly used
`--no-network` and a local index. This does not establish ARM guest behavior,
production signing, a safe public release version, or active purge safety.
