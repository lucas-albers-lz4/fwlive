# WAN production integration review (#1716)

Keep the candidate on the private branch. The package demonstrates the
native write path and independent v2 removal. The public feed still
uses a different launcher. Copying the private WAN directory into that
feed breaks its toggle entry point.

## What changed after 895fd05

The status worker uses one observation of the effective file and staged
delta for both size decisions. It compares the file metadata again
before returning a result. The public helper still returns a string
stamp with a 256 KiB default. The private helper returns the stamp and
combined byte count with a 512 KiB default.

The toolbar explains that pending edits count toward the 256 KiB
Enable limit. An active configuration still exposes Disable up to
512 KiB. The transaction independently checks the selected identity,
input and projected output before it writes.

### Interrupted Disable

An off mask in UCI does not confirm that fw4 applied the change. In the
previous private package an interrupted Disable on a retained large file
left only the Enable size notice. The saved mask was 2 while the live
firewall still logged forwarded traffic.

The read-only status check compares the off mask and zone identity with a
recorded Disable. The off mask can be the target of the first write
or the previous value in a rollback plan. The reader checks the
generation before and after reading the plan.

A match displays an unconfirmed reload notice and a **Retry Disable**
button. The read creates no directories, locks or records. It adds
only a fixed blocker to the response. The plan stays on the router.

Retry uses the existing authorized Disable call. The owner still checks
admission, pending changes and current identity. The status observation
does not reserve a slot or authorize a write. A concurrent request can
still finish before the operator clicks.

Missing, malformed or mismatched records do not establish a pending
Disable. For example, interruption after advancing the generation but before
publishing intent leaves no matching record. The status reader cannot
classify this case. A lost reply alone never triggers another write.
The existing removal route remains available independently of the UI.

### Operator changes during reload

An unlocked reload can overlap an unrelated edit that changes the cost
of rewriting the file. At 895fd05, a host test confirmed a compensation
write of 524,289 bytes followed by unavailable status. Checking only
the size at the start of the transaction missed this case.

The private owner now inspects the current file again before publishing
a rollback plan. It checks the 512 KiB recovery allowance and passes
that snapshot to the writer for comparison. An oversized rewrite
preserves the operator edit and existing retry evidence. The result
reports an unconfirmed rollback with `changed: null`.

Host tests cover 524,288 and 524,289 bytes. The installed growth test
replaces the configuration during a failed reload, then checks the
import byte for byte. The retry applies the already committed off mask
without another configuration write.

## Reproduce

Use the [host comparison and recovery pair](integration-readiness.md#reproduce)
with `--recovery`. The two offline SDKs produced the same 83,100-byte
app APK, 4,322 bytes below the 87,422-byte simplified C1 reference.
SHA-256 `7cbdd44f91166a90a638541709ce8f4021d73bc8bfce8ae2bce6a282f2077bf7`.

The host test checks both status boundaries with an intervening staged
edit. It checks the mapper, launcher, ACL, package hooks, method discovery
and error replies against the four-fix WAN stack. Run the package input
test separately without `--recovery` to check the public string contract.

Use the [installed runner](owner-readiness.md#reproduce-the-installed-test)
with the new pins. Run each mode in a new result directory.

- `--budget recovery` tests the normalized boundary, failed compensation,
  interruption before reload or rollback, explicit retry and removal.
- `--reorder-recovery` interrupts owners and reverses reload order.
- `--budget dense` adds 4,500 disabled sections to 150 active rules.
- `--budget lists` adds 900 disabled sections with 13 addresses each to
  the same active rules.

For the last two modes only, the host allows 1,200 seconds for the
guest script. The rpcd deadline remains 30 seconds. After a lost reply,
the guest checks the committed mask, existing intent and baseline, and
a separate system RPC. It then observes the same transaction for up to
900 seconds without sending another Disable.

In Chromium on the x86-64 guest at 1,366 and 390 pixels, the test stopped
the owner before reload and separately after publishing rollback intent.
It restored the original worker before opening the page. Each explicit retry issued one write
and one refresh. The saved file stayed above 256 KiB, the live log rule
disappeared and the retry control gave way to the size notice.

The earlier uci/get denial during page setup remained.

## Dense configuration costs

These paired observations used the 82,547-byte snapshot build before
the retry notice and compensation changes. Each guest had one vCPU.
The x86-64 KVM guest had 128 MiB and emulated ARM64 had 512 MiB.
Both configurations retained 150 active rules. Only the disabled
sections and address lists differed.

| Guest | Disabled rules | Bytes | Status (s) | Disable reply (s) | Direct reload (s) | Late completion (s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| x86-64 | 4,500 | 394,183 | 0.10 | 28.56 | 29.22 | — |
| x86-64 | 900 | 391,582 | 0.04 | 2.87 | 2.71 | — |
| ARM64 | 4,500 | 394,183 | 2.47 | timeout at 30.10 | — | 513.28 |
| ARM64 | 900 | 391,582 | 1.09 | timeout at 30.09 | — | 51.15 |

Late completion measures elapsed time from the original request until
the guest observed intent removal. The guest then verified the saved
mask, applied WAN logging rule, active rule count and marker cleanup.
The test skipped the separate direct reload after a timeout.

The direct x86-64 reload took about as long as the full Disable in
both cases. The comparable file sizes had very different processing
times. The input cap bounds bytes but cannot predict reload time.
Emulation, concurrent lab load and a single observation per case
limit extrapolation to physical routers.

Keep the size limits and independent owner. Avoid automatic retries
or a shorter worker lifetime based on these samples. Before release,
check a typical configuration on hardware and retain the explicit
unconfirmed-result path for slower configurations.

## Source integration

A disposable combination of the prototype at 895fd05 and the four-fix
stack at 18953c9 had two conflicts. Retain both sets of review notes in
`docs/developer/security-review.md`. Keep the stack version of
`experiments/wan-contract/test-installed-map.uc`. It tests the direct
mapper and includes both changed-value assertions.

The combined copy passed the mapper, package removal, WAN recovery,
view toggle and RPC regression tests. The mapper test also passed
against the module from the private package. No merge was made.

Before proposing a production change, separate these packaging concerns.

1. Preserve the public feed's `current/prepare.sh` contract. Both shell
   companions call `native_wan_toggle`. The private pair uses a ucode
   dispatcher and exports only `native_wan_restore` from `toggle.sh`.
2. Keep the native sources in their owning package tree. Replace the
   experiment's text substitutions with reviewed source files. Remove
   the native cut's `wan.sh` copy and permission steps together with the
   corresponding payload expectations. Keep the public feed tests.
3. Port the worker and status module together. Preserve the combined
   input, overlay precedence, stable stamp and same-size replacement
   tests for both layouts. Keep the authorization boundary and v2
   recovery format unchanged.
4. Validate upgrade, both actions, rollback and removal on the actual
   production layout before changing a release or an upstream cut.
