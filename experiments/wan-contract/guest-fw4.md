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
file, runs `fw4 check` and `fw4 reload`, inspects the running nftables
chain, then removes the mount before acknowledging the callback.
A failed check aborts the worker. The exit trap attempts to unmount
and reload the original configuration.

On 25.12.5 r33051-f5dae5ece4 the log rule count went from one to zero
on Disable, back to one on Enable and to zero on restore. The full
effective UCI view matched the initial view with only the WAN log
option removed after Disable and restore. The original firewall file
compared byte for byte and the final reload restored the initial rule.
Changing the expected Disable count to one forced a failure after
reload. The original file hash, absence of the mount and restored
logging rule were checked before repeating the successful run.

This exercises real reloads from the private writer's output. The
harness runs the reload outside ucode. It does not install the writer,
exercise rpcd, measure packet delivery or prove rollback on a real
reload error.
