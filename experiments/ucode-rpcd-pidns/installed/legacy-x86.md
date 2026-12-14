# Legacy x86 installed-peer observations

Two fresh, networkless Q35 overlays (one vCPU, 384 MiB) exercised the same
private installed-peer dispatcher through the existing `fwlive.rules` and
`fwlive.resolve` method names on 24.10.8 and 23.05.5. Each used a staged
legacy r1504 poll guard IPK and a private bind over its shell companion, with
the stock ACL and six signatures. This is a private overlay, not a packaged
peer-method integration. The official release-specific resolver module was
checked against its signed local feed index before installation.

Each run compared normal Rules and deduplicated local IPv4/IPv6 PTR responses
with the stock methods and denied both methods to the stock log-only role. A
one-second client timeout left the controlled local requests and their distinct
reader slots active. The native reader deadlines then stopped both isolated
workers and released their slots; a second resolver also completed its bounded
failure response. The same session and rpcd process subsequently recovered
ordinary replies. The companion, ACL, six signatures, RPC status, and checked
configs matched after unmount. The original fwlive IPK was reinstalled and
its executable, ACL and rpcd/firewall configuration hashes matched their initial
values. Opkg retained an empty candidate-owned directory which had been absent
at preflight; `rmdir` removed that directory. Both guests powered down with
fixture exit zero. The resolver module remained installed on the discarded
guest overlays.

In the earlier release-specific fixture, the client timeout was observed at
102 cs on 24.10.8 and 103 cs on 23.05.5;
the resolver and rules slots were released at 305/506 cs and 304/504 cs,
respectively. The second resolver completed at 304 cs on both. These are guest
clock measurements for one controlled run per release. The deadline-only runs did not exercise installed rpcd restart under live
peer calls, real external DNS, low-memory operation, or other architectures. The client timeout itself did not stop the
workers; the method deadlines did.

The 23.05.5 stock `uclient-fetch` lacks the required header option and the
guest lacks a `timeout` applet. That run used a small fixed loopback-only HTTP
client with a finite socket timeout; 24.10.8 used stock `uclient-fetch`. No
external traffic was used. The consolidated guest check, setup and loopback client are retained under
`legacy-x86/`. Input acquisition remains open.

The earlier 24.10.8 fixture-image and serial SHA-256 values were
`da00c72b89a24beb0a774def2d0b990938e5e026a83134b84d83fadf5857ceb4` and
`11f1acc18aaed9cb89e43ec12d542f8024ea9f65d3ccb2e0572b43e395af40c0`.
The earlier 23.05.5 fixture-image and serial SHA-256 values were
`4a5e19b64f12a3f1d11bd67ff65b17729e1a3ecccdc5f2b822825fbb7c47365b` and
`ab8c0966befd62a85b911fc58ed99dca5f9d59124d6baea8aa0f79c21a9c6db6`.
The fixed 23.05 loopback client SHA-256 was
`e02689352711b38a97cb0544d4f68e13dc78836742165b98a46aeb405e3b092c`.


## Inputs and source identity

The following SHA-256 values pin the inputs to these runs. The fwlive r1504
IPKs are private lab candidates; neither is a release artifact.

| Release | Baseline IPK | Lab candidate IPK | Signed-feed resolver IPK |
| --- | --- | --- | --- |
| 23.05.5 | `e143ca3bc3b532e5386d122cbff82163b9c2f1712c4885dea3f679de56787f87` | `401474828103972cd8d38ae61f3da84350a59391070193f1f7210b144e487ae4` | `d89557362d9954c962430f33445d8f0064705c46a3c2374501fd9a95e468f273` |
| 24.10.8 | `81c85c0ef39b036a6c644b48a0d2b7d0fdcdd037a6df613a4b8582b6b5dbe3d9` | `267923bcc356de2104c95ef1f977b5f6e7adcd5309c3fd23a9e1890cdb1aceeb` | `4025e003d3acd20c15811b5d02afa05e078563a527b33d578236bbfc9b28b996` |

The 23.05.5 and 24.10.8 signed `Packages` indices had SHA-256
`e70ee73a8fa703ef0e47c8224b4275db2f951249b883a9f9e30d4ac8e9a676eb` and
`06c954a1218b317cc73c870915ff689a47c47d15d4ae2f639f79af9585a4f43f`.
The prepared stock-IPK guest backing overlays were
`80cfc27801194493d3b91f096c5b31e5b859797b9bcc22357789980a9214ff35` and
`91db2228c3f21254876c90367cae502da332579b87732eefe00c03b3ae69a51b`;
the official compressed base images used by the earlier preparation were
`7da4854ce867474708bf562e003ea3924fe880acb6522e019a9a155a9b4d53d0` and
`1abb90f522f40990ba6507a936dace792668514025d2319d3e6173ec8d6dada3`.

The exact peer readers and local fixture binary SHA-256 values were
`b260de1f03ef4764f48f9fb0cf6cdb1e43b0d763b2ee16f66891b84ab88d53c4`
(rules), `8dbd4017b4faa87f8c4af167b1a3eb8db666a5470c298a7e1188ab3f89a2b21b`
(resolver), and `7c2e86ea84366dece800d28c00f399d5e0ee5727fcf1c2031c0335ef8a89fb00`
(local sink). Rebuilding with the pinned 25.12.5 SDK image and
[shared-admission/build.sh](../shared-admission/build.sh) reproduced all three
binary hashes. The source hashes
of `read-nft.c` and `guest/fixture.c` at this head are
`3450088fb9446aa403d306a6383e81f7db8f3cc337bc4a1b1475400350a4653a` and
`ab10000851480f8d46f88e8532b4b103fa1edd867e5cd357b9931c82263ac4ac`.
The guest worker files were compared byte for byte to the repository's
`rules.uc`, `resolve-stdin.uc`, `resolve.uc` and `guest-resolve/worker`; their
SHA-256 values are respectively
`7610abec643a0a270af76d170ff2c8cc9f54e3d0f05ea69d90c21227ce0e45f1`,
`89c49ce2926a3a7c477a2cb0b4363b0ab666ec6fda328a18fd4b9a870fc639c7`,
`b22bebe5421ca18c9e2d7ebcc712839ed61bd79e9da982523db3d61239655521`, and
`c09749ecf304fe1407269acd15c3d5281c98d337b97acfa77631a59c2d7ba3ae`.

The recorded local HTTP helper was built with Ubuntu GCC
`13.3.0-6ubuntu2~24.04.1`. The source basename affects its unstripped ELF
identity; the tested bytes are reproduced in that toolchain by:

```sh
cp experiments/ucode-rpcd-pidns/installed/legacy-x86/loopback-http.c /tmp/fw1500-loopback-timeout.c
gcc -static -Os -Wall -Wextra -Werror /tmp/fw1500-loopback-timeout.c -o /tmp/fw1500-loopback-timeout
sha256sum /tmp/fw1500-loopback-timeout
```


## Reproduce with offline inputs

Start from the release-specific prepared baseline overlay and local IPKs
identified above. Use an isolated Q35 x86/64 guest, one vCPU, no network
device, and a read-only fixture disk. The setup refuses another board,
release, architecture, baseline version or writable fixture mount. It verifies
the pinned IPK, index and worker hashes and the index signature before package
installation. Discard the guest if interrupted or if a check fails.

Build `fixture`, `reader-rules` and `reader-resolve` with the pinned SDK and
[shared-admission build](../shared-admission/README.md#run-the-checks). On
23.05.5 also build the loopback client using the command above. Create an
offline fixture directory with `baseline.ipk`, `candidate.ipk`, the matching
`Packages`, `Packages.sig`, and versioned resolver IPK. Copy
`legacy-x86/setup.sh` to its root. For the optional service-stop check, build
the release-specific `stop-guard` using `legacy-x86/build-stop.sh` in the pinned matching SDK with `experiments/`
mounted at `/src` and an empty output mounted at `/out`; copy it to `peer/`.
Its SHA-256 must be
`fdaac379cdd2af1baecfae0357c52f85c24a3721da131811f9b0de9d97d50c35`
for 23.05.5 or
`97eb7538b65412edf7e2d24f4e7b317c9b76631225c31795679f25c3f063833c`
for 24.10.8. The SDK image digests are pinned by the
[legacy package builder](../../ucode-rpcd-poll/legacy/package/build.py).
The `peer/` directory must also contain:

- `guest-check.sh` and `dispatch.sh` from `legacy-x86/`, and `stage.sh` from
  this `installed/` directory.
- The three built native readers/fixture, and the four matching worker files
  named in the input section above.
- On 23.05.5 only, the pinned `loopback-http` binary.

Place that directory on the read-only guest fixture disk at `/mnt/fixture`,
then run one of the following as root:

```sh
# Deadline-only check; no stop guard is needed.
sh /mnt/fixture/setup.sh --disposable-qemu
# Also check guarded rpcd service stop.
sh /mnt/fixture/setup.sh --disposable-qemu --stop
```

The setup installs only the signed resolver and lab candidate into the disposable
overlay, exercises the guarded peers, and reinstalls the baseline IPK.

The consolidated fixture was replayed on fresh overlays of both releases. On
23.05.5 the client, resolver, rules and second-resolver observations were
104, 305, 503 and 303 cs; on 24.10.8 they were 100, 306, 505 and 304 cs.
Both exited zero and powered down after the same restoration checks. The
23.05.5 fixture-image and serial hashes were
`053c09d7132f2bc5e911687d7c1e050ba89c162a7fb3eef3205e7865471a7591` and
`c1a1c649879f9eb9bc1b0960ec32e7b5cd7abab902fe237eb046c3aa2eeca3ac`.
The 24.10.8 fixture-image and serial hashes were
`02dc42e991b865e5f45a86b7acd9c2b0ae90b2e3c14d137e813a7f45f4007f68` and
`247c7e09c765907c1f271368b0e9e30cc6d6d1311dd0b1eb47d3e500fec8fe11`.


## Guarded service-stop replay

A private guard overlay derived from the existing fixed legacy poll launcher
adds the same parent-death check for `rules` and `resolve`. It retains each
release's legacy collector settings and is pinned before the bind mount. It
is an experimental overlay; the installed legacy package itself is unchanged.

In fresh networkless guests the two authorized methods were held by the same
controlled private fixture while the original slot inodes and both complete
owner/reader/PID-namespace chains were pinned. Stock rpcd stop removed both
chains and freed both slots before either method deadline. On 24.10.8 this
was observed 4 cs after stop and 8 cs from launch; on 23.05.5 it was 4 cs
after stop and 7 cs from launch. The held firewall lock and local sink were
still active at observation. A new app session after rpcd start recovered
both normal methods, and the guard, companion, ACL, signatures, status,
configurations and baseline IPK passed restoration checks. Both guests
exited zero and powered down. No unguarded comparison, external DNS, real
hardware or other architecture is covered.

The 23.05.5 fixture image and serial SHA-256 values were
`24434896f6e9facf31be678bd457da7b477d45e2f3183703d036305ab9d0893f` and
`875a70047837a6ae4a81e24c22f6e4add8f528ab899a89607d486d70add4ca4f`; the
24.10.8 values were
`325131c4e6f64677aec0265e1aa105d6f45fc0bec3a31decc5a8debaf269712b` and
`b03c849b3d423d09cacfbec0e433fe3d6d667e2218c6648445bee1d47b2c2585`.

A separate fresh 24.10.8 guest replayed the deadline-only invocation without
a stop guard and passed the existing checks and baseline restoration. It exited
zero and powered down. Its fixture-image and serial SHA-256 values were
`b9ec6df84194681cf851af6b3f81f1d28ed8700ce6111a68821823dafee3627c` and
`5eaeb30cb25f07dc30875aeb008cfbda12159688b945b1187a5ad47db0dc93a5`.
