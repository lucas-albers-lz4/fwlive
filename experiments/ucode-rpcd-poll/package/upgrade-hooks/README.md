# APK upgrade hook ordering

The Poll package needs to account for active workers as the package manager
replaces its files. This fixture measures apk-tools behavior without touching
rpcd, the ACL, or WAN state. It uses four unsigned marker packages on a
disposable networkless OpenWrt 25.12.5 x86/64 Q35 guest.

## Repeat the fixture

Use the pinned SDK image in `build.sh` on a Linux x86/64 Docker host.

```sh
out=$(mktemp -d /tmp/fwlive-apk-hooks.XXXXXX)
experiments/ucode-rpcd-poll/package/upgrade-hooks/build.sh "$out/fixture"
mke2fs -q -t ext4 -d "$out/fixture" "$out/fixture.img" 12M
```

Boot a fresh guest from a private writable overlay on the
[stock OpenWrt image](https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/),
with no network adapter and the fixture image attached as a second
read-only virtio disk. In the serial console, run:

```sh
mkdir -p /mnt/fixture
mount -o ro /dev/vdb /mnt/fixture
cd /mnt/fixture
sh ./guest-run.sh --disposable-qemu
poweroff
```

The guest verifies the bundle, installed APK version, exact hook trace and
marker bytes after each transition. It removes the probe package and compares
the package world and firewall, network and rpcd config hashes. Discard the
writable overlay after the run.

## Observed behavior

With apk-tools 3.0.5, the incoming APK supplied both upgrade hooks during
a version upgrade, a downgrade and forced same-version reinstall. Its
`pre-upgrade` read the previous marker and its `post-upgrade` read the
replacement. Both hooks were absent during downgrade to the hookless APK.
The r3 `pre-upgrade` exited 1. Apk returned 1 and still installed r3, replaced
the payload with its marker, and ran its `post-upgrade`. The next upgrade
completed successfully. The guest assertions passed and the guest powered down.

The replay used a one-vCPU 128 MiB guest. Its fixture image SHA-256 was
`b64d062e952156dccd8b9eb4003857ea70109f3c46d13489d042bb30b70f0819`.
The serial transcript SHA-256 was
`c7999deca7ecbca2f2ace45c6cdd1bffe2236e27dc5458f47b1434471f46ab77`.

## Implications for Poll

- A script that drains the service before explicitly invoking apk can stop
  before replacement if the drain fails. The existing [manual-drain
  fixture](../integrated/README.md#drained-upgrade-and-rollback-between-lab-apks)
  shows the successful path. An incoming upgrade hook alone cannot make
  this guarantee or cover direct rollback to a previously published APK.
- The public LuCI package is architecture-independent, and the private Poll APK's
  guard is a native executable. Prototype a separate architecture-specific
  runtime with stable admission state outside the package payload. Test
  app replacement and rollback with active Poll requests before qualifying
  that design. Test runtime upgrades separately, including how old requests
  retain compatible files until they finish or hit their deadline.
