# Active Poll runtime replacement and removal

The noarch app owns the admission helper used by both 25.12 Poll
companions. It creates a root-owned, mode-0700 pool under
`/var/run/fwlive-poll-admission` and two root-owned, mode-0600 lock files.
The helper checks each file's type, ownership and mode, and opens valid
existing slots without truncating or replacing them. Neither APK owns
these inodes. A reboot ends this pool's lifetime.

The existing Poll authorization runs before admission. The native
workers retain their slot descriptor until exit, and the stock fallback
uses the same pool when `flock` is available. A stock-only platform
without `flock` can use its original fallback when the pool is absent.
Guarded collectors keep their original timeout and the runtime no longer
uses a pre-deinstall hook to control admission. Removing the runtime
while a collector is active can prevent publication of its response
because the publisher executable belongs to the runtime.

Run `sh build-feed.sh --disposable-qemu NEW_OUTPUT FEED_CACHE SDK_VOLUME`
with the pinned offline SDK inputs described in [the feed
candidate](feed-candidate.md#offline-sdk-and-guest-evidence). Boot a
networkless 25.12.5 Q35 overlay with the pinned r2 baseline installed.
Stage the candidate app, runtime and `active-runtime-transition.sh` on a
read-only disk mounted at `/mnt/fixture`. Install the candidate pair
from that disk without external repositories, restart stock rpcd, then
run from the fixture mount.

```sh
sh ./active-runtime-transition.sh --disposable-qemu /mnt/fixture/runtime.apk
```

The fixture verifies two authorized stock HTTP Polls pin both native
collector start times and FD-held slot identities before touching APK.
It requires a runtime guard inode change on reinstall and executable
absence on purge. The original rpcd and collectors must still be present,
the original logd must remain paused, and a third authorized Poll must
return `poll_busy` over the same slot inodes. After replacement it
resumes logd and checks that both requests complete. After purge it
keeps logd paused until both requests return `log_read_failed` and their
slots become free. Both cases require a fresh authorized Poll to read
a new known row.
The outer guest wrapper reinstalls the baseline app through APK and checks
its initial owner, ACL, firewall, rpcd configuration, package world,
signatures and `logging_status`.

## Observed on stock Q35

The offline 25.12.5 SDK built unsigned app
`1ab852254bdc11a8a6a574407914e17190f622bd9ebb1e0f70e893d806c6f0c9`
and runtime
`89df967d16770893c682e5ab755e9692a6896ebc892e89ce187b725a0eb94f45`.
The exact pair ran on one x86/64 Q35 vCPU at 128 MiB without a helper
overlay. Both real APK transitions preserved the original process and
slot identities and returned busy to the third authorized request
within 90 ms of the admission sample.

After same-version runtime reinstall, both old requests completed
when logd resumed. After runtime purge, both old requests returned
`log_read_failed` and released the same slots within 5,030 ms of
the admission sample while the original logd was still paused.
A fresh Poll recovered through the guarded path after replacement
and the fallback after removal. The exact baseline was restored,
the fixture exited zero and the guest powered down.

The fixture image SHA-256 was
`8cd1cfac8ed7bb81c43d743cea32946a2db9024b050767a36ef6aeac9e6f5ff0`.
The serial SHA-256 was
`f392713de75b44519c5d60805118cc22c87b77db568d96c8cf23d879cfa63ef2`.
Active app replacement and a version-changing runtime upgrade remain
separate checks. The test used the local unsigned APKs and stock loopback
HTTP.
