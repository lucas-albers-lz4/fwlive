# Private APK hook dispatch fixture

This is a dedicated `fwlive-wan-hook-lab` test package, not a fwlive release,
feed artifact, or replacement for the installed package. Its prerm uses the
same action guards as the shipped package, then calls a fixed fixture-only
entry. That entry verifies a disposable OpenWrt 25.12.5 Q35 guest and a
root-owned private `/tmp/fw1505.LAB00001` directory before invoking the same
`installed-fixture.uc` native transaction used by the RPC lab. Its only
reload is a private stub; it cannot select the live firewall UCI directory.

Build only in an isolated 25.12.5 x86 SDK with networking disabled. Mount
this directory read-only at `/src`, an empty output directory at `/out`, and
run `/src/build.sh` from the SDK root. The tested local SDK image ID was
`sha256:681d8999b5f330b5f4dfd942fdd57a20891869b67b99d382285c8821a032728a`.
The two noarch test APKs used in the guest observation had SHA-256:

- `fwlive-wan-hook-lab-1.0-r1.apk`: `175365051e9c2dd05884419aa9b13425a8378dccae6cd4419ec4d9464e7ceb22`
- `fwlive-wan-hook-lab-2.0-r1.apk`: `5f70ac4e1f7b6eba60f2a6cd6d78ad2ac6d8e0e8972fd74ffc5e8fdc10fddff9`

Rebuilds can have different hashes. Independently record the output hashes
and supply them to the guest harness; never treat names as integrity checks.
The build output is a lab artifact and must not be published as a feed.

Use a fresh, networkless, single-user Q35 guest with the pinned fwlive r2
candidate and stock dependencies already installed. As root, create
`/tmp/fw1505-hook-lab` mode 0700, extract the archive from
`sh experiments/wan-contract/apk-hook-lab/guest-bundle.sh`, and copy the
independently verified packages there as `lab-1.apk` and `lab-2.apk`.
Run `sh guest-run.sh --disposable-qemu SHA1 SHA2` from that directory,
where the arguments are their SHA-256 digests. The harness refuses an
existing lab package, executable, fixture, or default firewall delta.
It uses APK with `--no-network` and no repositories and changes only the
isolated test package and private fixture. It checks the stock executable,
helper, ACL, rpcd/firewall/system/network configuration, package world,
real WAN markers and six RPC signatures on exit. Discard the guest on any
interruption or failure.

The harness enables a private padded-mask fixture, then checks actual APK
upgrade, reinstall and downgrade output while configuration, marker,
generation and stub reload record remain byte-identical and no restore runs.
On removal it checks the package's actual pre-deinstall dispatch and one
native restore. Another removal injects only a stub reload failure: the
committed off mask and marker remain for retry. Reinstalling the lab package
and removing it once more runs one retry and retires the marker. The recorded
counts verify one fixture restore per removal.

This checks dispatch of a purpose-built test APK, not the production package's
actual hook metadata, installed RPC authorization, real firewall reload,
packet behavior, crash recovery or concurrent writers. Those remain separate
activation gates; matching the guard structure here does not establish full
package-hook equivalence.

## Disposable guest observation

On a fresh networkless 25.12.5 x86/64 Q35 guest (one vCPU, 128 MiB), APK
reported the expected upgrade, reinstall, downgrade and pre-deinstall actions.
All private state and restore-count assertions passed, including the retained
marker after failed stub reload and its later successful retry. The original
padded mask was restored as `002`. Stock hashes and signatures matched and the
guest powered down cleanly. The tested fixture archive SHA-256 was
`cb6971c4c8919b966dd2875e75c8a02d0b939d64f93583cf1812f6f3835a0e4f`.
