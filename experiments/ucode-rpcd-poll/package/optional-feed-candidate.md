# Optional Poll runtime candidate

This local follow-up removes the 25.12 noarch app's hard dependency on
`fwlive-poll-runtime`. Its one fixed rpcd entry selects the guarded companion
only when the root-owned runtime's `abi-1` marker and executable guard are
present. Otherwise it executes a packaged stock shell companion. That fallback
preserves the original Poll source and same-session authorization; only its
fixed helper paths change to support relocation. The 23.05 and 24.10 feed
selectors remain unchanged. No runtime test modes or configurable source paths
are introduced into the shipped entry.

The runtime APK is still optional only in the explicit-install sense: the
stock OpenWrt 25.12.5 SDK does not emit `install-if` metadata from a package
recipe. No automatic runtime installation, signed-feed packaging, active
transition safety, runtime upgrade or broad architecture coverage is claimed.
The app still has the published `0.1.61-r2` version: a distinct app release is
required before an exact-version optional companion can be distributed.

## SDK metadata interface boundary

In the pinned SDK, `include/package-pack.mk` constructs `apk mkpkg` near the
`--info provides` and `provider-priority` arguments and before `APK_SCRIPTS`.
It has no install-if argument. A suitable upstream extension would accept a
structured `Package/<name>/APK_INSTALL_IF` field, validate package names and
version operators, and pass each validated value to `apk mkpkg` as metadata,
without evaluating shell text. For this runtime, the intended conditions are
the **exact new app package version** and an installed base package such as
`libc`; APK's architecture selection then chooses an available matching runtime.
A deterministic runtime-only repack is an alternative only if payload bytes,
permissions, all hook scripts, metadata, architecture, and timestamps are
independently verified before signing. Neither extension is implemented here.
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
its metadata has no install-if field. Both were copied from the real feed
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
