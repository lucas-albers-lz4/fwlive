# Active split-peer app-qualified downgrade

A fresh one-vCPU 128 MiB networkless 25.12.5 Q35 overlay used the same pinned
r1620 app, 1-r3 runtime, local stock r2 APK, signed resolver module and
controlled Rules/PTR waits as [the ordinary stop check](active-stop.md).
This lab used a private **unsigned** local index containing the r1620 app and
1-r3 runtime. APK selected the runtime automatically for the exact app
version and the fixture asserted it was not independently pinned in world.
No public feed or release key was used.

Both native reader/namespace chains were pinned and their FD 6 descriptors
pointed to distinct original peer slots; both slots were occupied. While both
were held, installing the local r2 app caused APK to purge the auto-selected
runtime. The old native readers, namespace-init processes, owners and slot
inodes survived that package action. The fixture immediately invoked the
actual `/etc/init.d/rpcd stop` boundary. It observed the old daemon and both
pinned chains and namespaces gone and both original slots free within 5 cs
of stop and less than three seconds from launch. Both original HTTP clients
returned transport exit 4 with zero bytes; no typed reply is claimed.

No additional request was initiated during the app downgrade and drain. The
old local r2 app predates the peer pool, as does published v0.1.61-r1: neither
is claimed to honor those slots or exclude another stock request. In
particular, this observation does **not** establish that downgrade and stop
form an atomic admission barrier. After the drain, the fixture restored the
local DNS and UCI lock, then started rpcd. Its login helper explicitly
restarted rpcd again before a new authenticated login. Stock Rules, PTR and
the denial checks recovered. The original r2 app,
ACL, firewall, network, rpcd config and APK world were restored. The guest
exited zero and powered down.

Reproduce by applying `guest-active-app-downgrade.patch` to the exact
ordinary-stop fixture staged as `guest-active.sh`; the generated file must
match SHA-256
`11934ecd5c2b9f9e8b9a22c1e100e02dfac3949f4a014164fb3de514c55b924c`.
The fixed operation in this run was `downgrade`; the other case in the
scratch-derived script was not exercised here. Stage a private local index
made with the pinned SDK's `apk mkndx --allow-untrusted` over the exact two
trial APKs, as well as the pinned signed resolver index and other inputs in
`active-stop.md`. This run's unsigned index SHA-256 was
`b933891879ec2d386b353e89b37844b8b7638ba71e09d81c3c4269477b43e018`;
the fixture disk was
`c3af30ec34fc1b908113105c2946cbee654e0ac84f5c28759db6ef61004429b9`
and raw serial log was
`4ebf37a85a0c413868e36e35d4d8a6fbc474bde7938fa1c60a0141ae42e9e9ae`.
Local inputs and transcript are retained under
`/home/lalbers/.cache/fwlive-release/peer-active-app-downgrade`.

A separate direct `apk del fwlive-poll-runtime` attempt did not purge the
runtime because APK kept it through dependency resolution; that earlier
attempt does not prove a purge. Neither case establishes behavior on physical
routers or an uncoordinated package action with unrelated clients.
