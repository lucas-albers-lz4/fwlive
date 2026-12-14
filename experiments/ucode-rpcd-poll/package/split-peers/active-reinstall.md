# Active split-peer runtime reinstall and managed stop

This is a separate one-vCPU 128 MiB networkless Q35 run with the exact r1620
app and 1-r3 runtime and the same image, signed resolver module, authorized
sessions and controlled local waits as [the ordinary stop check](active-stop.md).
It is not an app downgrade or a physical-device test. Reproduction applies
`guest-active-reinstall.patch` to a scratch copy of the exact ordinary-stop
fixture staged as `guest-active.sh`; the resulting file must have SHA-256
`2c1e9fbf7d7f4c16ee4baec858cc5ed074eb8b4b54130f26b64bf74f4e91da87`.
The fixture fixes `operation=replace`; its dormant purge branch was not
executed in this run and is not an instruction to use direct purge.

Each held native reader's FD 6 pointed to a different canonical peer slot.
The test reinstalled the same 1-r3 runtime APK while both readers and their
namespace-init processes were alive. The runtime guard inode changed, but
both original chains and both slot inodes remained pinned. It then invoked
ordinary `/etc/init.d/rpcd stop` as the managed boundary. The fixture
requires less than 250 cs from launch before stop, and less than 300 cs
from launch after both chains and namespaces disappear and both slots are
free. The replay observed 8 cs before stop and 13 cs after drain (5 cs
from stop). No new request was issued, and rpcd remained absent, until the slots
had drained. The original HTTP clients were awaited
afterward; both returned exit 4 with no body. This does not establish that
those existing TCP connections were absent during drain.

After the drain, the fixture starts rpcd; its login helper explicitly
restarts rpcd again before obtaining a new session. Native Rules and
loopback PTR succeeded and
stock denial checks still passed. Both original slots were free with unchanged
inodes. The local r2 baseline, ACL, firewall, network, rpcd configuration and
package world were restored; the guest exited zero and powered down. No claim
is made that the older published r1 package, which predates the peer pool,
shares these slots.

- Fixture disk SHA-256: `38a330fa3b0568481acb1f6439c713dc969685a8257e5dc31eb8c41698fe9d1c`
- Raw serial SHA-256: `801e279af3538d12f2be03fd5406b97f8f98db9f70db8774447ccf9f2625d851`
- Original failed path-spelling preflight and successful retry are retained at
  `/home/lalbers/.cache/fwlive-release/peer-active-replace` and
  `/home/lalbers/.cache/fwlive-release/peer-active-replace-retry`. The hardened
  replay is at `/home/lalbers/.cache/fwlive-release/peer-active-reinstall-review`.

Direct `apk del fwlive-poll-runtime` in a separate active probe did not remove
the runtime: APK reported it was retained by package resolution. That
attempt exited before the managed-stop assertions. It is not evidence of a
successful purge. A controlled app-qualified downgrade or a managed stop
before removing a package is a separate lifecycle path.
