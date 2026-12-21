# WAN transaction routing experiment (#1708)

Baseline is the #1707 promotion branch based on v0.1.69. Its changes leave
the native toggle adapter, preflight and transaction workers intact. On C1
the authorized dispatcher invokes wan.sh, which sources the common helper
and current/wan/toggle.sh. The preflight entry can already run a complete
transaction through transactInstalled. Its name alone does not imply that
it is read-only.

## Observed decision table

| Adapter observation | Next step | May a WAN transaction have started? |
| --- | --- | --- |
| Successful preflight, exact fallback token after shell newline stripping | Capture through the shell | No, by the preflight-entry.uc protocol |
| Preflight failed or empty | Return tracking error, stop | Yes |
| Other successful preflight output | Return it, stop | Yes |
| Capture rejects | Return capture error, stop | No |
| Enable cannot capture identity | Enter locked refusal path for lock and pending-edit precedence | No |
| installed-entry.uc --check fails | Enter shell with captured state | No firewall transaction in check mode |
| Check succeeds but firewall reread fails or differs | Return identity error, stop | No |
| Reread agrees | Call installed transaction once with captured identity | Yes, once invoked |
| Final transaction fails | Return tracking error, stop | Yes |
| Final transaction exits successfully | Return output, stop, even if empty, partial or the fallback token | Yes |

The identity check can create runtime directories and logging.lock through
installedState and installedUci(true). These filesystem effects can occur
even on fallback. The table concerns firewall transactions.

The last row describes adapter behavior with synthetic replies. It does
not establish that a real worker emits an invalid reply or that rpcd
accepts it. A protocol error must not authorize another writer.

## Reproduce

From the repository root run both shells on the same file.

```sh
dash experiments/wan-contract/test-owner-routing.sh
busybox ash experiments/wan-contract/test-owner-routing.sh
```

Each run checks 31 ordered traces and exact responses across Enable and
Disable. File-based traces preserve calls inside shell substitutions.
Three Enable cases inject a baseline capture error and run the real
toggle preamble and lock decision. A busy lock must stop before checking
staged edits. After acquisition, pending edits take precedence over the
capture error. Both acquired-lock cases must release it before returning.
The adapter and error formatting are real. Preflight, capture, identity
checks, lock operations, staged edits, firewall reads, logging and writers
are doubles. No commit, reload or recovery runs.

## Candidate for independent design review

Keep read-only selection separate from the transaction. Use a typed
pre-write result for refusal, unsupported capture or a validated identity.
Retain the current independent snapshot and staged-change checks. Keep the
typed capture in process, including staged, legacy and selector evidence.
The separate check receives the zone selector but omits it from the
identity object passed to installedIdentity. Distinguish unsupported
inputs from unexpected check failure. Pass a validated identity to the
existing native owner once. Reject uncertainty after handoff
without another writer. First measure which unsupported
captures can be represented without weakening the current selection
and binding rules. Preserve shell behavior as the comparison control.
Do not remove compatibility writes on the strength of mocked traces.

Before implementing a new owner, review lock and descriptor lifetime,
generation, raw non-log identity, delayed reload, rollback and interruption.
Use private real UCI fixtures and compare persisted masks, deltas, markers,
generation and reload intent as well as replies. Removal and independent
marker recovery stay separate.

## Real UCI binding experiment (#1708)

Use the host native test toolchain from test-preflight.sh with
`FWLIVE_TEST_UCI_NATIVE` pointing to the absolute UCI executable and
`UCODE_BIN` and `UCODE_MODULE_DIR` set for the native modules. Run outside
a router, with no ambient firewall delta.

```sh
dash experiments/wan-contract/test-owner-bindings.sh
busybox ash experiments/wan-contract/test-owner-bindings.sh
```

The test uses a named WAN section and changes one binding at a time.
Both network and device use the following inputs. The literal name wan
keeps selection stable so the comparison isolates binding identity.
The strings are test data, with no live network or firewall reload.

| Binding | Shell marker field | Native Enable | Restore with unchanged binding |
| --- | --- | --- | --- |
| Scalar `wan lan` | `wan lan` | Captured | Both directions |
| Two list items `wan`, `lan` | `wan lan` | Captured | Both directions |
| One list item `wan lan` | `'wan lan'` including quotes | Delegates | Shell only |

Both directions means shell Enable followed by native Restore and native
Enable followed by independent shell Restore. The harness compares exact
six-line markers, the mask sequence `002` → `3` → `002`, UCI exports,
generation, reload counts and cleanup of staging, marker and reload intent.
The native transaction uses the original capture object and the fixture
state owner. The separate identity check uses shell capture fields. No
installed entry runs.

### Why preserve typed identity?

After native Enable on the split list, change only its representation to
one item containing a space. The identity pinned at Enable detects the
change. A fresh native Restore check can still match the old marker because
joining the new array produces the same text. The shell comparison refuses.
On this changed fixture the test runs only probes, checks configuration and
state, then puts the original input back before restoration.

The experimental guard examines individual network and device elements
in the serialized zone identity before accepting a handoff. It refuses
empty or whitespace-bearing list elements without changing the identity
passed to the transaction. Existing native preflight already delegates
items containing whitespace.

An empty middle item needs its own check. The scalar `wan  lan` (two
spaces) and the list `['wan', '', 'lan']` produce identical CLI text.
The shell marker comparison and a fresh native check both accept this
edit. The pinned identity detects it. The experiment rejects the new
list at capture, separate handoff and restore, with no writer on the
changed input. The guard would also delegate unchanged lists containing
empty items, even when they previously round-tripped. It cannot detect
the reverse transition from an old list to a current scalar using only
the marker. Delegation alone cannot establish safe restoration.

A production design should check the typed values at selection and revalidation and
preserve the independent shell recovery path. This experiment cannot
recover historical types from a v2 marker or establish equivalence for
other zones, races, interruption, or installed removal.

## Direct native toggle prototype

An authorized dispatcher could call [runToggle](native-owner.uc) in its
own ucode process. It would supply the fixed paths, identity check and
transaction function. The prototype reuses captureToggle and the existing
writer. The shared [binding check](owner-binding.uc) reads the original
list elements. The writer receives the entire capture, including the
serialized non-log identity, staged edits and legacy file evidence. Its
existing locked comparison detects changes to that identity.

Only a delegate result would allow a compatibility path. The tests stop
there. A transaction exception or unrecognized result returns a terminal
failure with unknown outcome. A caller must never repeat that write.
These internal results still need mapping at an installed RPC boundary.

With the native UCI and ucode prerequisites above, plus jq, run

```sh
dash experiments/wan-contract/test-native-owner.sh
busybox ash experiments/wan-contract/test-native-owner.sh
```

Each shell compares 18 cases in both directions. The control sources the
prepared toggle adapter and models preflight-entry.uc with fixture paths.
The candidate calls runToggle directly. Both use separate private UCI
trees and the same real transaction implementation. A reload stub probes
the lock. Each case checks the reply, transaction entries, mask, local
zone, pending edits, generation, markers and intent. Except for the empty
element case the two routes must leave byte-identical tracked files.

| Scenario | Expected result |
| --- | --- |
| Named and anonymous zones, already requested mask | Same replies. A no-op advances generation without reloading. |
| Policy edit or split list changed to equivalent scalar during lock wait | Identity refusal. Preserve the external edit. |
| Mask changes during lock wait | Use the latest mask and preserve unrelated bits. |
| Pending edits, busy lock, edits cleared on retry | Respect lock precedence and recheck pending edits. |
| Legacy marker present or replaced with identical bytes during wait | Preserve Enable refusal, Disable behavior and replacement detection. |
| Missing logger or single whitespace-bearing item | Preserve Enable readiness check and preflight delegation. |
| Empty list item | Control writes. Candidate delegates before entering the writer. |
| Failed reload | Restore initial mask, advance generation twice and retain compensation intent. |
| Exception at capture, exception or unmapped result after commit | Terminal failure. Zero entries at capture, exactly one after commit. |

The last cases inject callback failures. They do not kill a process.
The direct call avoids a shell handoff in the model. This does not measure
installed process count, cost, isolation, service interruption or recovery.
Keep independent restoration and the existing package paths unchanged.

## Process interruption

Run on a Linux host with Python 3 and the 25.12 host fixture tools.
These opt-in commands are separate from the standard CI suite.

```sh
dash experiments/wan-contract/test-native-owner.sh --interruptions
busybox ash experiments/wan-contract/test-native-owner.sh --interruptions
```

For both Enable and Disable, the Python parent waits for a named barrier
on a private pipe, checks the transaction lock from a separate process,
sends SIGKILL to its own child, reaps it and checks that the lock is free.
The shell examines the private UCI tree before making a new request.
The interrupted worker cannot trigger another writer.

| Interruption | Lock at barrier | State after death | Explicit same-action request |
| --- | --- | --- | --- |
| After private stage | Held | Original mask, staged delta and intent | Recover own staging, commit and reload |
| After commit, before verification | Held | Target mask and intent | Reload without another mask change |
| Inside simulated reload | Free | Target mask and intent | Repeat reload without another mask change |
| After finalization, before reply | Free | Target mask, intent retired | No mask change or reload |

After the commit interruption the test stages an operator edit before
retrying. The request must refuse with firewall_changes_pending, preserving
the committed file, operator delta, generation and intent. The fixture
then withdraws its edit and issues the explicit request in the table.

This measures worker death at fixed transaction boundaries. It does
not simulate power loss, interruption inside libuci commit, an installed
dispatcher or the effects of killing a real firewall reload. The fixture
keeps all evidence on disk between processes. No automatic retry is proposed.

The twelve cases per shell include Enable from an unmarked state and
Disable both with and without a saved v2 baseline. For marked Disable
the original marker must survive staging, commit, simulated reload entry
and a blocked retry. It must be absent after successful finalization.
These barriers bracket cleanup without interrupting individual file
operations inside it.

## Isolated C1 dispatcher

[The candidate](dispatcher/dispatcher.uc) is a separate test layout. The
test checks it against C1 outside toggle(). Neither dispatcher is generated
or rewritten during the test or cut. Both use C1's entry.uc. The candidate
loads [the direct call](dispatcher/dispatch-toggle.uc) only on a write method.
Discovery does not import WAN modules. The caller supplies no action, path
or selector through stdin. The two method names select fixed actions.

Run with the same native 25.12 host tools as above. Set UCODE_BIN,
UCODE_MODULE_DIR and FWLIVE_TEST_UCI_NATIVE to absolute paths in one prefix.
Use a Linux host with Python 3, strace with -z support, awk, dash as /bin/sh,
Node.js, patch, Bubblewrap and unprivileged user namespaces. No sudo or router is needed.

```sh
python3 experiments/wan-contract/dispatcher/test-dispatch.py
```

The sandbox has a private filesystem layout, uid 0 inside a user namespace,
private process and network namespaces, synthetic network inputs and a stub
firewall service. Its own procfs provides the real descriptor identity
checks. POSIXLY_CORRECT prevents the glibc host interpreter from consuming
the worker's --check argument after the script name. The test compares
replies and saved file bytes against the original dispatcher and prepared
WAN adapter. It traces successful execve calls starting with the interpreter.
It excludes the sandbox launcher. These counts include a shell exec of the
reload stub in the same PID and do not count fork-only children.

| Each action | Control launches | Direct launches |
| --- | ---: | ---: |
| Ordinary change, including stub reload | 5 | 3 |
| Already requested mask | 3 | 1 |
| Staged edit refusal | 3 | 1 |

The 32 comparisons include 24 matching outcomes and eight intentional refusals
across both actions. The control writes a WAN binding containing an empty
list element. The candidate returns wan_zone_identity_changed without a
write, including when a quoted item on the same or a different zone forced
compatibility selection first. This conservative refusal also affects
unchanged empty elements. An isolated quoted item still uses the shell.
The fallback probe checks the original identity before the separate native
handoff. Identities at or over the existing 16 KiB encoded argument limit
stay in the probe process on that route. Shell capture runs first. If
identity is unavailable, the probe inspects the selected typed bindings
before allowing the stock writer to use the captured state.
An unsuccessful probe is terminal. The existing capture-error path still
enters the locked refusal logic for error precedence.

A four-call cycle checks that Enable, repeated Enable, Disable and repeated
Disable share the expected baseline lifetime and two reloads. Thirty failure
cases exercise both actions. A missing module or an explicit request or
capture failure returns `wan_logging_unavailable` with `changed: false`.
An ambiguous binding still returns `wan_zone_identity_changed`. An unmapped
transaction failure or a lost result after invocation instead returns
`wan_logging_outcome_unknown` with `ok: false` and `changed: null`. A known
reply keeps its original fields. Only explicit preflight delegation may
start compatibility. No failure starts a second writer.

The direct test discards the result after a real private UCI commit. The
compatibility tests simulate empty output, a failed worker, truncated JSON,
extra or missing fields, noncanonical whitespace, a non-string error,
a different zone and trailing garbage. Each leaves the
expected masks, one generation and one stub reload. A complete tracking
error with `changed: true` still passes through. On successful nonempty
compatibility output, one extra ucode process checks types, field count,
zone and byte equality with the worker's own %J serialization. This
deliberately couples the two ends of this private protocol. Shell command
substitution removes trailing newlines. The direct route is unchanged.
The dispatcher never calls wan.sh to resume compatibility,
since that would run the original preflight again.

The test applies [the notice patch](dispatcher/logging-notice.patch) to a
private copy of logging.js. The Node view harness consumes the 30
dispatcher replies and two older `rollback_tracking_failed` replies with
both successful and failed status refreshes. Older replies can also hide
a commit. LuCI warns about uncertainty, attempts one refresh and never
retries the write. A failed refresh leaves the previous status on screen.
The shipped UI and translations are unchanged.

This is host evidence for the entry and dispatcher after authorization.
The test bypasses rpcd, ACL enforcement and the compiled parent guard. It
does not establish guest latency, real reload effects, resistance to every
concurrent binding change, or safety of removing shell recovery. The CLI
comparison still cannot recover historical types from v2 markers. Keep
this candidate outside the application, exporter and public feed.

### Failed reload during a staged edit

The dispatcher fixture stages an operator change from the reload callback
and fails that reload on both actions through direct and native compatibility
dispatch. The lock is released before the callback. Reacquisition and
generation, identity, baseline and staging checks still belong to the
existing transaction. Compensation must refuse to overwrite pending edits.
Both implementations keep the committed target, one generation, the pending
delta and the reload intent. An explicit retry refuses without another reload.

The control reports changed=false even though the target remains committed.
The prototype keeps the firewall_reload_failed warning and uses changed=null
when rollback is unconfirmed. A confirmed rollback keeps changed=false.
The [private mapper](dispatcher/installed-map.uc) wraps the installed module
under the name original-map.uc. Use this extra pair for the current candidate.
Neither lock lifetime nor the restore result changes. This check covers
native transactions only. Legacy shell writes keep their existing replies.

### Lost reply guest and browser checks

On disposable OpenWrt 25.12.5 x86-64 and ARM64 guests, install the private
0.1.69-r1 and luci-lib-fwlive 1-r9 pair. Check installed hashes before and
after the experiment. Keep the original guard and
ACLs. In /usr/libexec/fwlive-poll replace dispatcher.uc with the
[isolated dispatcher](dispatcher/dispatcher.uc) and add executable
wan-compat.sh from the same directory. Place dispatch-toggle.uc and
compat-check.uc from that directory alongside native-owner.uc,
owner-binding.uc and direct-preflight.uc from this directory in
/usr/libexec/fwlive-wan-native. Move wan.sh and preflight-entry.uc
aside during the experiment. Both guests passed these checks with
real fw4 reloads.

1. Start with WAN mask 2. Check read-only HTTP denial for both methods,
   staged-edit refusal and repeated Enable and Disable. Remove the direct
   module and confirm both writes report unavailable without mutation.
2. In the guest only, wrap the direct module to throw after it returns.
   Exercise Enable and Disable using the writer session over HTTP. Restore
   the module. Add a disabled unrelated zone with `list device 'eth0 eth1'`
   to select compatibility. Verify normal writes, then make installed-entry.uc
   print just `{` and exit zero immediately before printing the mapped reply.
   Repeat both actions.
3. For both faults, require rpcd to preserve a present `changed: null`,
   `ok: false` and `wan_logging_outcome_unknown`. Each call advanced the
   generation once. Status, UCI masks 3 and 2, v2 baseline presence and
   removal, and live forward_wan rule counts 1 and 0 agreed.

Two additional x86-64 guests used restricted QEMU networking with HTTP
forwarded only to host loopback. Replace the installed minified logging.js
temporarily with the source plus the notice patch. Playwright 1.65.2 and
Chromium 159 at 1366×860 and 390×844 verified the following.

- Click Enable then Disable with the truncated worker. Each click issued
  one write and one status refresh, showed the warning and switched controls.
- With the module missing, Enable showed the refusal and left mask 2.
- With the truncated worker restored, abort the status request after
  Enable in Playwright. Mask 3 and the live log rule confirmed the commit.
  The warning remained visible with the previous Enable control. Reload
  before acting on this stale state. No browser case retried the write.

The login page logged a denied uci/get before authenticated testing.
The guest checks restored the package files and removed the private pair
before shutdown. Browser coverage uses Chromium viewports on x86-64 only.
It does not cover physical phones or a newly built UI package.

### Independent v2 recovery and shell boundary

The [fixture assembler](dispatcher/candidate.py) operates on a disposable
C1 source copy. The original wan.sh, native_wan_toggle, preflight-entry.uc
and preflight.uc are unreachable once the new dispatcher owns invocation.
The candidate removes them. Keep native_wan_stock_toggle for explicit
preflight delegation, including a quoted binding that needs CLI capture.
Keep native_wan_restore and the independent shell implementation. Removal
must remain possible when the native worker directory is unavailable.
The 2,308-line logging helper itself is unchanged from the C1 control.

For each writer, the dispatcher test produces real v2 state and runs
restore_wan_log_baseline with only the logging helper in /usr/libexec and
the volatile transaction directory removed. No ucode executable runs in
this phase. A valid record restores mask 2 without touching the other
zone. A failed reload retains the record for a separate explicit retry.
Legacy-only and conflicting records, changed binding, edited mask and
pending staging leave the original bytes intact. This does not reconstruct
historical UCI types from flat v2 text. Preserve ambiguous evidence for
manual recovery where detectable. Do not introduce v3 writes.

See the [private package results and shipping decision](package-evaluation.md).

## Larger identities in the direct dispatcher

The [experiment preflight](direct-preflight.uc) differs from the prepared
preflight only in the size check and its import. The dispatcher test checks
that relationship. No production module is edited or generated by the test.

The separate native handoff still has a 16 KiB encoded argument limit.
The direct path keeps the full non-log identity in memory. For identities
above the old threshold it requires both of the following.

- The JSON string encoding of the identity fits in 32,512 bytes. Measure
  it as a nested string because escaping can expand it again. The existing
  reload-intent limit is 32,768 bytes. The other fields and framing require
  at most 140 bytes on the tested serializer, using a ten-digit generation,
  three ten-digit masks, the longest action and the final newline. Reserve
  256 bytes so compensation fits the same budget.
- The encoded capture fields excluding the identity stay below 16 KiB.
  This conservative check keeps the stable marker fields small. It may
  also delegate a large capture containing legacy evidence.

Larger requests outside those bounds still follow the original pre-write
compatibility decision. There is no truncation or retry after handoff.
The compatibility check and independent restore retain their old limits.

The 17,000-character custom option now uses the direct writer. In the
host fixture Enable used 3 successful executable launches versus 149 on
the control, and Disable used 3 versus 119. These counts depend on host
tools. Both leave identical masks, generations, reload calls and marker
bytes. The CLI leaves its empty delta in the observer directory and the
native writer in the private writer directory. The test requires each
file to be empty before excluding it from the byte comparison.

The boundary test reads the serialized identity from a real compensation
record, then forces a failed reload at the ceiling. A staged operator
edit must prevent retry without disturbing that record. With the edit
withdrawn, an explicit Enable and Disable must preserve the custom option.
A one-byte overflow, an escape-heavy option and an oversized device field
stop at a delegation sentinel before any writer. These last tests establish
routing only. They do not qualify recovery by an older package.

## Typed baseline experiment

Run `dash experiments/wan-contract/test-typed-marker.sh` and repeat with
`busybox ash` using the same native UCI environment as the binding tests.
The script prepares a private control and copies it. In the copy it passes
the two raw binding values alongside the flat fields and replaces only the
marker prefix encoder. Each command starts a new process. The test invokes
the lifecycle directly with synthetic reloads, bypassing RPC and preflight.

The candidate writes a single file at the fixture's existing baseline path.
A V3 header precedes a JSON array of name, stable section, network and device,
then the original mask line. A missing option is null. List order, item
boundaries and empty items survive. The reader compares exact bytes derived
from the current selection. No marker-controlled data becomes a selector.
This tests one serializer version. A durable format would need a stable
encoding across upgrades. A configuration below the 4 KiB fixture limit
can still expand substantially in JSON. With the tested serializer, 2,719
control bytes and a ten-digit mask yield an exact 16 KiB marker. Restore
succeeds at that limit. One extra ASCII byte blocks Enable before generation
advances, with no staging, marker publication or reload.

For network and device, replacing a quoted, split or empty-element list
with its CLI text as a scalar blocks restore. Split items retain the same
flattened text. A quoted item also gains literal quote characters in the
replacement scalar. Adding an empty list element
to a previously absent field also blocks restore. Restoring the original
binding permits exact recovery of 002. The test also exercises an unset
mask and refusal of truncated, extended and conflicting evidence.

**Downgrade blocks automatic recovery.** Both v2 restore implementations
retain the unknown marker and leave logging enabled. Explicit shell Disable
can still clear the bit and leave the marker behind. A subsequent typed
restore reloads and retires it without changing 2 back to 002. Conversely,
the typed-only reader refuses v2 and leaves it for its original reader.
It cannot reconstruct past list boundaries.

Keep v2 and the independent shell recovery implementation in production.
Before adopting another format, test a reader-first transition, including
removal while downgraded and missing workers. No silent promotion of old
markers or second attempt after a possible write. These host results do
not qualify a package transition or a physical reboot.

## Reader-first compatibility experiment

The same host test prepares a third copy with [a dual reader](dual-reader.uc).
It selects the format from the header under the lock and compares the whole
record with the expected bytes for that format. Unknown headers and a v2
body under a v3 header (or the reverse) fail without a second parse. New
baselines still use v2. The split-list fixture checks byte equality against
the original writer. The reader cannot reconstruct the type of an old v2
binding or make the shell and native v2 representations interchangeable.

A reload runs outside the lock. A replacement marker can describe the same
zone and mask in the other format. The first experiment pinned the format
only in the live binding. This prevented cleanup during the call, but a new
worker could retire the replacement on retry. The dual reader now adds
`markerVersion: 3` only to experimental v3 reload intents. An untagged
intent with a baseline is interpreted as v2. The earlier typed-only
experiment also wrote untagged intents. The dual reader refuses those
while a v3 marker remains. If a valid v2 replacement is already present,
it cannot distinguish that pair from an interrupted v2 restore and can
retire the replacement. Neither prototype shipped. Complete outstanding
typed-only operations with their original worker before changing readers.

The existing intent byte cap still applies. The small host fixture does
not qualify the largest production intent.

For intents written by the dual reader, each swap test preserves the
replacement and intent after the committed
restore and rejects a fresh retry without another reload. The test then
puts back the original evidence and retries explicitly. A failed v2 restore
can resume on the other reader in either direction. These checks depend on
the intent surviving. They do not establish continuity through reboot,
detect a byte-identical replacement or serialize independent operator edits.

With the prepared native directory moved aside, the original shell helper
restored the dual writer's v2 record. It left a v3 record and the on-bit
untouched. A capable reader could restore it later. This directly invokes
the helper in isolation. Package hooks, removal and installed dispatch are
outside this test. Keep v2 writes and independent recovery until a missing
worker or downgrade can be handled without stranding an active v3 baseline.

## Independent v3 recovery experiment

The final cases in `test-typed-marker.sh` move the prepared WAN worker
directory aside for each restore. The test sources a private copy of the
existing shell helper with its resolver renamed, then loads a
[restore adapter](recovery-check.sh). The adapter asks a
[read-only validator](recovery-check.uc) to reconstruct the expected v3
prefix from the resolved UCI section. Its only local module is a separate
copy of the typed prefix encoder. This requires a working ucode interpreter
and its fs and uci modules. A missing validator prevents restoration.

The shell still selects the WAN, acquires the lock, stages and commits
the log option, reloads outside the lock and decides when to retire the
marker. The validator checks the binding and exact mask spelling on each
resolution. The shell compares its output with the first accepted response.
The only value used as a target is the validated off mask. The remaining
bytes are compared as quoted text. Reload intent, native staging and legacy
evidence block this path. The test explicitly selects this adapter before
any transaction. It never retries a possible native write in shell.

Both fields were exercised with split, quoted, empty-element and missing
bindings. An anonymous zone with an unset mask also recovered. Changed
types, a list-valued log mask, pending edits and malformed evidence blocked
recovery. The validator checks the raw observer delta at marker reads to
catch data the CLI cannot parse. The shell's own staged log change is
allowed during resolution and checked by the existing commit guard. A failed
reload left the committed mask and marker for an explicit reload-only
retry. A binding edit, a v2 replacement and a simultaneous matching v3
marker and binding replacement during reload each prevented retirement.

One named split-device restore under host dash launched the validator
13 times in an execve trace. The CLI and ucode calls add work and do not
make independent UCI edits atomic. No timing claim follows from this count.
The test uses private UCI and a simulated reload. It bypasses installed
dispatch and package removal. Older packages lack this validator. Keep
v2 writes until lifecycle, dependency loss and downgrade are addressed.
