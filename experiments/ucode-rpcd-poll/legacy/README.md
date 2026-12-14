# Legacy installed poll owner-loss experiment

The private overlay exercises the installed legacy System Log path of the
released fwlive IPKs on OpenWrt 23.05.5 and 24.10.8 x86/64. The stock ACL,
legacy authorization module and app configuration remain the authority for
the source. The fixture logs in through loopback HTTP with the stock System
Log and fwlive read roles and verifies a direct `log.read` call is denied.

The staged companion supplies the authorized source JSON to a direct
collector with a here-document. The collector is derived from the pinned
installed legacy module. It retains source identity checks before capture
and immediately before publication. The separate deadline budgets are
5.5 seconds for live logd, 2 seconds for the file worker, and 1 second for
publication. A file worker's valid status 3 survives publication.

The native guard uses fixed executable paths for the companion, collector,
`ubus`, file worker, and spool publisher. It arms parent-death handling at
each direct edge. The file mode exists only in the 24.10 build and accepts
a clamped line count and decimal device/inode fields. The file worker
re-reads the configured path and verifies the opened descriptor. The guard
without the legacy build flags has byte-identical host output to the
existing modern guard when compiled with the same options.

## Local build and test

Use the release from the [23.05.5 SDK and images](https://downloads.openwrt.org/releases/23.05.5/targets/x86/64/) or
[24.10.8 SDK and images](https://downloads.openwrt.org/releases/24.10.8/targets/x86/64/).
Set `release` and `image` to a matched pair below. The digests identify the
local OpenWrt SDK images used for the network-disabled build.

| Release | `ghcr.io/openwrt/sdk` digest |
| --- | --- |
| 23.05.5 | `sha256:1fcab6603d5686bf4127d4f4dc863c89463317d3a7acd815845a818ffe0c508f` |
| 24.10.8 | `sha256:b28d5e4087dbd3f815a8bf5440a11e54e6bbd3d7400c3729d872e7940a4a77c1` |

```sh
lab="$PWD/experiments/ucode-rpcd-poll"
out=$(mktemp -d /tmp/fwlive-legacy-guard.XXXXXX)
docker run --rm --pull never --network none \
  -v "$lab:/src:ro" -v "$out:/out" "$image" sh /src/legacy/build.sh "$release"
tar -cf "$out/fixture.tar" -C "$lab" reply-budget.uc -C "$lab/legacy" \
  guest-check.sh stage.sh read-authorized.uc
```

Start a fresh networkless x86/64 Q35 overlay with UEFI, 384 MiB RAM, one
CPU, and the matching released fwlive IPK already installed. Present the
bundle and guard on a private read-only fixture volume. Extract the bundle
into an empty `/tmp/fw1502` and run `sh guest-check.sh --disposable-qemu
/mnt/fixture/guard` from that directory. The script checks the release,
installed owner and worker checksums, package ACL, stock login, empty UCI
staging, and clean mount state. It records each overlay identity before
mounting and checks the mount count and identity before unmounting. Power off and discard the overlay.

| Release and source | Kernel | Old chain absent after stock rpcd stop | Time from launch |
| --- | --- | ---: | ---: |
| 23.05.5 live logd | 5.15.167 | 1 cs | 3 cs |
| 24.10.8 live fallback | 6.6.144 | 1 cs | 4 cs |
| 24.10.8 configured regular file | 6.6.144 | 1 cs | 4 cs |

The live checks kept the original identified logd paused until the old
rpcd, owner, collector, and fixed ubus worker were gone. The file check
used the installed reader after adding a fixed 1.5-second fixture wait at
entry. An ordinary regular-file snapshot succeeded before the held request
and again after removing the fixture wait. Each case required a fresh stock
HTTP session and a marker reply after restart. The guests restored file and
configuration hashes, the existing ACL and all six method signatures, then
powered down after the fixture exited zero. These timings are guest-clock
observations for the controlled holds. The file case exercises a sleeping
worker with a known parent and regular file. Filesystem waits in
uninterruptible sleep, arbitrary descendants, a legacy `log.read` grant,
and packaging or deploying the overlay remain separate.
