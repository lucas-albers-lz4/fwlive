# Isolated rpcd ucode registration experiment

This is an opt-in guest-only fixture, not a package or migration. It registers
`fwlive_ucode_prototype.rules` alongside the unchanged shipped `fwlive` object.
It uses a distinct rpcd exec object as an asynchronous process supervisor:
rpcd's `ubus.defer()` callback is supported by the rpcd source pinned by
OpenWrt 25.12.5; that version also includes `request.defer()`. The wrapper allows at most two outstanding
calls and forwards no input or credentials. The worker object has no web ACL.

The fixed `/usr/libexec/fwlive-ucode-prototype-rules` executable must accept no
arguments, read no stdin, return one JSON object on stdout, bound its own work
and output, and exit nonzero on failure. This fixture does not include that
worker. The rpcd exec timeout is the final process deadline; verify the actual
configured rpcd timeout and child termination on the guest. This is not proof
of descendant cleanup, restart cleanup, session authorization, ACL separation,
production readiness, or result equivalence. Do not expose the experiment to
untrusted clients.

## Disposable guest procedure

Arrange console access and coordinate with the guest owner before changing the
VM. Install `rpcd-mod-ucode` and `ucode-mod-ubus` in the guest. Copy the two
fixture files and the independently reviewed worker to a staging directory on
the guest. Ensure all three destination paths below are absent first; do not
overwrite existing files. On the guest, as root, from the staging directory:

```sh
install -m 0644 fwlive-prototype.uc /usr/share/rpcd/ucode/fwlive-prototype.uc
install -m 0755 fwlive_ucode_prototype_worker /usr/libexec/rpcd/fwlive_ucode_prototype_worker
install -m 0755 fwlive-ucode-prototype-rules /usr/libexec/fwlive-ucode-prototype-rules
/etc/init.d/rpcd restart
ubus list fwlive
ubus list fwlive_ucode_prototype
ubus list fwlive_ucode_prototype_worker
ubus call fwlive_ucode_prototype rules '{}'
```

Check registration and compare the result to `ubus call fwlive rules '{}'` on
representative nft rulesets. While a deliberately delayed test worker runs, call
an unrelated rpcd method and check it stays responsive; exercise three
concurrent requests to check the cap. Separately test worker failure, invalid
JSON, missing worker and a hung worker until rpcd timeout, then check new calls
and child process cleanup. Restart rpcd during an active request and inspect
for surviving descendants. Never infer success from a timeout alone. Record
versions, timing, outputs and any gaps. Remove only the files installed for
this experiment, then restart rpcd and verify both prototype objects are absent
and shipped `fwlive` still works:

```sh
rm /usr/share/rpcd/ucode/fwlive-prototype.uc
rm /usr/libexec/rpcd/fwlive_ucode_prototype_worker
rm /usr/libexec/fwlive-ucode-prototype-rules
/etc/init.d/rpcd restart
ubus list fwlive
```

The `install` command and directories must exist on the guest; create missing
package directories only when needed, and avoid deleting pre-existing data.
The normal fwlive ACL grants neither prototype object. Do not add ACL grants.

References: [rpcd ucode example](https://github.com/openwrt/rpcd/blob/master/examples/ucode/example-plugin.uc), [rpcd exec supervisor](https://github.com/openwrt/rpcd/blob/master/plugin.c), and [request.defer addition](https://git.openwrt.org/project/rpcd.git/commit/?id=a545f008da91).
