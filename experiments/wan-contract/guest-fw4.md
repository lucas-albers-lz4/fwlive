# Direct WAN writes with a running guest firewall (#1505)

Use only a disposable OpenWrt 25.12.5 x86/64 Q35 guest on a restricted
network with an expendable overlay and console access. This test changes
the running guest firewall, temporarily bind-mounts a file over
`/etc/config/firewall` and reloads fw4. Exclude other writers, package
activity and concurrent reloads. Discard the overlay after the test,
including on failure. Cleanup cannot recover from a hard stop.

The lab image has an anonymous WAN at zone index 1 with log mask 1,
a `forward_wan` chain containing a jump to `drop_to_wan` and one
`reject wan forward: ` log prefix. The firewall file must fit the
[private writer fixture](direct.md). Both default UCI staging and
override paths for the firewall must be absent.

Copy `guest-fw4.sh`, `test-lifecycle.uc`, `lifecycle.uc`, `state.uc`, `lock.uc` and
`direct.uc` to a new root-owned mode 0700 directory in the guest. Run
the following there as root.

```sh
cd /tmp/fw-reload
sh guest-fw4.sh --disposable-qemu
```

The writer commits into a private copy. The harness waits for its
unlocked reload callback and checks that a separate descriptor can
acquire the lock. It mounts the resulting file over the guest firewall
file, runs `fw4 check` and `/etc/init.d/firewall reload`, inspects the running nftables
chain, then removes the mount before acknowledging the callback.
An unexpected check result aborts the worker. The exit trap attempts to unmount
and reload the original configuration. The worker receives the service
outcome through a file published by rename after unmount.

On 25.12.5 r33051-f5dae5ece4 the log rule count went from one to zero
on Disable, back to one on Enable and to zero on restore. The full
effective UCI view matched the initial view with only the WAN log
option removed after Disable and restore. The original firewall file
compared byte for byte and the final reload restored the initial rule.
Changing the expected Disable count to one forced a failure after
reload. The original file hash, absence of the mount and restored
logging rule were checked before repeating the successful run.

## Rejected reloads and recovery

On the same disposable image, opt in to the additional fault cases.

```sh
sh guest-fw4.sh --disposable-qemu --recovery
```

This temporarily moves `/var/run/fw4.state` into the private fixture
while the mounted configuration passes `fw4 check`. The service must
exit 1 and report that the firewall does not appear to be loaded. The
harness puts the state file back before resuming the waiting writer.
No other process should manage the firewall during this test.

| Request | Private configuration after rejection | Running WAN log rule |
| --- | --- | --- |
| Disable | Reverted to mask 1 | Present |
| Enable | Reverted to an absent option, saved marker retained | Absent |
| Restore | Off value committed, marker retained | Present until retry |

A fresh restore then reported no UCI change, reloaded successfully and
retired the marker. The test checks generations, both staging areas,
the complete CLI view and the running rule count. A separate interruption
test sent TERM just after moving the state file. The state file returned,
the bind mount was gone, the original file checksum and WAN rule passed,
and the recovery sequence ran successfully again. A second test forced
unmount to fail during that interruption. Cleanup still restored the
state file byte for byte, stopped before reloading the mounted input,
and left the temporary directory intact. The lab operator then unmounted
the file and reloaded the original configuration.

### A zero service status can hide rejection

The last Enable case adds a deliberately invalid nftables include to a
copy of the committed on-mask file. The original private commit remains
unchanged. The harness mounts this faulty copy and runs `fw4 check`.
Rejection skips the service call and sends the failed result back to
the writer. The writer rolled back Enable, retained the saved marker
and recovered on a fresh restore. The WAN log rule stayed absent.

The diagnostic then submits the same rejected input to the service
independently of the writer. On 25.12.5 the service emitted a syntax
error naming the include, yet returned 0. The running chain stayed off.
The harness reports the actual status and checks the rule count before
reloading the unmodified original.

The shipped shell helper relies on the service status. Preflight caught
this particular rejection in the lab. The check and reload are separate
operations, so a change between them or a runtime failure can still
leave the applied state uncertain. Verifying the applied state remains
a packaging gate.

The harness runs the service outside ucode. It does not install the writer,
exercise rpcd or measure packet delivery.
