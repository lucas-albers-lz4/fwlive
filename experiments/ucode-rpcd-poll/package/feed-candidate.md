# Current-target Poll feed candidate

This page records the earlier unconditional-dependency candidate. The later
[optional-runtime candidate](optional-feed-candidate.md) has different
metadata and a stock fallback.

This is a local qualification candidate, not a release. The 25.12 SDK recipe
builds a noarch application and an architecture-specific
`fwlive-poll-runtime` package. The application's single rpcd entry execs the
fixed runtime guard; the guard delegates to the packaged shell companion. The
existing session grant checks and stock logd source selection remain in that
companion. The guard and bounded serialized collector contain no lab-selected
source, network endpoint or runtime test mode. The application ACL is unchanged.
The 23.05 and 24.10 recipes keep their existing legacy path.

The runtime owns the two admission-slot inodes and a separate admission gate.
App-only replacement therefore does not replace those inodes. The runtime
pre-deinstall hook closes admission through the gate, records a retirement
flag, and waits a bounded time for the original slots before returning. The
flag is cleared when the runtime is installed. This is a candidate lifecycle
protocol, not an atomic package-manager veto: apk can continue package
replacement after a failed hook. A runtime upgrade may replace the runtime's
own inodes; concurrent admission, failed drain, upgrade and dependency-only
purge require separate proof and a policy for failure.

**Release blocker:** the existing 25.12 noarch app is promised for router
architectures beyond the current x86/64 and ARM64 build cells. Its unconditional
runtime dependency cannot be published until compatible runtime artifacts cover
every supported architecture, or an architecture-selected optional companion
and tested stock fallback preserve installation and operation on the rest.
This historical trial used the same `r2` revision as the pinned local
stock variant. The published v0.1.61 release uses `r1`. The current
split recipe uses the distinct `r3` build revision.

The collector bounds application serialization before the shell buffers it.
It does not cap earlier ubus/logd allocations, and its source and publication
limits do not establish an outer deadline for the entire Poll method. The
private filter and real hardware resource budgets remain separate questions.

## Offline SDK and guest evidence

The actual feed recipe was copied into a network-disabled official 25.12.5
x86/64 SDK using the pinned image and warmed read-only cache. It built unsigned
`luci-app-fwlive-0.1.61-r2.apk` with SHA-256
`c601d470282193be343ae8b16c8c70e6244d6ab2b317bbcb467f97a8e873dc89` and
`fwlive-poll-runtime-1-r1.apk` with SHA-256
`0da54f112ca7eac06d6106e7c3c6930495f53a9ba019326464a79b8d89637cff`.
Metadata identified the app as `noarch`, its runtime dependency, and the
runtime as `x86_64`; it included the runtime pre-deinstall and install hooks.
The build copied these feed recipe directories into SDK `package/`; it did not
exercise feed-index installation or a signed feed. With the matching cache and
SDK volume, `build-feed.sh --disposable-qemu NEW_OUTPUT FEED_CACHE SDK_VOLUME`
repeats that isolated build. The tested `SOURCE_DATE_EPOCH` was `1765584000`.

A fresh networkless 25.12.5 Q35 guest installed that exact pair and passed the
five stock HTTP role checks, original six signatures, adaptive/filter comparison
and authorized Poll. After rpcd was stopped, it restored the stock r2 app and
removed the explicitly installed runtime. Original owner, ACL, rpcd/firewall
configuration, status, signatures and package world matched; the guest exited
zero and powered down. The fixture image SHA-256 was
`c86e74f2cb932c4de7917b135dd3d8979f90c7f211a1285d9400bc70df1e2f2e`; the
serial transcript SHA-256 was
`843d19d57fb99222852aebe754b5464384f36a2c3451bf75cfe781867c5c80b6`.
This was an idle, explicitly removed runtime; it does not prove live dependency
purge or runtime-upgrade behavior. The subsequent SDK copy-out/test changes
and this build helper were not part of those artifact bytes.

SDK `include/version.mk` derives the build selector from its configured
`VERSION_NUMBER`, with the SDK release as default. Read-only probes inside the
23.05.5, 24.10.8 and 25.12.5 SDKs selected the old 23.05, old 24.10 and new
25.12 paths respectively; only the last added the runtime dependency. This is
not independent attestation of an SDK whose version configuration is overridden.
Actual legacy feed builds and unchanged output comparisons remain required.

## Publishing and matrix gaps

SDK copy-out now requires a fresh runtime next to the app for 25.12 and removes
stale paired output before copying. This is only artifact collection. The current
`feed_publish_resolve_artifacts` selects the x86 app and translations, while
`feed_publish_stage_apk` writes one `/all` index; neither publishes per-arch
runtime packages. `validate_matrix_select_cell_artifact`,
`qemu-install-fwlive.sh`, `verify-reproducible-build.sh`,
`qemu-install-from-feed.sh` and `wait-feed-pages.sh` likewise assume one app
artifact or one `/all` index. They need an architecture-aware design and tests
before a signed feed or matrix can qualify this split. No signing keys were
used in this experiment.

A second offline SDK run at the same epoch produced byte-identical app and
runtime APKs. The feed files that produced the pair had these SHA-256 values:

| Feed file | SHA-256 |
| --- | --- |
| `fwlive-poll-runtime/Makefile` | `1e7b247071ae25879f06279f43f61e20e396a565d938865dc8a79e351f316087` |
| `fwlive-poll-runtime/src/guard.c` | `abcf2a4127a4f565e71b596a13981191e6b1d18fd7aa4f0b60641387f98deda0` |
| `fwlive-poll-runtime/files/guarded-reply.uc` | `975f1e78b78adc106d6f688d9fb83371ca7272be5569da0ff2f265962ff55022` |
| `fwlive-poll-runtime/files/reply-budget.uc` | `519e5fdb48e551cdbb2031b8babda14e2302d587b64dc7f1fac6d0d9aea04a3d` |
| `fwlive-poll-runtime/files/admission.sh` | `521f063aa7a1111200c4c3b4ca4a380b77cd6295a98252e269c56fa857feb9c0` |
| `luci-app-fwlive/Makefile` | `a64b7c35fa2a812b1af1fd382b127bb7c4ef806b7481b4e70e686156cb711ed1` |
| `luci-app-fwlive/current/prepare.mk` | `6685ba96a34c38d1a394896d31843221564a0c33eca5262d3e71d2e9bef239ae` |
| `luci-app-fwlive/current/prepare.sh` | `5562cc0a0a01d9d274a77f0c25b8559b53680412eddf8dbeca915a8368b34b84` |
| `luci-app-fwlive/current/fwlive-entry` | `b795d9f5866f5c53c71bed62b73c2e75e4293d95380853aac0d3830e7b7dd41c` |

The app's ordinary root files were the unchanged repository inputs at the
candidate base commit. The second build helper gained explicit target/config
preflight checks after the build had started; those checks are not part of the
package payload. The existing host collector and guarded-publisher tests were
also run against the runtime guard source. The SDK copy-out tests cover missing,
stale and ambiguous runtime artifacts; they do not exercise publication.
