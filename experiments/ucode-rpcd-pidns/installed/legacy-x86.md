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
clock measurements for one controlled run per release. Neither installed rpcd
restart under live peer calls, real external DNS, low-memory operation, nor
other architectures were exercised. The client timeout itself did not stop the
workers; the method deadlines did.

The 23.05.5 stock `uclient-fetch` lacks the required header option and the
guest lacks a `timeout` applet. That run used a small fixed loopback-only HTTP
client with a finite socket timeout; 24.10.8 used stock `uclient-fetch`. No
external traffic was used. The consolidated guest check, setup and loopback client are retained under
`legacy-x86/`. Input acquisition and full independent review remain open.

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
`legacy-x86/setup.sh` to its root. Its `peer/` directory must contain:

- `guest-check.sh` and `dispatch.sh` from `legacy-x86/`, and `stage.sh` from
  this `installed/` directory.
- The three built native readers/fixture, and the four matching worker files
  named in the input section above.
- On 23.05.5 only, the pinned `loopback-http` binary.

Place that directory on the read-only guest fixture disk at `/mnt/fixture`,
then run `sh /mnt/fixture/setup.sh --disposable-qemu` as root. The setup
installs only the signed resolver and lab candidate into the disposable
overlay, exercises the guarded peers, and reinstalls the baseline IPK.

The consolidated fixture was replayed on fresh overlays of both releases. On
23.05.5 the client, resolver, rules and second-resolver observations were
101, 304, 503 and 303 cs; on 24.10.8 they were 101, 306, 505 and 304 cs.
Both exited zero and powered down after the same restoration checks. The
23.05.5 fixture-image and serial hashes were
`2387404a2cd1221923a0744652d14d475e86e8bc24b7f9d3883b24083e9c57e7` and
`cb04ab649eb731c52c58506ab7839a640355b922dab1ceae43c1cad6c7540984`.
The 24.10.8 fixture-image and serial hashes were
`a62cf1c73c6b0dcb9b11f0318ceb499bd5beb232b032e37c6542fae650baa9c0` and
`a5decad3fb55e64d4e18bce8fbbb0d3384162617f1bfe0666e4bb3556056b450`.
