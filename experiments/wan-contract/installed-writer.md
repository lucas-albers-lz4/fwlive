# Installed-owner fixture candidate

This is a lab-only contract step. It does not replace an installed RPC or
prerm writer, touch stock grants, use the live firewall configuration or
perform a firewall reload. `installed-fixture.uc` routes enable, disable and
restore through the same `transactFixture` and a stub reload recorder. It
requires a disposable OpenWrt 25.12.5 Q35 guest and a root-owned, private
`/tmp/fw1505.XXXXXXXX` fixture. It rejects other configuration layouts and
only maps the characterized two-anonymous-zone fixture response. The
response selector is inspected before the transaction, so concurrent changes
are not characterized. An unknown native result exits nonzero without a
stock-looking body; this is not a complete implementation of the RPC API.

`installed-map.uc` maps simple success and reload failure to the shell RPC
shape; successful restore emits no body and exits zero. Other errors,
including pending changes, missing or ambiguous zones, marker errors, races,
lock errors and failure to retire a baseline, remain intentionally unmapped.
The reload-failure DTO does not expose the native rollback flag because the
shell response does not expose it. The comparison below measures committed state separately from the response.

`guest-installed-writer.sh --disposable-qemu EXPECTED_HELPER_SHA256` runs
only from `/tmp/fw-direct`. Stage this script plus `installed-fixture.uc`,
`installed-map.uc`, `direct.uc`, `lifecycle.uc`, `state.uc` and `lock.uc`
in that directory on a fresh isolated guest with the package installed. The
helper digest must be supplied independently for that package. The script
compares normal and repeated actions, failed Enable and Disable reloads,
failed Restore and its retry. It verifies responses, exits, committed private
UCI, marker and reload records, and all staging paths. An already-restored
mask retains the native generation increment on retry to supersede older
native intent. The shipped shell keeps its previous generation on that
no-write retry. Both retire the marker on success and preserve the restored
mask.

An installed OpenWrt 25.12.5 Q35 run passed all eleven checks and the
standalone mapping test. It verified original firewall, rpcd and package ACL
hashes and powered down cleanly. The input archive SHA-256 was
`b7d52db233948cc6c8b991b0c5574cfc910df89f05866d5e440dd8ff7531133e`. It does not
exercise HTTP, rpcd ACL enforcement, live fw4 reload, or package lifecycle.
The host-only mapping check is `ucode -S test-installed-map.uc`.

A future installed-owner test needs a separate reviewed overlay harness. It
must first verify board, release, target executable hash and mount identity,
refuse pre-existing overlays, preserve the packaged owner's six signatures
and stock read/write ACLs, then bind a fixture-only dispatcher over the same
executable. Route only the two write methods to this candidate and forward
all other methods to a pinned companion. A separate fixture-only prerm entry
must invoke the same transaction writer, without opening real system UCI or
changing installed package hooks. Verify allowed and denied HTTP sessions,
pre/post hashes and mount removal, and discard the guest on failed cleanup.
That harness is not implemented here: the narrow mapper and unlocked selector
are not ready to serve a real installed RPC. Applied-fw4 and upgrade,
reinstall, downgrade and uninstall behavior require separate proofs before any
package activation.
