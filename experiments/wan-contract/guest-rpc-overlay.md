# Private WAN writer behind the installed RPC owner

This opt-in harness is a lab prototype, not a packaged writer. Use a fresh, isolated,
single-user OpenWrt 25.12.5 x86/64 Q35 guest. It temporarily restarts rpcd,
creates two rpcd logins and bind-mounts a wrapper over the package executable.
It never invokes a real firewall reload or changes the live firewall. The
read and write permissions are the unmodified `luci-app-fwlive` stock ACL.
Discard the disposable guest if cleanup fails or the harness is interrupted.

From the repository, snapshot the bundle and its SHA-256:

```sh
sh experiments/wan-contract/guest-rpc-bundle.sh > fixture.tar
sha256sum fixture.tar
```

Stage it in a root-owned mode-0700 `/tmp/fw1505-rpc`, on an offline guest
with stock LuCI and the previously verified 0.1.61-r2 candidate installed:

```sh
mkdir -m 700 /tmp/fw1505-rpc
cd /tmp/fw1505-rpc
tar xf /path/to/fixture.tar
sh guest-rpc-overlay.sh --disposable-qemu
```

The harness checks the package version and the executable, helper and ACL
hashes of the prepared r2 candidate with request-budget owner before any overlay. A byte-pinned copy of
the installed executable is kept in a new private directory. A separate
companion changes only the paths needed to load the original packaged helpers
from its temporary location. The wrapper forwards every method except the two
WAN writes to that companion; it invokes the narrow private fixture adapter
for Enable and Disable. It keeps the stock six signatures and verifies the
native logging status before and during the overlay.

Temporary loopback HTTP sessions test both denied write calls for a read-only
role and Enable/Disable/Enable for a writer with the stock app grants. The
harness compares the complete private fixture inventory across denied calls,
then checks masks, baseline and generation after authorized calls. A separate
direct call to the same adapter's restore action simulates removal only in
that private fixture. It is not an actual package uninstall, prerm execution,
real fw4 application, or proof of equivalence under concurrent writers.
Direct local ubus clients are a distinct trust boundary from these HTTP roles.

Cleanup removes the owned overlay, restores the original rpcd configuration,
restarts rpcd and checks installed executable, helper, ACL, six signatures,
status, firewall/system/network config and real WAN marker hashes. Any cleanup
mismatch reports failure rather than claiming restoration. The fixture's
pre-transaction zone selector and narrow DTO mapping remain limitations: no
result here authorizes routing production writes through the adapter.

## Disposable guest result

A networkless 25.12.5 x86/64 Q35 guest with the pinned r2 candidate passed
the complete loopback test. The read-only session was denied both methods
without private fixture path or file-content changes. The writer session enabled, disabled and enabled
the private WAN mask; the same fixture adapter then restored its baseline.
The executable, six signatures, native status, configuration, ACL and real
WAN marker checks passed at cleanup, and the guest powered down cleanly.
The tested fixture archive SHA-256 was
`7291c755f6904c4ca2397a8742ef6123d6188f4a83aa0adc0b00a4d380384813`.
The raw serial transcript is lab evidence, not part of the release package.
These results do not establish real-firewall or package-lifecycle behavior.
