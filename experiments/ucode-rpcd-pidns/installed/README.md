# Installed rules and PTR worker experiment

This opt-in 25.12.5 x86/64 Q35 experiment starts from the private
[r1503 poll admission APK](../../ucode-rpcd-poll/package/README.md). It
binds a private copy of that APK's installed shell companion and changes
only the `rules` and `resolve` dispatch arms. The single installed rpcd
entry point, six method signatures, polling and WAN methods, and stock
ACL are the starting point. The two peer slots live under the separate
root-owned `/tmp/fw1504` directory.

Both arms use their existing fwlive read grant through stock rpcd. The
resolver keeps the installed adaptive load check. The fixed readers use
the existing PID namespace and output caps from the
[shared admission experiment](../shared-admission/README.md). The owner
keeps the slot descriptor across reader execution and publication. The
adapter accepts only a completed reader stdout stream. A failed reader or
an admission miss returns `rules_unavailable` or `resolve_unavailable` in
the corresponding method envelope. A completed rules reply retains its
UCI data when nft enrichment fails. A whole-reader expiry can provide only
an empty unavailable response because it has no published snapshot.

## Disposable guest

1. Install the local r1503 APK on the stock 25.12.5 x86/64 Q35 overlay with
   one CPU, 128 MiB RAM and networking disabled. Install the official
   optional resolver module using the signed index and local versioned APK
   from the [pinned resolver proof](../native-resolver-deadline.md#reproduce-in-a-disposable-guest).
2. Follow the [shared admission build](../shared-admission/README.md) for
   the 5-second `reader-rules`, 3-second `reader-resolve`, and inert loopback
   `fixture`. Stage those, `rules.uc`, `worker`, `resolve-stdin.uc`, and
   `resolve.uc` with `guest-check.sh`, `dispatch.sh`, and `stage.sh` in a
   fresh, root-owned mode-`0700` `/tmp/fw1504`. Set the three native
   executables, the rules script, and the resolver launcher to `0700`.
3. From `/tmp/fw1504`, run `sh guest-check.sh --disposable-qemu`. It verifies
   the pinned package payload, compares the app reader and a log-only role
   through stock loopback HTTP, and protects its temporary login and bind
   mount. It uses an exclusive lock on the unchanged firewall file and the
   existing 127.0.0.2 DNS receiver for controlled local work. It then restores
   the original installed binary, companion, and configuration checks.

## Observations

The final 128 MiB replay matched the stock rules envelope and known
nonempty rules map semantically. It also matched the stock PTR reply for
`127.0.0.1`, a duplicate of that address, and `::1`. The log-only role
received stock HTTP JSON-RPC denial for both methods. A private `nft` shim
that exits immediately exercised a completed `no_backend` reply with
nonempty UCI labels and targets.

With an ordinary UCI file lock and the silent loopback DNS receiver,
the same session started both methods. The resolver HTTP client expired
at 101 centiseconds while both namespace readers still held their distinct
slot descriptors. The resolver namespace was gone and its exact slot was
reusable at 304 centiseconds. The rules slot remained busy at that point.
The rules chain was gone and its original slot was available at 504
centiseconds. The second resolver issued fresh loopback queries in a new
namespace, returned the typed unavailable reply, and released its exact
slot at 305 centiseconds from its launch. Both original slot inodes were
available, and ordinary responses matched with the same session and rpcd. The fixture restored the original companion,
ACL, status, signatures and configuration and the guest powered down.

This run measures cleanup after the method deadlines. For current view
behavior after a full worker expiry, see [view expiry](view-expiry.md).

## Guarded installed restart

Build the opt-in restart guard with the same pinned SDK as the shared
admission fixture. Mount `experiments/` at `/src` and the output directory
at `/out`, then run `sh /src/ucode-rpcd-pidns/installed/build-restart.sh`
inside the SDK. It derives the guard from the existing launcher, keeps the
installed companion and collector paths, and uses the same parent-death
check for the two peer methods. The original `poll` behavior remains part
of this guard. Run the same networkless Q35 fixture with
`sh guest-check.sh --disposable-qemu --restart /mnt/fixture/restart-guard`
from `/tmp/fw1504`. Present the guard on the read-only fixture volume.

Both real guarded requests held their distinct slot inodes immediately
before ordinary rpcd stop. The original daemon, both exec owners, both
readers, and both PID namespaces were gone and the slots were available
6 centiseconds after stop, 11 centiseconds from request start. The UCI
file lock and silent loopback fixture were still in place. Following
release and stock rpcd start, a fresh app session recovered ordinary
rules and PTR replies. The fixture removed only its overlays, restored the
installed checksums and six signatures, and powered down with exit zero.
This was a separate opt-in overlay run. Package activation remains open.
