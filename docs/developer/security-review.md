# Security review state

**2026-12-21 private WAN admission (#1716, #1721).** Scoped review of
worker lifetime, reply size and validation, package modes, installed
contention and separate recovery. The experiment admits one owner per
action. Both targets refused duplicates after two client timeouts and
an rpcd restart. A killed owner can leave its reload running. No scheduled retry,
ACL change or feed change. See [production readiness](../../experiments/wan-contract/owner-readiness.md).

**2026-12-21 private reload owner (#1716).** Reviewed literal command
selection, bounded reply framing, unknown outcomes, generation checks
and explicit Disable across a package transition. Oversized refusal replies
omit only optional zone suggestions. The extra worker can
outlive the caller and has no separate deadline. Keep this isolated from
the feed. See [reload ownership](../../experiments/wan-contract/reload-ownership.md).

**2026-12-21 private package evaluation (#1716).** The fixture assembler
uses a fresh copy of the marked local export. Disposable guests tested
worker loss, independent uninstall recovery, conflicting edits and failed
reloads. No shipped RPC, ACL, exporter or feed changes. See the
[installed checks](../../experiments/wan-contract/native-only.md#private-package-evaluation-1716).

**2026-12-20 WAN overlap (#1716).** Independent host dispatchers
exercised both actions in both orders against shared private state.
A late failed reload preserved the newer operation’s configuration,
generation and marker decision. Guest measurements use a reload recorder.
No production RPC, ACL, package or release changes. See the
[concurrency evidence](../../experiments/wan-contract/native-only.md#concurrent-requests-and-late-failure-1716).

**2026-12-20 private zone scan (#1716).** Host checks compare
full and filtered writers with rules interleaved between named and
anonymous zones. Disposable guest runs checked masks, reload counts and
marker retirement. Guest setup reloaded the stock firewall before the
measured toggles used a reload recorder. No distributed
package, ACL or release change. See the [scan limits and results](../../experiments/wan-contract/native-only.md#zone-only-transaction-scan).

**2026-12-20 WAN boundary follow-up (#1716).** Host fixtures with
native UCI and recorded reloads compare text-equivalent v2 bindings,
runtime override loss, selection and expansion across the input cap.
Staged bytes survive both tested refusal paths. The v2 marker lacks
type and file provenance. The extra status and Disable allowance is confined
to a temporary tree. No shipped, ACL or export changes. See the
[boundary evidence](../../experiments/wan-contract/native-only.md#binding-and-input-boundaries-1716).

**2026-12-20 private native-only WAN experiment (#1716).** Reviewed
dispatcher refusal, typed binding serialization, one-writer traces and
independent v2 recovery in temporary user and mount namespaces. No package,
export, ACL or release changes. CLI text aliases and lost fallback coverage
remain open in the [host results](../../experiments/wan-contract/native-only.md).

**2026-12-14 native Poll orchestration delta.** The prepared 25.12 app
normalizes the requested window inside the existing authorized ucode reader.
After acquiring an admission slot and verifying the runtime fingerprint, the
guarded process executes a fixed owner with the decimal window. The owner
inherits the admission slot and rpcd parent-death guard. Its source, filter
and publisher keep separate deadlines and private reply spools. It appends the
adaptive fields within the final byte cap and records feedback after a
successful reply publication. The shared state keeps the existing path, lock
and newline-terminated format. Host contracts cover source descriptor
inheritance, partial writes, capped final replies, failure replies and the
adaptive policy. Installed lifecycle and package skew are checked separately.

**2026-12-13 disposable APK hook proof.** A marker-only fixture under
`experiments/ucode-rpcd-poll/package/upgrade-hooks/` checks incoming APK
script order on OpenWrt 25.12.5 with apk-tools 3.0.5. A nonzero incoming
pre-upgrade returns an apk error after replacement and still runs the
incoming post-upgrade. A downgrade to a hookless package runs neither
hook. Guest proof covers marker replacement, package status, and restoration
of the package world and unchanged config hashes after removal. The fixture
contains fixed read-only inputs and no service controls. Production drain
during replacement and legacy package managers remain open.

**2026-12-13 merged-PR security delta, #1491–#1532.** Reviewed the final
`master` head at `f8c6890` and the 29 PRs numbered #1491 or higher that
merged on December 12–13. #1493 and #1506 merged just before #1491 and were
checked separately; the remaining 27 are in the `507b147^..f8c6890` tree
delta. No new exploitable vulnerability was confirmed. The shipped changes
are the native read-only logging-status worker and WAN toggle identity checks.
The other runtime additions are under `experiments/` and are not registered
as shipped methods. The ACL, LuCI renderers, generated classifier and release
workflow did not change. See the dated coverage map for proof and limits.

**2026-12-08 already-off WAN Disable extraction.** The logging lock is
released at the existing call site before the completion helper checks the
marker and retries the firewall reload. The helper keeps the cleanup attempt
before the selected-zone identity and mask read. A verified operator on-mask
still takes precedence over a marker removal error, and an anonymous ordinal
that now selects another zone cannot establish that race. The extracted
commands, quoting, and UCI and marker access order match v0.1.60. ShellCheck,
the host logging, zone-baseline, and lock suites, and the native libuci
mask-ownership cases on dash and BusyBox ash passed. The quoted native
Enable fixture still uses 73 locked UCI calls in both shells. This scoped
shell review used host fixtures. Installed-router timing was not measured.

**2026-12-09 #1486 npm dependency remediation.** All 19 open Dependabot alerts
in the starting inventory came from Quint's development-only `tar` dependency.
The scoped npm override resolves it to 8.1.4, outside every affected range.
A clean install with strict engine checks on Node 22.9.0 passed, and npm audit
reported zero advisories. The supported
Quint runner still verifies the Apalache archive and jar with their pinned
SHA-256 values and uses a private cache for that verified installation.
Model verification and replay passed on Node 22 (307 traces, 9,056 events,
three expected mutation failures). The standalone Quint downloader uses the
removed tar 7 streaming interface. The project uses the checksum-verified
runner and local replay. CI and release validation already select Node 22.
No npm dependency is shipped in the router package. Full surface re-review
is deferred because this scoped change affects one host dependency and its
documented runtime.

**2026-12-08 #1482 WAN baseline mask ownership delta.** On uninstall,
an enabled current log mask can be restored from a versioned marker only when
clearing fwlive's filter-log bit leaves the saved baseline's numeric mask.
In that enabled-current branch, an invalid or oversized saved baseline or a
difference in any other bit retains the marker and skips the UCI commit and
reload with a logged diagnostic. The
existing equivalent-off retry path still avoids rewriting UCI; an accepted
enabled restore writes the saved raw spelling, including leading zeros or an
explicit zero. The guard adds no UCI calls. Host and native libuci cases cover
Enable from 2 to 3 followed by an external committed 5, normal restore,
already-on Enable, leading zeros, and equivalent-off values under dash and
BusyBox ash. The package uninstall hook continues to report a failed restore
without failing removal. A privileged same-value edit is indistinguishable
from the original fwlive change, and non-cooperating writes after the last
check remain possible. A disposable OpenWrt 25.12.5 guest with the exact
source-overlay helper passed normal restore and refused a committed operator
log=5 edit while retaining the marker; no package artifact uninstall or
installed race was exercised. This is a scoped shell review; no ACL or DOM
surface changed.

**2026-12-08 WAN forward and rollback identity delta.** A native libuci
reproduction showed that an ordinal could resolve to a named replacement
during failed-reload compensation, or to LAN after Enable published its
baseline marker. The operation now distinguishes named and anonymous section
identity from a validated whole-firewall snapshot, pins a canonical write id
before Enable can publish a marker, rechecks the selected WAN before and after
marker handling, and requires the marker identity to match the pinned operation
before the forward commit. The post-marker check compares selector, effective
name, and canonical id; unsupported whole-firewall output takes the bounded
identity fallback. The already-on path also attests the pinned section's
identity and non-log snapshot after publication, since it has no commit gate.
A change detected by these checks aborts before staging and preserves the
published marker for recovery.
Unsupported snapshot output keeps the legacy baseline read path, while an
unproved anonymous section cannot authorize compensation. The selected
section remains subject to the existing pre/post-stage attestation, generation,
and pending-change guards. A framed whole-section comparison suppresses
failed-reload compensation after a same-ID replacement with changed non-log
options; unsupported multiline output keeps forward Enable available but makes
compensation ineligible. Host proof: zone-baseline and native libuci fixtures
cover named replacement, anonymous reorder, two WAN candidates, post-marker
selection or device changes, and multiline output.
An isolated OpenWrt 25.12.5 x86 guest with the source-overlay helper passed
normal Enable, Disable, direct baseline restore, and already-on marker
creation; this did not inject the reorder race or install a package artifact.
The native quoted 32-LAN fixture uses 73 locked UCI calls with the #1467
commit gate on this stacked head, independent of zone count. A section
replaced under the same named or generated cfg ID with byte-identical non-log
options is indistinguishable to failed-reload rollback, and the V2 uninstall
marker can match a replacement after publication; #1479 tracks both gaps.
#1482 now guards restoration against later privileged on-mask edits that
change non-filter bits; same-value edits remain observationally identical.
No ACL, DOM sink, command interpretation, or new temporary path changed.
Installed-router timing remains unmeasured. This is a scoped shell
audit; a full surface pass is deferred because the demonstrated defects are
confined to WAN identity ownership.

**2026-12-08 WAN snapshot UCI quote and cost delta.** The whole-firewall and
selected-section scanners decode libuci's exact escaped-apostrophe sequence
without shell evaluation. They still require complete, single-line records,
unique keys, section ordering, and safe identity-field delimiters. Unsupported
output uses the existing per-option resolver for at most eight enumerated zones;
larger ambiguous configurations fail closed before per-zone reads. No ACL,
DOM sink, commit, or rollback change. Host zone-baseline fixtures cover native
quoting, rejected malformed/framing inputs, and the fallback cap. The native
libuci fixture with 32 LAN zones, a quoted rule name, and quoted LAN/WAN
descriptions completes Enable with 48 locked UCI calls under dash and BusyBox
ash; the test enforces a 64-call ceiling. With the pending #1467 identity
reads overlaid, the same fixture uses 53 calls. A 64-zone native fixture
measured 48 calls and about 100 ms in the lock on this host, or 53 calls and
about 120 ms with #1467. Router scheduling remains unmeasured. Scoped source inspection found no new command interpretation or fixed temporary path. The full surface
pass is deferred: this delta does not meet the skill's full-pass gate.

**2026-12-08 rule target fold authority.** Exact UCI rule names now claim
their label keys before folded aliases. The bounded rules reply includes a
positive `target_folds` map: an unmatched hint may use a folded target only
when that key was emitted for a valid, consistent UCI fold. A distinct exact
lowercase target remains available even when another spelling has conflicting
duplicate targets. Older replies without `target_folds` retain their legacy
lookup behavior; the reported mislabel can therefore remain on older installs.
The view normalizes underscores to hyphens for the fold marker lookup while
retaining the lowercase spelling for the existing target lookup.
Host proof: `tests/fwlive-rules-map.test.js` runs both rule orders under dash
and BusyBox ash, checks exact and unmatched hints, unique and conflicting
underscore/hyphen folds, and the reply byte bound.
`tests/fwlive-view-poll-error.test.js` and `tests/fwlive-view-rules-diagnostics.test.js`
cover old and new reply shapes and refresh retention. This is display-only.
Scoped source review found no new shell command input, DOM HTML sink, ACL
method, or session `ubus log.read` grant. Host fixtures cover the changed path.
Full surface re-pass is deferred:
the delta did not reveal a broader trust-boundary class defect; the next tag
still requires the existing pin and signing checks.

**2026-12-08 #1481 already-off Disable reporting delta.** After a successful
retry reload and the existing saved-baseline cleanup attempt, Disable now
checks a coherent read of the same selected zone. A newly enabled filter-log
bit reports `firewall_commit_raced` even if the cleanup helper fails to unlink
the marker. The cleanup helper still logs that failure, and the cleanup-only
response remains available when no on-mask is confirmed. The check is
best effort: missing identity, unsupported UCI output, or a later privileged
commit can still evade this report. It is outside the logging lock and adds
no commit or reload. Host fixtures cover a committed on-mask during reload
with and without unlink failure, cleanup failure alone, and anonymous reorder
where the old ordinal names a logged LAN. No ACL,
DOM, command interpretation, or new state path changed. This scoped shell
reporting pass does not meet the full-surface gate.

**2026-12-07 #1466 adaptive overlap delta.** The poll carries the retained
cap from the planning read to the record step. A completion from a changed cap
that did not serve the current cap cannot reset its non-hot phase or estimate;
hot feedback still sheds and can tighten, but not relax, the last representative
recovery bound. Fresh short warm and hot requests retain their load response.
Host proof: dash and BusyBox overlap trajectories and the production rpcd poll
fixture; the latter checks the planned cap passed to record. The cap comparison
cannot detect an intervening change that returns to the same value, and busy
locks retain the existing last-writer-wins policy. Scoped shell delta: no new
command interpolation, state path, ACL, or input boundary. Full surface re-pass
deferred because this delta does not trigger the full-pass gate.

**2026-12-07 #1460 and #1461 adaptive poll recovery.** Healthy results at a
different line count retain the current cap and its recovery estimate. Growth
now uses both the current sample and the previous representative sample. The
state reader defaults the additive estimate field when reading older state
files. The existing state directory, lock, atomic write, failed-read behavior
and ACL checks remain in place. Host proof covers overlapping completions,
mixed poll costs, recovery and the existing lock and JSON contracts. Full
surface re-pass deferred for this scoped controller change.

**2026-12-06 #1452 native UCI fixture comparison.** An opt-in host test
compares the replay provider's anonymous and canonical reads, absence versus
zero, staged changes and failed-reload outcomes with a real UCI CLI in isolated
configuration directories. A deliberately stale canonical read fails the
comparison. A separate existing zone fixture and native libuci agree on a
failed-reload reorder. Before and after every native invocation, a guarded
wrapper refuses an ambient `/tmp/.uci/firewall`; a scratch marker detects even
a read failure masked by the helper, and an exit check repeats the precondition.
The fixture assumes a disposable host without concurrent UCI writers. Reload
is stubbed in both comparisons. The whole-firewall comparison covers zone
identity fields. The `-X show` check compares the first line consumed by the
helper, with normalized section IDs. This evidence covers the opt-in host
test. Binary provenance and the optional command are recorded in
build-and-test.md. Full security-surface re-pass deferred.

**2026-12-06 #1386 hosted runner update.** Host tests, the Chromium smoke,
and the publish build use the Ubuntu 26.04 image. The two jshn setup steps
apply the CMake policy floor for the pinned libubox sources. The browser smoke
uses its lockfile-pinned Playwright release. Checkout pins, token permissions,
release-tag checks, signing-key handling and the deployment guard are
preserved. Static workflow lint and the release-tag and checkout-pin host tests
cover the workflow delta. The hosted release preflight checks stop before
signing or publishing.

**2026-12-05 #1445 duplicate UCI rule targets.** The bounded UCI snapshot is
aggregated by exact rule name in first-seen order before targets are emitted.
Any conflicting, missing, or invalid target for a duplicate name suppresses
that name's suffix and every alias sharing its folded key; a truncated UCI
walk suppresses all target suffixes because later duplicate names cannot be ruled out. First-wins folded aliases after exact labels,
alias ownership, payload caps, and the separate target-overflow contract remain
unchanged. Host proof: rules-map and view fixtures exercise anonymous/named
rules, alias collisions, both sides of the UCI cap, and target-byte limits on
dash and BusyBox ash. This scoped rpcd delta adds no ACL or shell interpolation;
the full-pass gate is not triggered. Independent final-head review is required.

**2026-12-05 #1434 generated classifier scan.** The AWK classifier skips a
whole nonempty uppercase `KEY=value` span at once. It retains the preceding
separator byte, uses the existing ASCII word boundary and whitespace rules,
and keeps empty values and embedded key names. The generated program continues to
receive log text through standard input and serialize the same event and
summary fields.

Host proof compares 33,330 field-boundary cases and 2,034 packet corpus rows
with summaries enabled and disabled under host awk, pinned BusyBox awk and
the native OpenWrt 24.10.8 BusyBox. This scoped shell-helper review covers
field removal before verdict detection. The full surface review is deferred.

**2026-12-05 #1418 summary label collisions.** The generated filter still
ranks complete rule keys and escapes serialized labels. When displayed rule
labels collide, windows expose their earliest differing material within 64
bytes. If windows still collide, all winners receive distinct rank suffixes;
the suffix denotes the current ranking, not a persistent rule identifier.
The 1 KiB summary guard and `textContent` rendering remain in place. This
scoped shell-helper delta introduces no command interpretation or ACL change.
Host proof: filter fixtures cover three colliding long keys, a short lookalike,
counts, input-order independence and the summary bound. Full surface re-pass
is deferred because this delta does not alter a trust boundary.

**2026-12-05 #1444 toggle rollback identity.** Mutating WAN toggles capture
an operation-specific zone identity independently of the uninstall marker.
They check it around forward staging and after commit; a detected pre-stage
race aborts before writing, and a detected post-stage race aborts before commit.
That identity-drift path retains staged state for operator review: the old
ordinal may now refer to another zone, so a single matching delta cannot prove
ownership. LuCI asks the operator to review pending firewall changes if the
toggle reports an identity verification failure. The same preservation
applies when rollback loses identity after staging, including a single
matching runtime-ID delta. Existing option-scoped
cleanup remains for other aborts. Post-commit
races prevent compensation. On reload failure, rollback requires the original
selector still to match, pins and rechecks its canonical section, and verifies
the restored value before logging success. Unavailable identity leaves the
forward operation unchanged and makes rollback ineligible. The generation,
pending-change and option-scoped staging guards remain. Host zone and native
libuci scratch cases with stubbed reload cover Enable and Disable, same-value
LAN displacement, and ordinary rollback; the lock and replay tests cover
existing generation and staging behavior. This is a scoped shell-helper delta;
no installed-router proof was run. Separate UCI commands still leave a narrow
race with non-cooperating privileged writers; a full surface pass is deferred.
Independent final-head review remains required.

**2026-12-05 #1433 off-mask equivalence.** A valid current off mask and saved
baseline with the same numeric value retry reload without rewriting UCI, even
when their raw forms differ. The marker remains bound to its original raw
value and identity, and both post-reload reads must match the original current
spelling. A no-write restore with an unset value requires a section listing to
confirm absence before and after reload, including when the saved value is also
unset. Host fixtures cover spelling and marker races, configured options whose
reads fail before or after reload, invalid masks and different masks. Native libuci scratch tests under dash and BusyBox ash cover
equivalent forms and an unreadable configured log option with stubbed reload.
No installed-router proof was run; full surface pass remains deferred. Separate
UCI commands retain the existing privileged-writer race.

**2026-12-05 #1433 retained WAN baseline.** When Disable commits and reloads
but marker removal fails, the reply reports the applied change and cleanup
failure; an already-off retry reports no change. A mutating Enable refuses a
matching-identity marker whose saved mask differs from the current off mask.
Unset and numeric zero compare as the same mask, while the marker retains its
raw value for restore.
Uninstall likewise preserves an already-off differing mask and marker; an equal
value still retries reload. Mutating Enable rereads the mask after identity
capture, including when reusing a marker, so the snapshot guard uses that
fresher value. The existing identity, pending-change, generation
and post-reload checks remain in place. Static notices use the existing text
sink. Host zone and view fixtures cover the failure, retry, equivalent masks and
intervening committed mask edit. The rollback replay fixture now models the
identity reads needed for marker retirement; all 57 observed traces and three
mutation rejections passed TLC. A scratch native-libuci fixture with stubbed reload passed under
dash and BusyBox ash. No installed-router proof was
run. This is a scoped helper and notice review; full surface pass is deferred,
and independent final-head review remains required.

**2026-12-05 #1426 restore diagnostics.** The restore resolver asks for zone
selection without formatting a candidate list. Both the snapshot and per-option
lookups still run the same selection and freshness checks. Canonical validation,
identity, commit, reload and marker checks remain. Status and no-WAN replies
still use the existing JSON escaping and candidate order. Host tests cover
both restore lookups, stale-snapshot fallback, and escaped diagnostics after
selection-only calls. A 24.10.8 userspace fixture with a single capped x86 CPU
exercised real UCI and flock with firewall reload stubbed. On the 25-zone
fixture the median longest restore lock hold fell from 1.63 s to 0.57 s.
An Enable contending with restore succeeded and preserved its fresh baseline
in all three matched runs. Router timing remains unmeasured. This is a scoped
shell-helper review.
**2026-12-06 #1430 configured-file snapshot metadata.** The legacy file reader
reports device, inode and byte size from its validated open descriptor. rpcd
validates the bounded decimal header and publishes it only after a successful
file read and filter, including an empty filtered sample. It carries no file
path, does not change the ACL checks and needs no additional parse of the log
array. Host ucode and rpcd fixtures cover byte size and identity, capped and
uncapped replies, empty samples and metadata omission on failure. Installed
router proof remains separate.

**2026-12-06 #1438 configured-file retention.** The view compares decimal
snapshot sizes per device/inode and starts a new in-memory incarnation only
after observing a smaller size. It keeps per-incarnation offset high-water
state so an intact-file lower-offset lookback cannot evict retained arrivals;
buffer retention uses first-seen priority independently of paint order.
Snapshot state retains identities referenced by bounded retained, recent, or
cleared event histories plus eight spare identities. Offset high-water state retains referenced file incarnations plus eight
spare incarnations; repeated and lower offsets refresh recency without lowering
the maximum. Pruning scans event histories only when admitting cache entries. The review follow-up keeps up to two poll windows of observed identities during
Pause and Resume so switching between the file and logd sources cannot
immediately reinsert evicted rows. The legacy worker validates complete records
as UTF-8 and rejects embedded NUL before syslog parsing or JSON serialization.
The file limit, descriptor check and authorization path are unchanged. Pinned
host ucode fixtures cover malformed records, valid Unicode and neighboring
records after a rejection. Host view tests cover overlap at the full Pause
limit and a reply arriving after Resume. Without a smaller observed size, a
truncate followed by regrowth to the previous size or larger between polls
cannot be distinguished from intact history. Host tests cover intact lookback,
empty-snapshot shrink and regrowth, Clear identity, and
same-incarnation appends. This is scoped browser buffer and legacy file metadata
review; installed router proof remains separate.

**2026-12-06 #1453 native file-to-view integration.** The targeted host
fixture uses the pinned OpenWrt 24.10 ucode build and matching jshn pair to
run the real configured-file worker, then the shipped rpcd filter, classifier,
and reply merge, followed by the host-loaded LuCI view. Authorization, source
resolution/supervision, and jsonfilter extraction are host stubs; they do not
replace the worker, filter/classifier, reply decoration, or view. The full
window plus intact wider lookback stays bounded; an observed empty shrink and
regrowth retains the new offset-zero event at capacity. Dropping only the
empty-shrink snapshot makes the same arrival drop out. The
[native configured-file integration](build-and-test.md#native-configured-file-integration)
instructions pin the source archive and invocation.
With the existing cached runtime and jshn pair, both positive and negative
sequences complete in under one second as an optional host integration check.
A truncate followed by regrowth to the previous size or larger
between polls remains undetectable.

**2026-12-05 #1428 legacy file byte-limit reporting.** The bounded file child
can report a successful partial sample. The supervisor rechecks the selected
source before passing that status through. Direct logd and failed reads retain
their error paths. Successful byte-limited replies carry optional source
metadata; older clients ignore it. The view keeps the general status text and
gives the byte cap a separate translated diagnostic; independently indicated
adaptive limits retain their notice. Both banner messages reach the DOM via
textContent. A failed poll clears both truncation flags so the UI cannot
describe a stale file cap as an adaptive limit. Host tests cover short files,
complete windows, cap-limited windows, read refusal, adaptive-on/off replies
and a capped sample followed by `log_read_failed`. This is scoped polling and
UI proof.

**2026-12-05 #1424 legacy delegated polling.** Feed preparation enables
the legacy source selector in 23.05 and 24.10 packages. The app ACL and
WAN write methods retain their separate scopes. The normal polling path
still requires `fwlive.poll` and `ubus log.read`. The compatibility path
checks stock command permissions for the same session after an explicit
raw-log denial. Unrecognized providers and modified wrappers are refused.
The selector checks stock logd package ownership and version and compares
against a matching firmware copy when available. Writable installations
without that copy trust their installed root-managed package. The selected
file identity is checked on the opened descriptor, and only a
bounded suffix of complete records is sent through the shared filter. The
file child has a native execution deadline. A changed source or read
failure discards the sample.

Host proof covers file limits, append and truncation during reads, malformed
UTF-8, FIFO refusal and deadline, stable identities, and the view's
Pause/Resume and Clear behavior. Stock OpenWrt userspace tests exercise actual
CGI and HTTP RPC with separate role combinations on the three pinned release
lines. The 24.10 tests include divergent sources, an empty configured file and
rotation. The #1425 smoke checks its SSH staged-change query status before
accepting an empty result, and denied CGI probes require HTTP 403 plus the
scope-specific cgi-io denial response; its host contract test pins these
failure paths. The adapter fixture UCI module precedes optional host libraries
in ucode's ordered search paths. No new guest run is claimed for these test
harness changes. This is scoped proof for the polling and payload delta.
Full-pass gate deferred.

**2026-12-05 #1419 versioned baseline mismatch diagnostic.** Mutating Enable
reports a distinct mismatch only after a valid v2 marker is read and a unique
current identity is captured. Failed optional name, network, or device reads
require a successful section listing that confirms those options are absent;
configured fields with failed reads and unsuccessful or ambiguous listings keep
the generic error. This confirmation runs only on the mismatch path, not during
restore. Invalid or unreadable records and unavailable identities also keep
the generic error; legacy and already-on paths remain unchanged.
The notice is translated static text through the existing text-node sink. Host
zone-baseline and view tests cover refusal, marker preservation, generic and
legacy errors, and the notice; named and anonymous fixtures cover failed
optional reads and genuinely absent fields. No installed-router UI proof was run.

**2026-12-05 #1417 WAN baseline scan.** The shell helper now reads ordinary
firewall zone selection and uniqueness from a single `uci show` snapshot per
check, with fresh type, name, and network checks for a selected zone. The
decoder accepts only unambiguous one-line UCI records; unfamiliar quoting or malformed records
used the existing UCI lookups at the time. The 2026-12-08 delta adds native
apostrophe decoding and a bounded fallback. It does not execute config values.
Independent identity, canonical-id, commit, reload and marker checks remain.
Host proof: the zone-baseline suite exercises reorder/refusal and marker
retention, bounds 25-zone selection and uniqueness to five UCI calls, and
rejected escaped and multiline fast-path inputs at the time. Native libuci host checks
cover anonymous reorder and reassignment. No ACL or DOM change. Full-pass
gate deferred: this is a scoped shell-helper delta; router lab remains open.

**2026-12-03 legacy WAN log baseline diagnostics.** A mutating Enable
reports `legacy_baseline_present` when the snapshot guard detects the old
unbound marker under the logging lock. LuCI uses a translated, fixed-path
message in the existing text-node notice. The helper refuses to infer
historical zone ownership from the current selection. Enable preserves both
marker paths and returns before staging UCI changes. Already-on Enable
keeps its best-effort snapshot, and other snapshot failures retain their
generic error.

Host proof: the zone-baseline fixture exercises legacy-only and coexisting
markers, checks that Enable stages and commits no changes on refusal, and
covers already-on success and the then-generic identity mismatch (now distinct
as of #1419). The view toggle
fixture exercises the recovery notice and the generic notice. This scoped
delta covers the guarded toggle and notice paths.

**2026-12-03 #1412 summary rule label bounds.** The generated filter ranks
rules by their complete keys. In the C locale it shortens ASCII rule labels
to 64 bytes at serialization, keeping both ends with an ellipsis. Values
pass through the existing JSON escaper and 1 KiB reply guard, and the view
renders the summary with `textContent`.

Host and BusyBox filter fixtures cover the exact label boundary, distinct
counts for shared long prefixes, and preservation of event rows, talkers
and drops within the summary budget. This is a scoped review of the
generated summary output.

**2026-12-02 #1402 zone-bound WAN log baseline.** A versioned, atomically
written mode-0600 marker at `/etc/fwlive/wan-log-baseline-v2` records the
original log value, effective zone name, configured network and device
bindings, and named UCI section ID where present. An absent network option
remains empty in the identity. Restore refuses unmatched, ambiguous, malformed or
legacy unbound markers. Restore uses a freshly resolved UCI section for
staging and rechecks identity after staging, commit and reload. It verifies
the record again before retirement. Explicit Disable preserves a versioned
marker belonging to a different zone and retains unbound legacy markers.
A mutating Enable requires a matching baseline or room to create one.
The versioned path differs from the legacy single-value path so older
packages ignore the versioned record after a downgrade. Both records
remain available for manual recovery when both paths exist.
Anonymous sections with identical recorded attributes are indistinguishable.

Host proof: the logging and lifecycle tests cover matching restoration,
an absent log option, pending foreign changes, lock and reload failure.
The multi-zone fixture covers reorder, reassignment, name ambiguity, device
binding changes, legacy refusal, versioned path isolation, coexistence,
post-stage reorder cleanup and replacement markers. A native libuci CLI
in scratch config and delta directories also passed reorder, reassignment,
legacy refusal and a concurrent reorder at the staging boundary. These are
host checks with mocked firewall reload. Non-cooperating privileged UCI
writers can still race between individual UCI operations.

**2026-12-02 #1399 published release assets before deployment.** The workflow
stages normalized package assets and compares the full paginated set of names
and GitHub SHA-256 digests for existing published releases, mutable or immutable.
On a tag lookup 404, the guard uses the publish job's `contents: write` token
to list releases with pagination. It requires unambiguous tag evidence before
reporting a release missing. Draft preflight rejects extra package names and
recovery stops if a fresh lookup finds the release is published. The guard
streams SHA-256 for Python 3.10 compatibility. New or draft releases are
published before Pages deployment. A fresh comparison requires the published
release to match before deploying the feed. Missing, incomplete, invalid, or
differing evidence fails closed. A failed Pages deploy can leave the release
published before its feed is updated. Host proof: `tests/guard-release-assets.test.py`
exercises matching, extra, incomplete, mismatched, malformed and unavailable
API evidence, draft visibility through later pages, and a draft state change
during recovery. It executes the upload and final guard with stub GitHub calls;
`tests/release-tag-validation.test.py` checks workflow ordering and helper
selection. GitHub REST release and asset responses were checked read-only; no
live signing or publication was performed. This is a scoped release-pipeline
delta; the full audit is deferred because the full-pass gate was not met.

**2026-12-02 #1398 SDK pins before key mounts.** The opkg key validator
and both SDK signers require `ghcr.io/openwrt/sdk@sha256:` followed by 64
lowercase hexadecimal digits before mounting a secret. Cached pins are
validated as well as fresh pulls; image-ID fallback remains available for
build metadata. Host proof: `tests/sdk-secret-pin.test.sh` executes all three
mount paths with stub Docker, dummy keys, valid and invalid repository pins,
and missing RepoDigests; `tests/sdk-matrix-digests.test.sh` covers metadata
fallback. `tests/release-tag-validation.test.py` exercises the workflow helper
overlay and restoration with an older tag fixture. The workflow fetches the key and pin helpers
from its immutable workflow SHA while keeping the release tag's SDK matrix for
validation and staging. The existing
network isolation remains; no live signing or publication was performed. This
is a scoped release-pipeline delta, not a full audit; a full pass is deferred
because the change does not meet the full-pass gate.

**#1392 poll authorization diagnostics.** An explicit access refusal returns
`poll_access_denied`; unavailable authorization infrastructure returns
`poll_auth_unavailable`. Both paths return an empty log before a log read.
The same session must still pass both access checks, and the session token
continues to arrive on stdin rather than in process arguments. Host tests
exercise the shell error mapping with a stubbed ucode process and assert
that neither failure reads logs. The production authorization program was
also exercised under OpenWrt 25.12.6 ucode with a stubbed ubus connector,
including both checks, malformed responses and connection failure. On an
isolated OpenWrt 25.12.5 guest, the shipped plugin returned logs with both
real ubus session grants and empty denials with either grant alone or neither.
After stopping rpcd on that guest, direct invocation of the shipped plugin
returned an empty `poll_auth_unavailable` reply. The 25.12.5 check used local
ubus sessions and did not exercise the HTTP gateway.

**2026-12-01 #1390 multiword nft rule labels.** Rule-hint extraction now
recognizes safe space-separated prefixes only in the native timestamped
packet-log shape; the classifier rules and poll selection are unchanged.
Generated `top_rules` uses the same extraction boundary as the JS parser.
Host proof: parser/filter and core/LuCI parity fixtures cover the supplied
`My Prefix` record, legacy one-token/glued prefixes, a multiword prefix glued
to `IN=`, blank extraction for the untimestamped multiword control, and
JS-to-awk summary parity. The rules-map
fixture confirms an nft prefix with its normal trailing-space delimiter maps
under the trimmed `My Prefix` key. No firewall rules, ACL, command string, or
DOM sink changed. This is a scoped presentation/parser delta, not a full
security audit; no installed-router run is claimed.

**2026-12-02 #1390 summary rule identity.** Generated `top_rules` retains full
rule labels so prefixes that share the first 64 bytes remain distinct.
Labels pass through the existing JSON escaper and render through
`textContent`. The escaped summary still falls back to the truncation
marker above 1 KiB. Host proof covers all three rule extraction branches
and distinct long labels under host and BusyBox shells. An independent
BusyBox awk check verified that an oversized summary returns the truncation
marker and preserves the log row.
Core, LuCI, and the generated summary also recognize a trailing colon before
the packet fields in a timestamped multiword prefix. The rules-map fixture
checks that this boundary resolves to the existing colon-stripped key, and
the shell-filter fixture checks the matching summary label.

**2026-12-02 #1401 stock fw4 zone prefixes.** Timestamped zone verdicts
retain their Action and packet classification. The Rule column and
generated top-rules summary omit stock ingress, egress, forwarding, and
invalid-state prefixes. The generated summary uses the core parser's
anchored pattern. Host parity covers those shapes and a custom name
with a similar prefix. Labels use the existing JSON escaping and text
rendering paths.

**2026-12-01 #1384 poll authorization.** The fwlive ACL grants no system-log
permissions. The poll handler reads the HTTP gateway's session from rpcd
stdin and requires affirmative `fwlive.poll` and `log.read` access checks
for the same session. A missing or unverifiable session returns an empty
denial before the shared log read. The authorization step forwards only
the poll arguments to the existing shell parser. The bearer token stays
off process command lines.

Host tests cover the denial response and downstream poll behavior.
OpenWrt 23.05.5, 24.10.8, and 25.12.6 labs verified all four permission
combinations through authenticated uhttpd JSON-RPC, including direct
log-read controls. This pass covers the poll access boundary. The
classifier still selects matches heuristically.

**2026-10-22 #1370/#1371/#1372/#1373 upstream review wave.** Adaptive `compute_limit`
caps a held previous limit at `FWLIVE_ADAPTIVE_HOT_FLOOR` when the current
bucket is hot, so a warm sample followed by sustained hot samples sheds instead
of keeping the warm cap. `rules` `truncated` is set only when rule labels hit
the map caps; display-only UCI target overflow omits remaining suffixes and
does not set the flag. `restore_wan_zone_log` no longer forks `uci` to capture
an unread `committed` value (which also clobbered the caller's global). Host
proof: `tests/fwlive-adaptive-cap.test.sh` characterization including
`hot-hold-warm-then-hot`; `tests/fwlive-rules-map.test.js`
`testRulesReplyByteBoundWithTargets`; `tests/fwlive-logging.test.sh` restore
stubs. No ACL, DOM-sink, or command-string change. Scoped helper/reply-flag
delta; full audit deferred. Coverage-map rows for **rpcd plugin + ACL scope**,
**Shell helpers — injection and quoting**, and **WAN logging lock wait and
reload rollback** record this 22 Oct scoped pass and keep the 2026-10-01
full-audit date in the proof class.

**2026-10-21 #1353 filter-link focus restore.** A hostname cache hit rebuilds
the keyed row that owns a focused `a.fwlive-filter-link`. The view now records
the focused link's field and row id before paint and, after the rebuild, focuses
the surviving equivalent link. Restore is skipped when another connected
non-body control already has focus, so a PTR reply does not steal Quick search.
Identity uses renderer-owned field names (`src`, `dst`, `interface`, …), the
click value (address or interface name, not the hostname label), and the parsed
row id as JavaScript properties, not HTML sinks; log text still reaches the DOM
as text nodes. Host proof: `tests/fwlive-table-keyed.test.js` stamps field and row
id on the rebuilt source link; `npm run test:view` holds `fwlive.resolve`,
focuses the source link, then checks that the surviving hostname link is
focused and that `#fwlive-q` keeps focus when it was active. No ACL, rpcd,
shell, or signing change. This is mocked-browser evidence, not installed LuCI
or assistive-technology coverage.

**2026-10-17 #1322 formal CI gate delta (base `8927e9911d`).** The
always-reporting `formal-tlc` (workflow `formal TLC`) job now runs on pull requests,
pushes to `master`/`main`, and manual dispatch. Its detector skips TLC only
when every changed path is positively classified as unrelated; modeled paths,
new/unclassified paths, empty diffs, invalid SHAs, and fetch/diff errors run
the complete pinned check. The detector covers the current formal models and
fidelity maps, both formal runners and the projector, capture/negative-control
fixtures, modeled shell helpers, hostname/poll sources and tests, tool pins,
and the workflow gate. `scripts/formal-tlc.sh` and
`scripts/formal-rollback-trace-replay.sh` are separate CI invocations; the
default runner does not set `FWLIVE_TLC_REPLAY_CASES`. TLC uses one worker and
the job has a 30-minute timeout. The suite runs eleven passing configurations
and eleven expected counterexamples (eight invariants and three temporal
properties). The #1444 model describes the proposed #1449 toggle rollback
guard in `reload_and_report_wan_log` and `wan_log_operation_rollback_id`.
Its two zones share a mask across a committed reorder. The value-only
negative control violates zone isolation. This finite check treats the
identity check and UCI write as a single action. The #1449 shell fixtures
cover the concrete Enable and Disable paths.
The TLA+ v1.7.4 jar remains SHA-256 pinned. Host proof:
`tests/formal-ci-paths.test.sh`, `tests/formal-tlc-tooling.test.sh`, and
`tests/formal-rollback-trace-pilot.test.sh`; actual TLC 2.19 run passed all 20
configs and the separate rollback replay passed five observed traces plus two
mutation rejections on the Phase A working tree based on `8927e9911d`.
**Phase B supersedes that historical replay matrix:** the current expanded
runner checks 57 positive traces and three required mutation rejections; see
[the Phase B evidence](#2026-10-18--1322-expanded-rollback-observation-conformance).
The host count test and the replay preflight fail closed when the default
generator matrix shrinks. `FWLIVE_TLC_REPLAY_EXPECT` is set only on that
replay path, so the two-case tooling probe is unchanged.
The failure-artifact step
retains per-config TLC output, replay observations/projections/configs, and
runner provenance before temporary state cleanup. GitHub API inspection found
no required status checks and no repository rulesets; the owner must require
`formal-tlc` (workflow `formal TLC`) in branch protection or a ruleset. No merge queue
was configured, so this workflow has no `merge_group` trigger. No shipped
package or router runtime changed; this is CI/model enforcement and evidence.

**2026-10-18 #1344 feed-smoke version oracle.** `--expect-version` compares the
published app Version for the OpenWrt cell (23.05: `PKG_VERSION`, 24.10 and
25.12: `PKG_VERSION-r1`) and requires de/ru/zh-cn to be present with a non-empty
Version. Locale packages keep LuCI date versions; they are not required to
equal the app. Guest-vs-index exact compare is unchanged. No ACL, signing, or
package-build change. Host proof: `tests/feed-index-version.test.sh` and
`tests/qemu-install-from-feed.test.sh`.

**2026-10-18 #1320 release SDK output ownership delta.** The release build's Docker
copy-out creates root-owned package directories, which blocked the runner from
removing prior outputs during the reproducibility pass. The always-run
workflow cleanup rejects symlinked `out/` paths and transfers only directory
ownership to the runner UID/GID before rebuilding; package bytes and file
modes remain unchanged. Host proof: `tests/release-tag-validation.test.py`
checks the guarded command and its position before the reproducibility step.
The failed `v0.1.54` publish run reproduced `Permission denied` in all three
SDK cells before any feed staging or release upload. No signing keys, feed
contents, or shipped package code changed.

**2026-10-18 #1321 repeat copy-out ownership delta.** The first repair exposed
that `cp -a` restores the SDK owner on existing output directories during the
first reproducibility pass, so the second pass still could not unlink its old
package file. `sdk_matrix_copy_out` now rejects symlinked output paths and
restores only output-directory ownership to the numeric caller UID/GID inside
the existing root-running SDK container after each copy. Since the workflow
checks out the requested release tag, it temporarily fetches and installs the
current helper only around reproducibility verification, then restores the
tag's helper before feed staging. Package files and their modes remain
unchanged. Host proof: `tests/sdk-matrix-copy-out.test.sh` checks the
directory-only repair and symlink rejection; `tests/release-tag-validation.test.py`
checks overlay, verification and restoration order. The failed rerun stopped
before feed staging or release upload; no ACL, key, feed, or shipped-package
behavior changed.

**2026-10-18 release i18n artifact selection delta.** A real `v0.1.54`
publish build produced `luci-i18n-fwlive-de_261018.05377_all.ipk`, but the
release-tag resolver incorrectly required the locale's LuCI-generated version
to equal the app's `PKG_VERSION`. Translation selection now requires exactly
one locale artifact per SDK cell regardless of its generated version and
fails closed on missing or ambiguous outputs; app artifact selection remains
bound to `PKG_VERSION`. The publish workflow pins and overlays the current
feed helper for staging and GitHub Release assets, then restores the tag copy
even on failure. Host proof: feed artifact and release asset tests exercise
date-versioned locales and ambiguity; release-tag validation checks fetch,
overlay, staging/upload, and restoration order. The failed publish stopped
during feed staging, before deployment or release asset upload; no feed or
release content was published.

**2026-10-17 #1313 scoped delta.** The first luci upstream cut drops every
`po/<lang>/` directory except `po/templates`, and file-count expected drop is
the actual locale files removed (plus CSS when enabled), not a fixed
`de`/`ru`/`zh_Hans` allowlist. Verify fails if any other `po/*` entry remains.
Host proof: `tests/fwlive-upstream-cut.test.sh` (scratch repo with extra
`po/fr` fixture). No ACL, signing, or binary-feed locale-publish change. This
is a scoped cut-contract delta, not a full release-pipeline audit.

**2026-10-17 #1312 lab ping-rule identity delta.** The nft helper IPv4 add guard now matches the installed `log prefix "fwlive-ping "` string including its trailing space, so an IPv6-only rule no longer suppresses the missing IPv4 insert. Host proof: `tests/fwlive-ping-log-helpers.test.sh` drives the production helper through stubbed nft output. The v6 path and remove paths are unchanged. This is a lab-helper idempotency fix; no shipped firewall helper, rpcd/ACL, or package behavior changed. No live-router nft run is claimed.

**2026-10-17 #1311 QEMU uninstall-smoke artifact identity.** The smoke accepts a caller-pinned `OWRT_FWLIVE_ARTIFACT` or resolves exactly one package under the guest architecture/version cell, failing closed on ambiguity; all reinstall calls receive that path. Host proof: `tests/qemu-logging-uninstall-smoke.test.sh` uses a copied script and artifacts in a temporary tree, checks a stale same-cell sibling is not selected, checks ambiguous discovery fails, and verifies real `out/` artifact snapshots remain unchanged. No live QEMU guest run is claimed. No shipped package, ACL, or runtime behavior changed.

**2026-10-17 #1299 scoped delta.** Verdict detection strips the same leading
rule-hint token as `parseRuleHint` before `detectAction`, so hyphenated UCI rule
names (Allow-Ping, Reject-LAN) no longer supply Action from embedded verdict
words. Action-word prefixes (`DROP:`, `PASS:`) are not stripped. After removing
`fw4:`, the same UCI-hint strip still runs so `fw4: Drop-Guest IN=` does not
become a drop. POSIX awk cannot lookahead, so the generator matches the first
KV key only to select that branch, then slices token plus delimiter;
`IN=br-DROP` still suppresses the interface value. `action` / `action_raw` remain line-derived; no ACL,
rpcd, or DOM-sink change. Host coverage: parser corpus/sync and shell summary
top_drops, including whitespace, glued, and colon-tagged hints.

**2026-10-16 #1303 scoped delta.** Clear snapshots event identities separately
from the evicting session-new counter cache. A bounded observation set refreshes
hits in logd poll order; identities include the original time precision and
message so reused log IDs do not hide new events. Repeated Clear replaces the
snapshot with recent observations plus buffered rows. After Clear, raw server
summaries are not shown because their sample cannot honor the browser baseline;
poll cadence backoff and render throttling remain active. Host regressions cover
wider lookbacks, cache rollover, repeated Clear, reused IDs, in-flight replies,
and pause/resume. Browser smoke covers Clear DOM behavior, Simple/Detail fetch
controls, default/diagnostic banner visibility, and Summary banner suppression.
**Non-findings:** No ACL, rpcd method, command string, or HTML sink changed.
This pass covers view state and text rendering; broad audit deferred. Retention
assumes the existing bounded, oldest-first logd poll contract; no universal
ordering guarantee is claimed for arbitrary alternate log producers.

**2026-10-16 #1301 scoped delta.** The complete `rules` reply shares one
65,536-byte budget across rule labels, target suffixes, and a conservative
serialization envelope (including the longest backend/error forms). Targets
are appended only after UCI and nft labels, from the captured UCI records;
there is still one `uci show` per call. Target overflow omits remaining
suffixes and does not set `truncated` (that flag is for rule-label caps).
`LC_ALL=C` makes shell lengths count
bytes even when nft prefixes contain UTF-8. Host evidence:
`testRulesReplyByteBoundWithTargets` in `tests/fwlive-rules-map.test.js`
executes the real plugin under dash and BusyBox ash, covering oversized
values, long keys, aggregate growth, exact-fit/one-byte-over boundaries,
serialization overhead, nft-label priority, enrichment failure, and UTF-8.
**Non-findings:** No ACL, command-string, HTML sink, or Action-source change.
Full audit deferred: this is a bounded rules-reply delta; dump/helper lifetime
and raw UCI capture limits remain the existing residuals.

**2026-10-15 #1264 scoped delta.** `fwlive rules` now also returns `targets`
(UCI name/slug → target token from the same `uci show` pass). Values are
admin UCI strings; the view renders them as text nodes on the Rule column.
No new ACL method; sessions still do not get `ubus log.read`. `action` /
`action_raw` stay line-derived.

**2026-10-14 #1242 / #1243 scoped delta.** Release feed smoke passes
`--expect-version` so the published index must carry the tag's PKG_VERSION
(and each `luci-i18n-fwlive-{de,ru,zh-cn}` at that version) before install;
guest-vs-index matching remains. Residual: `wait-feed-pages.sh` still treats
any HTTP 200 as ready without a cache-bust (~600 s Pages cache vs 300 s wait).
Publish staging now signs and ships four packages per matrix cell (app + three
i18n locales) on gh-pages, in `manifest.json` `artifacts`, and GitHub Release
assets. Locales are gated upstream by `tests/fwlive-i18n.test.js`. No ACL, DOM
sink, or read/write-scope change.

**2026-10-14 #1240/#1245 scoped delta.** A failed WAN-log baseline write after
open now removes the truncated marker so the next Enable re-snapshots;
uninstall must not treat an empty leftover file as an "unset" baseline. Host
coverage forces that post-open write failure with `ulimit -f 0`. The WAN-log
lock concurrency test fails UCI `set`/`commit` unless exclusive `flock` is
still held at those calls; Part B's serial-outcome oracle is not a lost-update
proof. The TLA `Commit` model gap remains #1265. No ACL or command-surface
change.

**2026-10-14 #1265 scoped delta.** `WanLogLock.tla` covers mutex ownership
and bounded flock retry. `Commit` writes `log' = Target[p]` and never
reads `log`; TLC-green is not a read-modify-write lost-update proof. The
module header and `formal/wan-log-lock/README-wan-log-lock.md` now state
that limit. No TLA logic, ACL, or command-surface change.

**2026-10-14 #1244 / #1253 scoped delta.** `parse_nslookup_name` skips
`canonical name =` CNAME lines and takes the first PTR `name =` answer; a
CNAME-only response yields no hostname. UCI rules-map names already match
`[A-Za-z0-9_-]`, so `map_uci_rule_names` calls `map_add_escaped` directly
and emits name/slug pairs from the single `uci_rule_names` awk pass instead of
per-name `json_escape` and `slug_key` forks. Host coverage: rpcd `__selftest`,
`tests/fwlive-rules-map.test.js` (`testResolveNslookup`,
`testRulesPrefixUtilitiesAreBounded`), and `tests/fwlive-jshn-compat.test.py`.
No ACL, DOM sink, or read/write-scope change.

**2026-10-14 #1241/#1254 scoped delta.** The adaptive line cap is a
sample-sequence state machine: cooldown windows no longer measure the gap
since the previous poll, so browser RTT cannot change the cap.
`completed_cs` remains the prior-decision marker. The poll summary reuses
`is_fw`'s normalized string and action. Host tests cover per-step
sample-sequence cases, cadence-equal trajectories, and summary contract
goldens. No ACL, DOM-sink, or command-surface change.

**2026-10-11 #1197 scoped delta.** Matrix validation selects exactly one
package from the requested SDK target/version cell for both build and
`--skip-build`, then passes that path to the guest installer. SDK builds clear
stale package outputs before compiling so persistent volumes cannot contribute
older versioned artifacts. Host contract tests cover exact-cell selection,
missing/multiple candidates, APK selection, install-argument propagation, and
same-cell stale-output cleanup. On 2026-10-11,
`./scripts/validate-openwrt.sh --version 24.10 --qemu-target x86
--sdk-target armsr-armv8 --skip-baseline` built the actual 24.10.8 SDK
artifact, selected that cell's package, installed it into an OpenWrt 24.10.8
x86 QEMU guest, and passed the firewall-log smoke (`3 parsed row(s)`). This is
one supported build/install cell, not validation of every SDK matrix cell or a
full release/signing audit.

**2026-10-10 #1199 scoped delta.** WAN-log toggle and reload-rollback staging
require exactly one target-valued `firewall.<zone>.log` delta for the canonical
zone before package-wide commit. Duplicate or ambiguous same-option edits fail
closed, including competing `log+=` / `log-=` list edits that UCI displays as
same-option deltas. Cleanup re-reads `uci changes` immediately before revert
and verifies the result afterward, because supported UCI versions can return
success despite an internal revert failure. Source review of the UCI revisions
used by OpenWrt 23.05, 24.10, and 25.12 ([23.05 `delta.c` / `util.c`](https://github.com/openwrt/uci/tree/5781664d5087ccc4b5ab58505883231212dbedbc),
[24.10 `delta.c` / `util.c`](https://github.com/openwrt/uci/tree/16ff0badbde7e17ec3bd1f827ffe45922956cf86),
[25.12 `delta.c` / `util.c`](https://github.com/openwrt/uci/tree/66127cd76c5d0bd46d5a90302cc6110f53a4e2f8))
confirms that `uci_revert` filters every staged tuple for the selected section
and option, then rebuilds the delta file under libuci's internal exclusive
`flock`. The CLI exposes no conditional compare-and-revert or public lock
handle that can make the helper's earlier read atomic with that filter. A
non-cooperating root writer can therefore stage another value for the same
option after the helper's final read but before libuci acquires its lock; that
new delta may be removed too, and the post-revert read cannot detect it. This
narrow race is accepted per [#1224](https://github.com/lucas-albers-lz4/fwlive/issues/1224):
cleanup remains preferable to leaving fwlive's own staged delta behind, and
option-scoped revert does not commit the competitor's edit or touch unrelated
options. Revisit if supported UCI adds a conditional revert API or an external
writer can be coordinated. Host tests cover set/delete rollback races,
ambiguous scalar and list deltas, and zero-exit/no-op revert behavior. The
real-UCI smoke passed on isolated x86 QEMU guests running OpenWrt 24.10.8 and
25.12.5. For each, the PR helper was copied to
`/usr/libexec/fwlive-logging.sh` and
`scripts/qemu-uci-stage-revert-smoke.sh` exercised real UCI set cleanup with a
foreign delta, delete cleanup, list `+=`/`-=` preservation, and ambiguous
same-option preservation. The smoke isolates config/override/delta directories
and refuses an ambient `/tmp/.uci/firewall` delta. This is supported-image UCI
behavior evidence, not a full source or installed-router audit; package
build/install evidence is recorded separately on #1214.

**2026-10-10 #1206 scoped delta.** Invalid backtick openers do not enter fence
mode, so subsequent README inventory rows remain subject to validation. A
properly closed fence skips its contents and validation resumes afterward. An
unterminated or mismatched fence fails the cut at EOF; rows inside that open
fence are not parsed. Tilde fences may contain backticks in their info strings,
as CommonMark specifies. Host regression cases are in
`tests/fwlive-upstream-cut.test.sh`; the contract harness exits if its
`mktemp -d` workspace cannot be created. No live release or installed-router
check was run. This is scoped gate evidence, not a full release-pipeline audit.

**2026-10-10 #1207 scoped delta.** The `css.js` color exemption now applies
only to the generated `styleText` declaration in its supported object shape,
after JS comments and string/template bodies are masked. Regex source remains
scanned; it cannot itself form the required multiline carrier shape. Host
regression cases include the supported shape inside a block comment/template,
fake carriers, and valid generated color literals. No live release or
installed-router check was run; this is not a full release-pipeline audit.
**Non-findings:** No workflow inputs, signing keys or publish secrets, ACLs,
rpcd methods, package hooks, or shipped router runtime code changed; this pass
covers source-tree cut validation only.

**2026-10-05 #1177/#1178/#1180 scoped delta.** Raced-disable baseline
retirement now uses the reporting function's positional zone rather than the
caller-global zone; generation, lock, UCI, and reload gates are unchanged. The
shipped README describes the asymmetry: a raced Enable commit retains its
marker for uninstall recovery, while a raced Disable can retire it after a
successful reload. Host proof: `tests/fwlive-logging.test.sh` checks the
divergent global/positional zone, including the #1177 raced-commit path, and
retention after an enable race. The upstream-cut gate and evidence are updated
below for #1185–#1188 and follow-up #1191.

**2026-10-06 #1185–#1188/#1191 scoped delta.** Upstream-cut README validation
now rejects path rows detached by blank/prose/renamed-header boundaries,
unsupported indentation, malformed delimiters and columns, while accepting
repeated Path/Role tables and unrelated code-span tables. Tracker-shaped hex
values are exempt only as a standalone hex color or nested `var()` fallback in
CSS declarations, with block-comment state tracked across lines. The embedded
`css.js` allowance is pinned to the generator's one-line JSON-stringified
`styleText` form; unmatched forms fail closed. `_HEX` assignments in `tint.js`
receive the other palette exception only as standalone code declarations;
tracker-shaped values in comments, strings, and regex literals remain scanned.
Mixed-case generated banners are rewritten.
The production cut calls the symlink guard before its first rewrite,
and the host test verifies it rejects a symlinked Makefile without altering
the link or its target. Host proof: `tests/fwlive-upstream-cut.test.sh` passed;
its fresh sibling-checkout scan reported msgid parity 229/229 and 252 rewritten
`.pot` reference entries. The scan output is temporary and is not retained in
this checkout. The earlier report cited by #1188 was not independently rerun
when it was first recorded; this review reran the scanner through the host test.
This corrects the earlier scoped note that parity was skipped because the
scanner was unavailable. No new runtime,
command-string, ACL, renderer, signing, workflow or package-version behavior
was found. Review of #1189 also found no separate bug in upstream
`PKG_MAINTAINER` attribution, the intentionally narrow tracker signatures, or
the documented root-plugin `log.read` call; the latter remains deferred with
the excluded upstream issue #209. This is scoped release-pipeline evidence, not
a full source, installed-router, or full-release audit.

**2026-10-06 CodeQL alert 24 (test tooling) scoped triage.** The
`js/indirect-command-line-injection` alert reaches the generic child-process
timeout wrapper from `process.env.SH` in the parser-corpus test. The existing
selector accepts only `sh` or `busybox sh`, and
`withChildProcessTimeout()` forces `shell: false`; the value is test-runner
configuration, not shipped application input. The parser-corpus and shell-filter
tests now map those choices to fixed executable/argument pairs before spawning.
Host proof: both test files pass with the default and BusyBox shell lanes, and
the parser-corpus invalid-override check rejects other values before a shell is
spawned. The alert is still open on master pending its post-merge CodeQL scan.
No shipped process boundary, ACL, release workflow or runtime behavior changed.
This is a scoped CodeQL clarity fix, not a product vulnerability or full-source
security re-audit.

**2026-10-04 #1165 WAN-log uninstall baseline.** When Enable is called while
filter logging is already active and the saved baseline is absent, reconstruct
the pre-feature value by clearing only the owned filter-log bit from the
current numeric mask. This preserves unrelated mask bits across package
removal (for example, current `log=3` snapshots baseline `2`); `log=1` still
snapshots the unset baseline. Existing baselines remain unchanged. Host proof:
`tests/fwlive-logging.test.sh` exercises already-on single-bit and multi-bit
enable followed by uninstall restoration. This is a scoped WAN logging
lifecycle fix, not a full-source security re-audit.

**2026-10-03 #1148/#1150 renderer delta.** The chip removal link has a static,
translated `aria-label`, and the Action select names its filter purpose with
existing translated catalog strings. Filter values remain array-form text
children and never enter either name; the existing remove callback, select
values, and hash filtering remain unchanged. Host proof:
`tests/fwlive-chips-hash.test.js` checks translated attributes, callback count,
and Action hash behavior. `npm run test:view` uses Chromium's computed
accessible snapshots and role/name lookup for the link and combobox, then
checks keyboard filtering and Enter removal exactly once with default
prevention and hash updates. The browser harness mocks LuCI services; this is
a scoped renderer delta, not installed-router, assistive-technology, or
full-source re-audit evidence.

**2026-10-03 #1149 renderer delta.** Chip rendering compares ordered fields,
labels, raw values/polarity, substring mode, visibility and callback identities
before replacing DOM. Unchanged strips keep their nodes through real table
paints; changed strips restore focus to the same field/action when it survives,
otherwise to Clear all, the associated filter, or Quick search when the strip
empties. View callbacks remain stable and inert after disposal. Filter values
continue through LuCI array-form text children. Host proof:
`tests/fwlive-chips-hash.test.js` checks stable nodes, changed content/order,
polarity, and current callback binding. Chromium `npm run test:view` checks
repeated paints, row insertion/reorder, polarity/value refresh, removal, Clear
all, outside-input focus, and disposal using mocked LuCI services. This is a
scoped renderer delta, not installed-router, assistive-technology, or
full-source re-audit evidence.

**2026-10-03 #1134 qualification evidence.** The lab-control and measurement
PRs #1143/#1144 were reviewed, their posted findings triaged/fixed, and merged
as `c2f9d2468881267bd421ee3c4eac11141daaafba` and
`246c3199ba163d32c88050950e3eeb755f91f1fe`. This supersedes their earlier
pending-review status notes. The results/runbook change adds documentation
and lossless raw evidence only; no shipped authority or runtime change.
Seven five-pair real-LuCI/forwarding cohorts and two direct backend
pressure/recovery probes retain their exact source and installed-package
identities. Restoration records show console/ring/override recovery and owned
topology removal. Raw evidence includes counters and intended laboratory
addresses; private keys/passwords and browser-session captures are excluded.
Host proof verifies artifact hashes/JSON, matching poll-response counts,
complete CPU maps and sample validity; lab proof and its unqualified
80-Gb/s/64-core boundary are in
[the evidence record](../../lab/forwarding-slo/2026-10-02-highrate/README.md).
This is a scoped evidence delta, not a new full-source security audit.

**2026-10-02 #1134 lab-control delta.** Lab-only guest rules now use quoted
`nft -f` statements; MAC-selected interface names are restricted before entering
the statement. Numeric console/rate/SMP/queue inputs and NIC/disk/backend enums
are bounded. The console override saves/restores only the first printk field,
leaving logd retention unchanged. Mode-0600 state persists if restoration fails;
cleanup targets the existing four owned comments and two MAC-selected links.
QEMU adds only validated TAP arguments without eval or command strings, and
management remains first. Host proof: `tests/qemu-highrate-controls.test.py`
executes stubbed launch argv, invalid-option rejection, guest configure/cleanup,
failed nft-batch rollback, address/rule deletion failure with retained retry
state, and real-log shape rejection; net tests cover
backend incompatibility and delimiter injection. Lab proof: an 8-vCPU KVM
24.10.8 guest forwarded a 1-Gb/s probe, passed rule and actual log checks, and
restored `7 4 1 7` after temporarily selecting `4 4 1 7`. No shipped runtime,
ACL, renderer, or release trust boundary changes. This is a scoped delta;
post-filing Luna review found swallowed address deletion errors; the fix
verifies absence and retains state on failures. Bugbot/human review remains
pending. Full-source audit deferred because no
full-pass gate was triggered. SIGKILL/power loss cannot run cleanup.

**2026-10-02 #1130 renderer delta.** Simple-view expansion uses a native
button inside the existing Action cell, keeping `<table>/<tr>/<td>` semantics
and the existing mouse-row handler. Its translated accessible name and
`aria-expanded` state are static UI values; `aria-controls` points to the
single stable ID on the expanded `<pre>`. The uncapped log message remains an
array text child. Filtering links keep their propagation guard, Detail view
gets no expansion button, and keyed repaint/reorder paths restore focus to the
same row when it remains visible. Host proof: `tests/fwlive-table-keyed.test.js`
checks the recording `E()` sink and callback contracts; `npm run test:view`
uses Chromium to check table structure, accessible role/name, keyboard toggles,
focus restoration, filtering/removal, and hostile text. CSS was checked at
desktop and mobile widths in the mocked browser harness: the desktop table
fits, while the 390px Simple view shows its fixed-column content extending
horizontally; the new disclosure remains inside the Action cell and this unit
does not adjust column sizing. This is a scoped renderer delta, not
installed-router, assistive-technology, or full-source re-audit evidence.

**2026-10-03 #1147/#1154 Simple-view layout and instruction delta.** The
Simple Action column now scales with the row font so translated action labels
and the existing native disclosure button stay within their cells; Time remains
the next readable column. The Time tooltip and hint name button activation and
retain row-click guidance. The checked-in POT came from the LuCI scanner, and
`msgmerge` refreshed the German, Russian and Simplified Chinese feed catalogs;
their new instructions use the matching Help translations. Host proof:
`npm run test:view` loads the generated `css.js` payload in Chromium and checks
de/ru action labels, label/button separation, Time readability and 24px hit
targets at 13px/16px fonts and 390px/1280px viewports. At 390px the table uses
its existing horizontal scroll container; Action and Time remain visible before
later columns. Existing smoke assertions still cover native table structure,
filter-link propagation, mouse row toggles, button naming and exactly-once
Enter/Space activation. No data sink, ACL, rpcd or shell behavior changed.
This is scoped host UI evidence, not installed-router, assistive-technology or
full-source audit evidence.

**2026-10-02 #1129 renderer delta.** The chip inversion button now exposes the
same static translated Include/Exclude action text as its existing CSS tooltip.
The filter value remains an array child and is not used in the accessible-name
attribute; the removal link and inversion callback remain intact. Host proof:
`tests/fwlive-chips-hash.test.js` checks both translated action states and the
recording `E()` sink contract; `npm run test:view` uses Chromium role/name lookup
and Enter/Space to confirm one inversion per activation. This is a mocked
browser harness, not an installed-router or assistive-technology check, and is
a scoped renderer delta rather than a full source re-audit.

> **2026-10-01 from-scratch full audit:** Baseline
> `20c6ef541cfec12bf95f32cd646c0a55178caaac` (v0.1.49). The orchestrator and
> three GPT-6-Luna/xhigh reviewers independently reassessed all current surfaces,
> followed by a separate full code-quality pass with the same reviewers.
> This user-requested full pass supersedes earlier full-pass deferral notes as
> current review state; dated history below remains historical. Scope, fresh
> proof, findings and limits: [audit record](../evidence/audit-2026-10-01.md).
> No implementation fixes or publication occurred during the audit. Private finding details are
> retained through private reporting. Review the findings before implementation.

> **2026-10-02 #1133 scoped delta:** Rules-map dump and TSV files are
> opened on reserved descriptors 7/8 and unlinked before blocking nft/awk
> work. `/proc/self/fd/N` reopening supplies independent read offsets for
> both TSV passes. Open/unlink failures retain the structured UCI-only reply;
> normal cleanup closes both descriptors. Host production-entry tests under
> dash and BusyBox ash cover both setup failures, trapped SIGTERM, plugin-only
> SIGKILL during dump and TSV, concurrent calls, and exact invocation-owned
> pathname cleanup.
> SIGKILL tests also prove that a surviving helper can retain an unlinked
> inode: tmpfs resource reclamation and descendant lifetime are not fixed.
> The short mktemp/open/unlink setup window remains; no deadline, supervisor,
> process-group cleanup or stale-file sweep was added. #1133 stays open for
> owner disposition of these accepted #1053 limits. No ACL or input authority
> changes. This is a scoped delta, not a fresh full audit.

> **2026-09-30 #1053 / #980 direct-execution delta, with #1054 follow-up:** Read
> helpers execute directly and the package no longer requires
> `coreutils-timeout`; provider discovery, GNU/BusyBox timeout wrappers,
> process-group draining, `__limits`, and `timeout_missing` diagnostics/recovery
> are removed. The `ubus -t 5 call log read` invocation bounds the client's wait
> for the method reply after object lookup; it does not bound connection/setup or
> lookup, and does not cancel a remote method already running. The filter
> pipeline, nft, and nslookup have no fwlive execution deadline. Stock rpcd kills
> the plugin process after its configured execution timeout (30 seconds), without
> descendant cleanup; other helpers can outlive the request. Direct CLI calls
> lack this rpcd bound. Resolver count/elapsed-budget checks only prevent starting
> additional lookups; they cannot interrupt the current lookup. The maintainer
> accepted these remaining reliability limits; reconsider with real user
> stall/recovery reports.
> The #950/#953 TLA+ safety models and WAN lock acquisition/rollback safeguards
> are independent of these helper execution controls. Formal progress assumptions
> do not prove runtime termination or a real-time bound. Prior timeout proof
> rows and the #761 historical delta below are superseded by this contract.
> ACLs, argument validation, quoting, size/key/count caps, and text-node sinks
> remain unchanged. Validation and its limits are recorded in the dated entry
> at the end of this ledger. This is a scoped delta, not a full multi-model
> security review.

> **2026-09-29 #1045 delta:** `jshn_load_input` is the shared jshn load
> (status 2 library missing, status 1 parse failure). `poll` still
> defaults to 50 and keeps syslog-only causes (`jshn_missing`,
> `jshn_lib_missing`, `invalid_input`). `resolve` returns
> `jshn_lib_missing` when the library is absent. `json_object_append`
> writes an already-escaped pair, including an empty value, with no
> rules-map caps; `map_add` still first-wins and enforces
> `RULES_MAP_MAX_*`. Resolve names, including NXDOMAIN `""`, do not
> consume those counters. `__limits` prints the integer budgets for
> host tests and is not a ubus method. Host coverage:
> `tests/fwlive-rpcd-security.test.js`. No ACL, DOM, or read/write-scope
> change.

> **2026-09-27 delta review (master `73a7a6a2f5`, after #869):**
> PR #854 (issue #841) and PRs #857/#862/#863 harden lab feed-source replacement,
> URL transport, host-port checks and QEMU process ownership; these are host/lab
> scripts, not shipped rpcd methods. PR #864 (issues #811–#814) isolates SDK
> probe state, retains caller traps, honors explicit build-all filters, and bounds Pages checks; #865 accepts both APK
> artifact spellings in the reproducibility check. Host tests cover these
> contracts; no real feed publish or QEMU boot was run in this review.
> #866/#867 alter buffering, scoped-IP display, frame reservations, keyed row
> paints and scroll status. Untrusted log/PTR/hash values still reach the examined
> render paths through text nodes; the recording `E()` harness and view tests
> passed. #870–#874 tighten the test runner, JSON-filter stub disclosure,
> classifier/corpus assertions and view harness; the checked-in generated shell
> differs only in comments. The host suite used a JSON-filter stub, not real
> OpenWrt jsonfilter; matched BusyBox/jshn release tests ran separately.
> Static workflow/shell checks found no new ACL grant, non-empty HTML write,
> workflow expression in a `run:` body, unpinned action, or secret staging path.
> No new security finding was confirmed by this delta pass.

**2026-09-29 #1044 shell-helper delta:** `fwlive-logging.sh` prints toggle
`ok:false` replies through `wan_log_error_json` and shares the enable/disable
preamble (WAN-zone lookup, lock, `firewall_changes_pending`). Enable still
checks `nf_log` readiness before the lock. Error codes, logger messages, and
lock/generation order are unchanged. Host coverage:
`tests/fwlive-logging.test.sh` (`wan_log_error_json` shape) plus the existing
toggle and lock suites. No ACL, DOM sink, or read/write-scope change.

**2026-09-29 #1046 adaptive-lock delta:** an unusable adaptive lock
(create failure, unwritable file, symlink, directory, FIFO or other non-regular file, or fd open failure) and
a failed state-directory check skip the state write. Missing `flock` and a
busy lock still run the update unlocked. The directory `find` runs once per
record, before the lock is opened. Host coverage:
`tests/fwlive-adaptive-cap.test.sh`. No ACL or DOM-sink change.

**2026-09-29 #1018 developer-tooling delta:** `scripts/fwlive-ast-grep.sh`
changed mode from 100644 to 100755 so its documented direct invocation works;
the script contents are unchanged. Source review confirmed it checks the
expected ast-grep version before scanning repository files. The direct
`./scripts/fwlive-ast-grep.sh` invocation passed. No shipped shell code,
untrusted-input flow, ACL, or release-pipeline behavior changed.

**2026-09-29 #1008 release-pipeline delta:** the in-repo staging allowlist now
accepts only root-level `feed-staging` / `feed-staging-*` paths (or a directory
under `out/`); nested paths with a matching basename fail closed. The host
staging-guard test covers root and nested spellings. No signing-key handling,
public-key copying, workflow, or publish invocation changed; no live publish
was run. Proof class is `host` for the guard behavior and `manual` for the
unchanged release neighbors. The full-pass gate is not met; the existing
next-tag pin checklist remains in force.

> **2026-09-26 #774 / #767 / #777 / #776 / #779 delta:** `uci_rule_names`
> captures `uci show firewall` once. `map_prefix_with_label` increments
> `_map_lines` and trips `rules_truncated` at `RULES_MAP_MAX_LINES=512`
> so first-wins duplicates cannot walk an unbounded dump.
> `maybe_snapshot_wan_log_baseline` refuses a symlink target or dir and
> applies `wan_log_lock_dir_safe` on the production `/etc/fwlive` path.
> `fwlive_adaptive_state_dir_ok` refuses group/other-writable dirs (same
> `find -prune -perm` as the logging lock). prerm redirects restore
> stdout so a failed commit cannot print rpcd JSON to opkg/apk.
> Host coverage: `tests/fwlive-rules-map.test.js` `testUciShowOnce`,
> `testRulesMapLineBound`; `tests/fwlive-logging.test.sh` symlink
> baseline; `tests/fwlive-adaptive-cap.test.sh` world-writable state dir.
> No ACL, DOM sink, or read/write-scope change.

> **2026-09-26 #828 / #825 / #772 / #775 delta:** `map_add` skips a
> `json_escape` fork when the raw key cannot contain escapes or glob
> metacharacters and is already present in `$OUT`. `resolve` skips
> producer-validated repeats before they increment `lookups` or start a
> `nslookup`. Rules-map dump temps (`_rules_dump`, `_nft_tsv`) are
> removed on normal exit and catchable HUP/INT/QUIT/TERM, not SIGKILL.
> The later #1133 delta above unlinks them before blocking work. The nft
> dump is waited in the background so a trapped SIGTERM is not deferred
> behind `setsid`. Host coverage:
> `tests/fwlive-rules-map.test.js` `testResolveDedupesBeforeLookup`,
> `testRulesTempsCleanedOnKill`; `tests/fwlive-jshn-compat.test.py`
> 33-duplicate resolve. No ACL, DOM sink, or read/write-scope change.

> **2026-09-26 #821 / #803 delta:** Packages index filtering no longer
> swallows grep I/O errors (`|| true` removed on host and in-container
> paths). `feed_publish_copy_keys` requires both public keys and fails
> closed if either path is unset or missing. Host coverage:
> `tests/feed-publish-copy-keys.test.sh`. No ACL, DOM sink, or
> read/write-scope change.

> **2026-09-26 #842 / #817 delta:** `publish-packages.yml` `build-publish`
> pins Node 22 with the same digest-pinned `actions/setup-node` as
> `fwlive-test.yml` before `validate-baseline.sh` (including `npm ci` +
> lint), with `package-manager-cache: false` so the publish job cannot
> restore a poisoned npm cache. A release run exposed that `npm ci` was
> missing from the job; add it to validation-tool setup.
> Every checkout in `fwlive-test.yml` and `publish-packages.yml` sets
> `persist-credentials: false`. Host coverage:
> `tests/ci-workflow-pins.test.sh`. No ACL, DOM sink, or read/write-scope
> change.

> **2026-09-26 #766 delta:** `publish-packages.sh` canonicalizes the
> staging path (`pwd -P`) before `rm -rf` and refuses `/`, `$HOME`, the
> repository root, and any path outside `$ROOT` or `$RUNNER_TEMP` unless
> `--allow-outside` is set. `--allow-outside` still refuses `/`, `$HOME`,
> and the repo root. Host coverage includes a symlink-to-`/` spelling.
> No ACL, DOM sink, or read/write-scope change.

> **2026-09-26 #761 historical delta (superseded by #1053):** `luci-app-fwlive` declares
> `+coreutils-timeout`; package lifecycle tests inspect built IPK control
> metadata and APK ADB `info.depends`. The rpcd helper stays fail-closed when
> the provider is absent. Poll/rules/resolve return typed `timeout_missing`
> errors before invoking their providers, and the resolver fault is not
> recorded as a negative PTR cache entry. An inner GNU `timeout --foreground`
> sends TERM at the configured budget; the outer GNU timeout runs a BusyBox
> `setsid` supervisor and KILLs its dedicated process group after the one-second
> grace. Its pipe reader stays alive until stdout closes, and the supervisor
> waits for all other live session members even if a descendant closes stdout.
> Host fault-injection covers TERM-resistant commands, early parent exit with
> stdout both open and closed, filter descendants, nft, single and looped DNS
> time bounds.
> `timeout_missing` remains a non-gating warning; a failed poll plus that
> warning shows an incomplete-installation repair message. The view keeps the
> known backend, rules error, and unrelated warnings visible when a status
> snapshot is stale; typed poll errors identify provider loss immediately,
> and a successful poll refreshes status and rules to clear stale diagnostics.
> A per-read generation prevents an older recovery status response from
> overwriting a later logging-toggle refresh in the same poll epoch.
> Timeout containment is process-group scoped: the fixed synchronous
> `ubus`, `nft`, `nslookup`, and filter-pipeline targets are covered, but a
> descendant that creates a new session or process group is outside the
> guarantee and is not claimed by host or guest tests.
> Healthy installs show no missing-provider warning. Host view tests and live
> Playwright cover stale-state handling, repair, and in-session recovery.
> QEMU 24.10.8 verified an opkg upgrade
> from released 0.1.46 to test candidate 0.1.47, automatic provider
> installation, and the missing-binary diagnosis through ubus and the live
> browser. No ACL, DOM sink, or read/write-scope change.

> **2026-09-24 #606 delta:** `wan_filter_log_decimal` rejects digit runs
> longer than 10 before `$ (( ))`, so a 20-digit UCI `log` value cannot
> kill dash or wrap on BusyBox. Enable/disable/status keep the existing
> non-numeric fallbacks. Selftest pins oversized and malformed inputs
> without asserting a wrap integer. No ACL, DOM sink, or read/write-scope
> change.

> **2026-09-24 #663 delta:** `restore_wan_log_baseline` keeps the recovery
> marker until the post-restore firewall reload succeeds (including the
> already-at-baseline retry path) and returns nonzero on reload failure.
> Reload still runs without the flock; the helper re-acquires before
> unlinking so a concurrent enable cannot drop the marker while UCI no
> longer matches. Host coverage stubs failing reload and a post-reload
> UCI race. No ACL, DOM sink, or read/write-scope change.

> **2026-09-24 #665 delta:** poll treats a zero-exit filter body without a
> numeric `messages_received` as unhealthy (`_filter_ok=0`), so the
> adaptive merge fallback of 0 cannot clear hot/shed. A valid empty ring
> still includes the count. Host coverage pins missing-count vs
> `messages_received:0`. No ACL, DOM sink, or read/write-scope change.

> **2026-09-24 #664 delta:** `enrich_rules_dump` treats a failing
> `nft_dump_fields` awk pass as `_enrich_error=tsv_failed` and continues
> with UCI-only rules instead of exiting under `set -eu` before JSON.
> Host coverage stubs `awk` exit 7 on `call rules`. No ACL, DOM sink, or
> read/write-scope change.

> **2026-09-24 #637 delta:** `sdk_matrix_validate_version` now rejects
> unknown `--version` values and non-numeric patch suffixes; it accepts
> `SDK_MATRIX_VERSIONS` plus `latest`/`SNAPSHOT` and
> `^(23\\.05|24\\.10|25\\.12)\\.[0-9]+$`. No ACL, DOM sink, or read/write-scope
> change.

> **2026-09-24 #590 delta:** The publish workflow fetches the live Pages
> `manifest.json` (cache-bust `?cb=${GITHUB_RUN_ID}`, no-cache headers) and
> runs `guard-feed-deploy.sh` before deploy. HTTP 404 (no live manifest yet)
> still validates the staged manifest `git_tag` against the release tag and
> skips only the live-version comparison (bootstrap / wiped `gh-pages`).
> Other non-200 or curl failures fail the job. Tags must be
> `vMAJOR.MINOR.PATCH` (1–9 digits per component) at Resolve release tag,
> not only in the guard. `allow_rollback` defaults false. A rejected or
> failed downgrade guard aborts the `build-publish` job, so GitHub Release
> assets are also not uploaded for that run. No ACL, DOM sink, or
> read/write-scope change.

> **2026-09-23 #592 delta:** `feed_publish_find_artifact` requires the
> expected `PKG_VERSION` and fail-closes when no filename matches that
> version. Mtime ordering applies only among matches; equal-mtime
> lexicographic `ls -1t` order is a secondary pick, not a version
> substitute. Host coverage includes equal-mtime and version-mismatch
> cases. No ACL, DOM sink, or read/write-scope change.


> **2026-09-23 #421 slice 2:** Feed install smoke compares the guest
> `opkg info` / `apk query` version to the published `Packages.gz` /
> `packages.adb` index for that cell. No ACL, DOM sink, or read/write-scope
> change.

> **2026-09-23 #421 delta:** The publish workflow gains a periodic 25.12 feed
> smoke and the pages wait includes the APK key (`fwlive-feed.rsa.pub`). No
> ACL, DOM sink, or read/write-scope change.

> **2026-09-23 #458 delta:** The shipped `fwlive-logging.sh` helper comment now
> matches fd-inheritance (`exec 9>>` + `flock 9`; recovery is until the last
> fd-9 inheritor exits, not merely the holder) and the reload-failure rollback
> re-acquire (read-compare-restore is atomic). No ACL, DOM sink, or
> read/write-scope change.

> **2026-09-23 #490/#451/#519/#520/#521 delta:** CI pins `ruff==0.16.8` in both
> workflows; `publish-packages.yml` uses a `publish-packages` concurrency
> group with `cancel-in-progress: false` and `queue: max` so a third pending
> tag is not dropped; SDK cache patch dirs come from
> `sdk_matrix_release_version_labels` instead of a hardcoded list; symlink
> guards run before `mkdir`; inspect-step digest diagnostics print via
> assignment `|| { echo; exit 1 }` under `set -e`; long jobs set
> `timeout-minutes` (test 30, test-ipk-payload 45, build-publish 180;
> smoke stays 45). No ACL, DOM sink, or read/write-scope change.

> **2026-09-23 #434 delta:** `scripts/agent-build-and-deploy.sh` is ipk-only
> (23.05/24.10 `opkg`). A non-`.ipk` `--ipk` path (including a missing
> `.apk`) dies with a pointer to `qemu-install-fwlive.sh` before the file
> existence check. SSH host-key default and `--lab-only` opt-in are
> unchanged. No ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #494 delta:** `verify-reproducible-build.sh` preserves
> `artifact_sha`'s exit status (no `read <<< "$(...)"` mask) and rejects an
> empty hash on both passes, so a missing artifact cannot compare equal and
> print `OK`. Host coverage drives `verify_one` with empty `out/` and a
> pass-2 disappearance. No ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #518 delta:** `verify-reproducible-build.sh` locates artifacts
> under the resolved `SDK_MATRIX_PACKAGE_ARCH` directory and honors
> `--target` / `OWRT_VERIFY_TARGET`. A missing arch dir fails `artifact_sha`.
> Host coverage checks armsr vs an x86_64 decoy. No ACL, DOM sink, or
> read/write-scope change.

> **2026-10-14 #1281 / #1282 delta:** `verify_one` now returns nonzero when
> the initial docker-sdk build, `sdk_matrix_make`, `sdk_matrix_copy_out`,
> or `sdk_matrix_clean_package` fails (`main` uses `|| fail=1`, so errexit
> does not apply). Host coverage plants a leftover ipk, injects clean/make
> failure, and asserts no `== OK:`. `sdk_matrix_clear_out_packages`
> returns nonzero when `rm -f` fails, and `sdk_matrix_copy_out` returns
> before the existence check when that clear or the docker copy-out fails,
> so a leftover package cannot be reported as this build. The fallback
> `cp` no longer uses `|| true`, so a failed copy fails the container
> instead of leaving a partial package for the existence check. Host Packages indexing uses
> `command -v mkhash` and refuses `/builder/...` SDK paths;
> `feed_publish_probe_mkhash` remains isolated for `SDK_MATRIX_*` leaks but
> is not the host indexer. Skill step 5 re-check: workflows keep SHA-pinned
> actions and do not interpolate inputs into `run:` bodies; `ipkg-make-index.sh`
> stays commit+sha256 pinned; secret key files and `*.tmp` siblings stay
> gitignored; no secret path reaches `feed-staging/`. No ACL, DOM sink, or
> read/write-scope change.

> **2026-09-22 #435 delta:** `sdk_matrix_copy_out` now removes matching
> luci-app-fwlive ipk/apk files from the destination (`$dest/fwlive` and
> dest-root globs) before copying, then fail-closes if no matching artifact
> exists after copy. A leftover package from an earlier build cannot satisfy
> the existence check when this invocation copies nothing. Host coverage
> plants a stale matching IPK, stubs docker copy as a no-op, and requires
> copy_out to fail. No ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #495 delta:** `feed_publish_find_artifact` now selects the
> newest-mtime luci-app-fwlive ipk/apk under a reused `out/` tree (`ls -1t`)
> instead of the alphabetically first name (`ls -1`). A leftover
> `luci-app-fwlive_0.1.44_all.ipk` therefore cannot win over a later-built
> 0.1.45/0.1.46. Host coverage plants a later-named newer file that
> alphabetical `ls -1` would not pick. No ACL, DOM sink, or read/write-scope
> change.

> **2026-09-22 #504 delta:** nft dump parse is one awk pass (`nft_dump_fields`)
> writing TSV to a second tempfile, then `map_from_nft_stream` stops at the
> map byte/key cap. The dump is not buffered in a shell variable. Host
> coverage includes overflow and one-pass cases. No ACL, DOM sink, or
> read/write-scope change.

> **2026-09-22 #492 delta:** `rules` performs one `nft list ruleset` dump
> for detect and parse. A missing or failed dump is `unknown`/`no_backend`
> (`nft_failed` is no longer produced). Host coverage asserts a single dump.
> No ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #491 delta (superseded by #1053):** poll ubus log-read and the firewall filter each
> run under `POLL_TIMEOUT` (5s) via `run_with_timeout`. Timeout or a missing
> `timeout` binary fails closed (`log_read_failed` / `filter_failed`) instead
> of hanging the rpcd worker. Host coverage uses a hung ubus stub. No ACL,
> DOM sink, or read/write-scope change.

> **2026-09-22 #441 delta:** `FWLIVE_JSHN_SH` defaults to
> `/usr/share/libubox/jshn.sh`; it is a host-test override, not a
> LuCI/session-controlled env (rpcd worker env is root-owned, not set by
> unprivileged ubus callers). Named jshn poll-cap failures go to logger,
> not poll JSON `error`. Leading-zero strip in `poll_clamp_lines` is
> in-shell so a default-50 poll does not add a `sed` exec. No ACL/DOM
> change.

> **2026-09-22 #502 delta:** post-commit WAN-log verify mismatch now returns
> rc 2 from `commit_wan_log_change`, still reloads fw4, and reports
> `firewall_commit_raced` with `ok:false`/`changed:false` instead of rolling
> back a foreign writer's committed UCI. Host coverage pins the JSON and the
> reload. No ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #506 delta:** `parse_nslookup_name` treats `name =` as a whole
> token and rejects the phrase `domain name =` even when `domain` and `name`
> are separated by repeated whitespace. Host coverage includes
> `domain  name =` and tab-space variants. No ACL, DOM sink, or
> read/write-scope change.

> **2026-09-22 #503 delta:** WAN-log reload rollback (`restore_wan_zone_log`)
> now returns non-zero when `uci commit firewall` fails, and reverts its own
> orphaned staging when the remaining `uci changes` list is only that log
> option. Callers therefore report failure instead of a false rollback
> success, and a later toggle is not stuck on `firewall_changes_pending`.
> Host coverage drives a commit-failure stub and requires the revert. No ACL,
> DOM sink, or read/write-scope change.

> **2026-09-22 #507 delta:** the JSON summary decoder keeps the BusyBox-awk
> Latin-1 `%c` path for `\uXXXX` in 1..255 and collapses code points outside
> that range (no UTF-8 materialization). The generator documents this limit;
> host tests pin `euro\u20acrule` → `eurorule`, Latin-1 `\u00e9`, and NUL
> drop. No classifier, ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #543 delta:** `resolve` skips non-string `addresses` elements
> instead of ending enumeration, so later valid IPs still resolve. Skipped
> types do not set `truncated` (`truncated` remains `RESOLVE_MAX` /
> `RESOLVE_BUDGET` only). Host coverage:
> `tests/fwlive-rpcd-security.test.js` and
> `tests/fwlive-jshn-compat.test.py`; no ACL, DOM sink, or
> read/write-scope change.

> **2026-09-22 #500 delta:** WAN log baseline remains enable-only. Disable of
> a pre-existing/foreign log bit is not snapshotted, so uninstall restore
> will not put that bit back. Package README and the helper comment record
> that hole as the product contract. Host coverage asserts disable without a
> prior enable neither writes a baseline nor restores the foreign bit; no
> ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #498 delta:** `fwlive-log-filter.sh` now removes its temporary
> JSON file and exits with the signal status for HUP/INT/QUIT/TERM instead of
> continuing after a trapped signal. Host coverage interrupts a live
> `jsonfilter`, requires the TERM status, and verifies tempfile cleanup; no
> ACL, DOM sink, or read/write-scope change.

> **2026-09-22 #505 delta:** the adaptive state writer now scopes its 077
> umask to the temporary-file write, so fail-open callers do not change the
> surrounding rpcd shell's umask. Host coverage checks both unchanged caller
> umask and 0600 state-file creation; no UCI, ACL, DOM sink, or
> read/write-scope change.

> **2026-09-27 #894 delta:** anonymous and named firewall rule names now come
> from the same `uci -q show firewall` output, with a 512-name processing cap
> and explicit `rules_truncated` status. The rules-map path no longer invokes
> `uci get` once per named section. Host coverage checks the cap with 600
> duplicate names and verifies the first result is retained; no ACL, DOM
> sink, or read/write-scope change.

> **2026-09-21 #416 delta:** The rules map now performs a second `uci -q show firewall` pass for named `config rule` sections and attempts one filtered `uci -q get firewall.<section>.name` per section; missing UCI or name remains non-fatal. The branch tests cover a named section lookup and retain first-wins and whitespace-filtering coverage.

> **#389 lifecycle follow-up:** the packaged hook now understands the generated opkg wrapper (`<wrapper> remove`), APK 3.0's version-valued `pre-deinstall`, and skips upgrade/empty/unknown actions, `PKG_UPGRADE=1`, and non-version `1a2`. Host tests execute extracted `prerm-pkg` (so an always-restore body fails) and model the opkg `default_prerm` `$1-pkg` hop; installed uninstall restoration is in [the dated #389 evidence](../evidence/issue-389-2026-09-20.md). Same-version reinstall cells are no-op preservation checks only and do not exercise the hook.
> **2026-09-27 #848 evidence:** a version-changing 25.12.5 APK upgrade
> 0.1.43-r1 → 0.1.44-r1 ran the new package's `post-upgrade`, not the old
> package's `pre-deinstall`; the WAN `log` bit and baseline marker survived.
> apk-tools 3.0.5 runs `pre-deinstall` only on uninstall (`apk del` /
> `newpkg == NULL`). The dated QEMU trace is in
> [issue-848-2026-09-27.md](../evidence/issue-848-2026-09-27.md). This does
> not prove every future apk-tools release or turn the old-version argument
> guard into a required upgrade path.

> **Status:** 81 listed controls in force (counted in the table below); 0 open security findings in this ledger. This delta found no new vulnerability; proof limits remain explicit below. Housekeeping GHAS sub-features N/A on personal account (#293 H2 closed).
> **2026-09-22 #443 delta:** the fetch-pin regression gate now identifies the executable `verify_downloaded_sha256` call site rather than the function definition, and its negative fixture proves extract-before-verify fails the gate. This strengthens supply-chain test coverage only; no shipped runtime, ACL, DOM sink, or command-surface change.
> **2026-09-22 #457 delta:** the reload-failure rollback now captures the committed log value and performs a post-stage foreign-delta check before its `uci commit firewall`; a race aborts and removes only the rollback staging. Host coverage exercises the rollback race; no ACL, DOM sink, or read/write-scope change.
> **#392 base:** added a reusable QEMU smoke that authenticates two temporary LuCI/uhttpd `/ubus` sessions, exercises all six declared fwlive methods for the granted session, proves that the same session cannot call `log.read`, asserts a `luci-base`-only session can call `file.list` then is denied sampled fwlive methods with JSON-RPC `-32002`, and restores `/etc/config/rpcd` on exit. The host harness checks syntax and the evidence boundary only; it does not claim live ACL enforcement. The stacked follow-up records the live result.
> **#392 R4b:** the installed LuCI/uhttpd session smoke passed on OpenWrt 24.10.8 x86_64. A temporary account with the `luci-app-fwlive` ACL called all six declared fwlive methods and was denied `log.read` with JSON-RPC code `-32002`. An authenticated `luci-base`-only account first succeeded at `file.list`, then was denied sampled `logging_status` (read) and `enable_wan_logging` (write) with the same code; the remaining four fwlive methods were not called on the deny session. The artifact records the package/source and in-tree plugin/ACL SHA-256 values and quotes the helper stdout, including `guest rpcd backup restored and hash verified`.
> **Current delta:** 2026-09-21 #418: the installed-matrix `validate_matrix_install_ipk` path invokes `qemu-install-fwlive.sh --artifact-only`; that mode removes the known source-synced files and force-reinstalls the selected package artifact before the matrix smoke, preventing the matrix path from being overlaid by the source tree. This records the branch's validation-path behavior; no new live matrix result is claimed here. Prior: 2026-09-20 #389: the package `prerm` is defined before LuCI's `BuildPackage` call so the restore hook is included in both IPK/APK artifacts; host coverage models generated opkg wrapper arguments, APK 3.0 version-valued uninstall arguments, upgrade/empty/unknown fail-closed paths, `PKG_UPGRADE=1`, a literal-dot version glob, the opkg `default_prerm` `$1-pkg` hop, and non-root staging installs, and it executes extracted `prerm-pkg` so an always-restore body fails. QEMU uninstall restoration is in [the dated evidence](../evidence/issue-389-2026-09-20.md): 24.10.8 armsr IPK (`qemu-logging-uninstall-smoke.sh` uninstall only; root-SSH `ubus` observations for `poll`/`resolve`/`rules`/enable/disable are recorded separately and are not session proof), 24.10.8 x86 IPK uninstall, and 25.12.5 APK uninstall; same-version reinstall is a no-op preservation check, not hook proof. No ACL, DOM sink, or read/write-scope change. Prior: 2026-09-20 #378 Phase 2 rpcd/LuCI and #388: the rules map is nft-only (`iptables-save` dump path and `__rulesmap_iptables` CLI hook removed; detect failure is `unknown`/`no_backend`; nft dump failure keeps `nft_failed`), `legacy_iptables_detected` is shown as a non-gating `#fwlive-backend` `textContent` clause, and rule links always use `admin/network/firewall/rules`. Prior: 2026-09-20 #394 host coverage for exact rpcd/ACL method ownership, hostile chip/hash/table values, and fail-closed shell/toggle paths; the `q` chip fix keys behavior from `spec.key` while preserving display labels. Prior: #384 live `/proc/net/if_inet6` check on the current 24.10.8 and 25.12.5 QEMU pins (stock stack present including `lo`; `ipv6.disable=1` missing file; IPv4-only enable allowed), #371 nf_log backend normalization and independent IPv6 family readiness, plus #383 follow-up to #373: no-zone candidates now travel through `logging_status` and render as text nodes in the LuCI empty state and toolbar; no ACL grant, DOM sink, read/write-scope, or HTML sink change.
> **2026-09-22 #455 delta:** logging bit helpers now canonicalize digit-only UCI values before arithmetic, so leading-zero values such as `08` and `010` remain valid decimal input and cannot abort the logging RPC; invalid values retain the existing fail-closed behavior. Host coverage exercises the helper and complete `logging_status` JSON path; no ACL, DOM sink, or read/write-scope change.
> **2026-09-22 #428 delta:** adaptive-cap planning now probes upward by doubling a retained cold full-sized cap (250 → 500 → 1000 → 2000) instead of oscillating directly between the weak-device floor and the maximum; deterministic shell coverage exercises the sequence. No UCI, ACL, DOM sink, or command-surface change.
> **2026-09-21 #419 delta:** the required log-pipeline path is now used by the validation-matrix smoke, feed-install smoke, and multi-architecture smoke callers via `--require-log-pipeline`. It fails on firewall-rule setup, traffic generation, log read failure, invalid/non-array row JSON, or zero parsed rows; zero-row reads are retried up to five total attempts with a one-second delay between attempts, and the successful message reports the parsed row count. This records branch/tested validation behavior only; it claims no new live result or security finding.
> **2026-09-22 #453 delta:** `resolve` now reports `"truncated":true` when its lookup-count or wall-clock budget stops before all valid addresses are processed. Completed lookups with no PTR are present as empty-string `names` values so the view can fail-mark them; addresses omitted from `names` stay retryable. Existing no-resolver, load-shed, malformed-input, and per-address lookup contracts are unchanged; no ACL, DOM sink, or read/write-scope change.
> **2026-09-22 #456 delta:** the adaptive reply merger now treats `{}` as an object with an empty member prefix, producing valid JSON when adaptive fields are appended. Existing non-object passthrough and reply-shape behavior is unchanged; no ACL, DOM sink, or read/write-scope change.
> **Last review:** 2026-09-18 delta on #365/#366 behavior-preserving view/rpcd refactors (rules-map dump paths, selftest comparisons, and logging-toggle handler sequencing; host gates green; no ACL, DOM sink, or command-input change); prior 2026-09-16 delta on #347 frozen Auto/Manual fetch-budget contract (validated browser-local discrete values, success-only `effective_limit`, error-path omission, and status text via `textContent`; no ACL change); prior 2026-09-15 delta on #339 weak-device 250-row display cap (server boolean gate, status text via `textContent`, no ACL or HTML-sink change) and candidate browser matrix; prior 2026-09-15 delta on #306 request serialization, filter-failure health gating (structured error-key match and secure sticky-/tmp tempfile), conservative UTF-8 summary bound, and cooldown-expiry probing (no ACL or DOM-sink change); prior 2026-09-15 delta on #306 bounded server summary aggregation (same classifier pass, escaped JSON byte cap, adaptive-off omission) and summary UI (`textContent` only); prior 2026-09-14 delta on accurate `messages_received` counting (filter-side `jsonfilter` enumeration, one awk pass, no duplicate reply key) and Layer 3 weak-device procfs detection (read-only `MemTotal`/processor count, fail-closed boolean, no ACL change); prior 2026-09-13 delta on #306 Layer 2 client backoff (visibility pause, RTT cadence, adaptive/shed banners via `textContent` only; resolve `disabled:load` without treating as DNS fail); prior 2026-09-12 delta on #306 Layer 1 adaptive poll cap (always-on; test/triage override via env/sentinel; state file flock; no UCI); prior 2026-09-11 delta on release-notes pipeline (#322 follow-up); shell-helpers delta same day (#321/#308); full-surface housekeeping review 2026-09-08 (H1 stale branch deleted; H2 Validity checks + Non-provider patterns plan-gated — not available on personal GitHub accounts; tracked upstream in [housekeeping#24](https://github.com/lucas-albers-lz4/housekeeping/issues/24)).
> **Open:** None from #293. Housekeeping may still emit `secret_validity_checks_off` / `secret_nonprovider_patterns_off` as false positives until [housekeeping#24](https://github.com/lucas-albers-lz4/housekeeping/issues/24) lands plan-aware scanning.
> **Next:** On the next `v*` tag, re-check pins and run full docker usign (gap 4). The full surface re-pass is deferred — the gate criteria are not met (skill § Multi-model pass / full-pass gate). Lab gaps 1–3 ran as smoke tests on 2026-09-04 (`./scripts/qemu-security-gaps-smoke.sh` green). The gap 2 flock residual is unchanged.
> **How to verify:** `./scripts/fwlive-test.sh` runs automated host checks. Multi-model pass: [`.cursor/skills/security-audit/SKILL.md`](../../.cursor/skills/security-audit/SKILL.md) § Multi-model pass. Values current as of this PR.

What has been reviewed, when, with what strength of proof, and what is still
open. This document is the **record**; it owns no rules.

| Read this for | Go here |
|---------------|---------|
| What we trust, invariants, ACL scope, supply-chain surface | [security-model.md](security-model.md) |
| How to run a pass (multi-model stages + surface steps) | [`.cursor/skills/security-audit/SKILL.md`](../../.cursor/skills/security-audit/SKILL.md) |
| Whether a surface was checked, and whether a control is *proven* | this file |

Start here before a pass. Do not re-derive the trust boundaries, and do not
reopen an accepted residual without new evidence.

## Review goals

| Goal | Examples in this repo |
|------|------------------------|
| Exploit | Injection, ACL bypass, XSS from log data, privilege escalation |
| Data corruption / availability | Log pipeline failure, lock issues, UCI sweep |
| Supply chain | Unpinned tooling, signing keys, feed trust |

> **2026-09-19 #370 delta:** Host coverage now pins exact rpcd/ACL method parity and read/write isolation, representative reply-shape fixtures, hostile table text under the recording LuCI E harness, fail-closed shell cases, IPv6 PTR parsing, fuzzy PO rejection, and ipk/apk payload layout/modes. The filter accepts an explicit dump directory for host fidelity, while the production rpcd caller passes /tmp; no ACL grant or DOM sink changed.

> **2026-09-21 #370 payload follow-up:** The required per-PR payload job builds and inspects current-version 23.05 IPK, 24.10 IPK, and 25.12 APK artifacts with `FWLIVE_REQUIRE_PACKAGE=1`. The format-aware payload inspector checks shipped modules, ACL/menu files, libexec layout, and executable modes; the lifecycle test executes extracted IPK `prerm-pkg` cases and checks the APK pre-deinstall contract when present, while APK data-only extraction does not execute the APK hook.
>
> **2026-12-14 #1624:** The #557 gate now selects four SDK builds, adding 25.12.5 armsr/armv8 to the three x86/64 builds. Host tests cover the verifier path matcher and the four module layouts on every PR.
>
> **2026-09-23 #557:** The `test-ipk-payload` check still always reports (job id stays required). The three-cell SDK build and `FWLIVE_REQUIRE_PACKAGE=1` inspect run only when packaging-relevant paths change, or when path detection fail-closes (missing/all-zero/unusable base SHA, fetch failure, or diff failure). Host `test` still runs the source-shaped payload/lifecycle inspectors on every PR.
>
> **2026-09-19 #378 Phase 2 delta:** `rules` is nft-only. The `iptables-save` dump path, `IPTABLES_TIMEOUT`, and `__rulesmap_iptables` CLI hook are gone. Detect failure is `unknown`/`no_backend`; a selected nft dump still uses `nft_failed`. Sticky `/tmp`, mktemp fail-closed, the then-current timeout arrangement (later removed by #1053), size/key caps, and first-wins dedup are unchanged at this historical snapshot. No ACL, DOM sink, or LuCI change.

> **2026-09-19 #373 delta:** WAN-zone selection now considers the exact zone name `wan` or effective `network` membership in `wan`/`wan6`, where an omitted network option falls back to the zone name. The first matching zone in firewall config order wins; no-zone replies JSON-escape the discovered zone names. The repository's 25.12-era firewall/network fixtures and lab preparation scripts were also checked for device- or subnet-scoped firewall zones; none appeared, so no device tokens were added to the match set. No ACL, command-input, or DOM-sink change.

> **2026-09-19 #383 delta:** `logging_status` now carries the JSON-escaped no-zone candidate list, and the LuCI empty state and toolbar render candidate names through array-wrapped `E()` text children. Section ids are used as the effective name when UCI omits both `name` and `network`, covered by a host fixture; screenshot fallbacks reject an empty zone id. Lock and finder fixtures now exercise the real zone declarations and no-zone status shape. No ACL or HTML sink change.

> **2026-09-20 #394 delta:** Host tests now pin the exact rpcd read/write method arrays, recursive LuCI sink behavior, hash restoration, deterministic dependency failures, and table formatting. The `q` chip uses its field key for behavior while retaining its display label; no ACL grant or shipped HTML sink change.

> **2026-09-20 #388 delta:** `legacy_iptables_detected` is no longer ubus-only. The view appends one allowlisted `_()` clause to `#fwlive-backend` via `textContent` and warn-tint. Enable CTA, `ready`, and `blockers` are unchanged. Rule links always go to `admin/network/firewall/rules`; the iptables/nftables status-page branches and `using iptables` label are removed. No ACL or HTML sink change.

## Why a ledger and not just a model

`security-model.md` states what must be true. It cannot tell you whether anyone
checked, or how hard they checked. That gap is not theoretical: two entries on
the Known-good list were falsified in the 2026-08-12 pass, both because the
original conclusion came from reading a line of code rather than executing it.
A claim with no proof class attached is a belief.

## Proof classes

Every control carries one. The class is the *weakest* evidence the control
currently rests on.

| Class | Means | Example |
|-------|-------|---------|
| `host` | Asserted by a test in `tests/`, run by `./scripts/fwlive-test.sh` in PR CI | ACL does not grant `ubus log.*` |
| `lab` | Demonstrated against a running QEMU guest | Live ACL enforcement on a real rpcd |
| `formal` | Explicit finite-state model checked by pinned TLC; the model documents its source abstraction and does not prove code equivalence | Lock serialization and rollback interleavings |
| `manual` | Confirmed by inspection or a one-off run, not re-checked automatically | Anything with no test behind it |

`manual` is not a failure — some things cannot be cheaply automated — but a
`manual` control on a security boundary is a standing invitation to drift, and
should carry a note saying what would raise it.

## Surface coverage map

### 2026-12-21 — private recovery and explicit retry (#1716)

- The [integration review](../../experiments/wan-contract/promotion-review.md)
  covers the size snapshot, interrupted Disable and rollback growth.
  Status uses the bounded state decoders with fixed paths. It reads
  the generation around the intent without initializing state.
  Only a fixed blocker is sent to the UI for a matching unconfirmed stop.
- Retry uses the existing Disable permission and owner checks.
  Neither a status read nor a missing response initiates a write.
  Compensation checks the new input and projected size before replacing
  the plan. Oversized growth preserves the prior evidence.
- The guest harness extends host observation for two stress cases.
  The normal QEMU default, service deadlines, public ACL and shipped
  routes remain unchanged. The guest fault hooks stay outside the APK.

### 2026-12-21 — private Enable control and serializer matrix (#1727)

- The [updated recovery build](../../experiments/wan-contract/integration-readiness.md#recovery-controls-and-serializer-checks)
  uses a fixed status blocker and translated text nodes. The worker
  checks the smaller combined input limit for an inactive selected
  zone. The final stability check and independent writer checks remain.
  No configuration contents pass to the message or the browser.
- The browser follows the existing status and write permissions. No
  extra RPC, command, ACL grant or release change. The serializer
  comparison uses disposable networkless overlays, read-only fixtures
  and a temporary configuration directory on each guest.

### 2026-12-21 — private recovery allowance (#1727)

- The [recovery experiment](../../experiments/wan-contract/integration-readiness.md#bounded-recovery-trial)
  reuses the split input limits for status and Disable. Both read up to
  512 KiB including staged changes. Enable keeps its 256 KiB ceiling.
  Both changing actions compare snapshots and budget for rollback.
- The host fixtures preserve operator edits and existing evidence.
  Disposable guests cover failed reload compensation, retry and owner
  interruption. Status visibility does not imply permission to write.
  A disabled oversized file may still expose an unusable Enable button.
- No change to feed files, ACLs, v2 records, removal hooks or signing.
  A larger input can increase memory use. Keep these limits private
  pending review of supported serializers and device costs.

### 2026-12-21 — private forecast package (#1727)

- The [installed trial](../../experiments/wan-contract/integration-readiness.md#installed-forecast-comparison)
  counts normalized bytes under the existing lock before a changing
  Enable publishes recovery state. It reserves space for compensation.
  The host test alone records the count and injects operator edits.
- A changed snapshot after counting or on opening the writer stops
  the write. The final precommit comparison remains. External writers
  can still race after that comparison. Serializer changes need retesting.
- The guest fixture uses a temporary reload failure in disposable QEMU.
  It checks staged edits, retained evidence, retry and independent removal.
  Explicit Disable still refuses already oversized inputs. The 256 KiB
  limit, shipped launcher, ACLs and release workflow are unchanged.

### 2026-12-21 — private integration trial (#1716, #1727)

- Host. The [input comparison](../../experiments/wan-contract/integration-readiness.md)
  reproduced an unavailable Disable after normalization. A separate
  namespace-only prediction refused a new over-budget Enable before
  generation, marker or intent publication. The selector probe now
  proves the smaller boundary reached identity capture.
- Lab. The delayed reply notice uses fixed translations and the existing
  status text node. Its timer sends no RPC. Browser observations apply
  to the private package. The size prediction is absent from that package.
  The ACL, installed launcher and signing workflow remain unchanged.
- Next. Keep the scope on input growth and existing oversized recovery
  before promotion. No release or new shipped surface in this pass.

### 2026-12-20 — experimental direct WAN identity size (#1708)

- Source. The [direct preflight](../../experiments/wan-contract/owner-routing.md#larger-identities-in-the-direct-dispatcher)
  retains the snapshot checks and passes an unmodified identity in memory.
  Its separate size budget includes nested escaping and room for rollback.
  No change to command arguments, installed ACLs, recovery encoding, locked
  comparison or the separate shell handoff.
- Host. The private dispatcher checks promotion and compensation at the
  ceiling, staged refusal before retry, and delegation beyond either bound.
  Successful direct calls launch only the dispatcher and reload path.
- Next. Keep the independent restore and CLI paths under review for large
  identities across package replacement. No production change or new
  full-pass trigger.

### 2026-12-20 — isolated WAN dispatcher prototype (#1708)

- Source. The experimental C1 copy changes only toggle dispatch. Fixed
  method actions and module paths keep request data out of command strings.
  Only an explicit preflight delegation enters compatibility. Binding
  ambiguity, failed loading and unknown transaction outcomes terminate.
  The separate compatibility check refuses empty list items before a native
  handoff or a CLI-only fallback. The ACL and package inputs are unchanged.
- Host. The [private dispatcher comparison](../../experiments/wan-contract/owner-routing.md#isolated-c1-dispatcher)
  checks discovery, unknown methods, argument count, ignored stdin fields,
  persisted state and successful executable launches. Dropping a committed
  reply produced a tracking error with one generation and one stub reload.
  The opt-in fixture enters after authorization. The existing rpcd security
  suite, shell self-test under BusyBox ash and ShellCheck cover the control.
- Next. Verify guard lifetime, actual rpcd authorization, operator races and
  service behavior on disposable guests before considering promotion.
  No shipped boundary changed or full surface pass was triggered.

### C1 discovery failures during dispatcher loading (#1690)

- Source. The launcher checks the fixed interpreter and companion for
  discovery. The guard still verifies rpcd as the direct parent. Its
  ucode entry loads one adjacent dispatcher. Only discovery executes
  inside the handler. It emits an empty object on load or initialization
  error. Calls execute once outside the handler with the same PID, stdin
  and arguments. There is no alternate worker or ACL change.
- Host. The entry returned exit 125 and exactly `{}\n` on discovery
  with missing files, a throwing module initializer, an empty file or
  an invalid schema return value. The entry prints the single signature
  only after verifying a nonempty object. Missing files
  yielded no call output. Repair restored all six signatures. The export
  test compares the two files to their sources and checks their modes.
- Lab. A disposable x86_64 overlay tested missing companion, absent
  dispatcher and malformed policy import separately. A further probe
  installed an empty dispatcher before restart. Each gave a cached
  Rules failure, a fresh login without fwlive after restart and working
  nft Rules after repair. The first harness stopped before injection
  checks completed because it used a helper before definition. The host
  assembly test now checks probe order.
- Limits. The entry cannot answer for arbitrary damage to itself, the
  interpreter or guard, or a concurrent replacement during exec.
  Check the signed package pair separately and defer the full audit to
  the release gate.

### 2026-12-19 C1 registration and input boundaries (#1662, #1663)

The `native-host` PR job builds pinned ucode and runs
`experiments/ucode-rpcd/c1/test.sh` through `native_poll` in
`scripts/lib/native-contracts.sh`. The policy requires two affirmative
booleans for one session. Missing, malformed and throwing access replies
stop at the affected grant. Invalid session shapes never connect.
The ordinary `test` job skips this lane without `UCODE_BIN`.

- `manual` — Reproduced newline acceptance with a newer ucode regex
  engine. Requiring 32 lowercase hex digits rejects it on both engines.
  The native job checks these inputs on the pinned interpreter. A future
  toolchain update should repeat the comparison on the candidate build.
- `host` — The CI tests for the shipped implementation cover RPC
  security, WAN recovery and LuCI error handling and retry. See
  `tests/fwlive-rpcd-security.test.js`, `tests/fwlive-wan-recovery.test.sh`,
  `tests/fwlive-view-poll-error.test.js` and
  `tests/fwlive-view-fetch-budget.test.js`.
- `lab` — [Transport checks](ucode-rpc-validation.md#c1-transport-checks)
  ran on the submitted pair and the C1 overlay in disposable OpenWrt
  25.12.5 boots. The submitted ARM64 guest closed one upload early and
  returned a parse error for another. Both C1 x86 Q35 uploads returned
  parse errors under software emulation. None reached the launcher.
  Both builds rejected invalid sessions and oversized input. The guest
  checks the firewall hash, staged changes and WAN markers before
  exercising real writes.
  The C1 guard and ABI refusals survived rpcd restart. Peer failures,
  repaired registration and the original six-method smoke passed.
- `manual` — One temporary launcher maps to a constant unknown method
  and pauses the verified guest rpcd parent to observe exit 1. A second
  counts invocations across the POST limit without recording arguments.
  The fixture removes both mounts before the worker checks.
  Requests stay in the private guest directory. No shipped ACL, launcher,
  read fallback or WAN transaction change. Full pass deferred because
  this test-only change raised no new class of finding. Final package
  qualification and performance acceptance remain open.

### C1 private qualification update (#1667, #1688)

- Host. A complete synthetic plan checks both the absolute and relative
  loaded RPC ceilings. At the boundary five high values pass and six
  fail. The earlier incomplete plan remains a separate test.
- Lab. The [optimized pair](../evidence/issue-1667/optimized.md)
  completed 30 traced boots with a short-512 latency overage. The
  [discovery candidate](../evidence/issue-1667/candidate.md) passed
  installed file, login, recovery and reboot checks on both targets.
  The first stock long-record group exceeded one RSS limit. No retries.
- Limits. Guest pin changes were private. The committed replay profiles
  still use their original inputs. This evidence does not authorize
  promotion or replace the release audit.

### 2026-12-18 reference poll workload (#1662)

- `lab` — [Submitted pair](../evidence/issue-1662/baseline.md) in isolated
  x86 Q35 guests, 54 authenticated batches with one or two concurrent
  readers. Fixed short and padded fixtures, ordered replies and configuration
  restoration passed. The opt-in probe waits for the last 2,000 of 2,300
  records. Existing callers keep the full readiness check.
- `manual` — The #1662 runner selects a separate pinned key and full
  manifest only by explicit request. The x86 poll cells also pin the
  sampler and verify fixture hashes on a read-only disk. Workload validation
  precedes service changes. Reviewed fixed ring and padding values,
  private request files and cleanup. No logged session identifiers in the
  CSV. No change to shipped RPCs, ACLs, release signing or the trust model.
  Full pass deferred for this experiment-only change. The baseline does
  not establish C1 correctness, worker cancellation or forwarding impact.

### 2026-12-19 installed C1 RPC checks (#1667)

- Scope and delta. The [lab driver](../../experiments/ucode-rpcd/c1/smoke.py)
  accepts the private 1-r6 pair without staging replacement sources.
  The fixture is read-only and networkless. The existing overlay and
  submitted profiles keep their own pins. No feed, ACL, shipping code,
  workflow or signing change.
- Host. The ACL harness assembles all three guest scripts, checks profile
  separation and runs syntax and ShellCheck gates. The rpcd security
  suite passed. Stubbed login tests cover missing registration, recovery,
  five failed attempts and separation of diagnostics from the session ID.
  Manual staging rejected a changed APK and the old pair.
  The [index and package checks](../evidence/issue-1667/installed.md#host-checks)
  cover the disposable key only.
- Lab. See the [outcomes and initial KVM failure](../evidence/issue-1667/installed.md#functional-observations).
  Five methods use child traces. Status runs in process and has a reply
  assertion. Separate read, log and write grants remain enforced on the
  tested paths. The [session wait](../evidence/issue-1667/installed.md#bounded-login-check)
  permits an absent fwlive object. Diagnostics print no request bodies,
  session IDs or credentials.
- Next. Keep the unexplained guard-phase exit open under #1667. Defer a
  full audit because this delta only changes offline verification.

### 2026-12-19 installed C1 service recovery (#1667)

- `host` — The ACL harness checks that the service probes appear only
  in the requested installed profile. Removing the probes reproduces
  the original installed script. The assembled scripts passed syntax
  and ShellCheck checks. The rpcd security suite passed.
- `manual` — Reviewed the read-only fixture and networkless guest guards,
  fixed nft arguments, PID and executable selection, process start times
  and exit cleanup. The probe uses fixed requests over loopback HTTP.
  It prints no credentials, session IDs or reply bodies. The ACL, shipped
  helpers and package pins are unchanged.
- `lab` — On the [installed 1-r6 pair](../evidence/issue-1667/installed.md#service-recovery),
  x86 and ARM64 rejected partial nft data and recovered loopback PTR.
  Delayed logd triggered load shedding. A failed read preserved adaptive
  state. Healthy reads restored PTR and raised the cap. Both pools
  released their original slots without restarting rpcd.
- Next, retain the earlier restart exception. The full audit remains
  deferred because this delta only adds disposable guest tests and evidence.

### 2026-12-19 C1 discovery during incomplete installation (#1667)

- Scope. The private C1 launcher returns a literal empty method object on
  refused discovery. The guard and ABI checks, exit 125, normal dispatch,
  status limit and ACL are unchanged. Calls still produce no output on
  refusal. No new method, shell input, log permission or fallback.
- Host. The ACL harness compares the exact list bytes and silent Rules
  refusal with the guard absent, the ABI marker absent or the marker a
  symlink. Guest assembly keeps the pinned 1-r6 behavior separate. The
  rpcd security suite and shipped shell checks passed.
- Lab. In a disposable x86 guest the archived launcher could leave rpcd
  waiting for a signature after the launcher exited. The session object was
  visible while local and HTTP logins timed out. With the source launcher
  mounted over the installed entry, 128 restarts per missing component
  kept fwlive absent and 16 per repair restored it. Both login paths worked
  after session registration in all 288 cases.
- Lab. Four further removal and repair cycles per component on each of
  x86 and ARM64 checked cached RPC failure, absent registration and repaired
  nft Rules. The overlay changed only the launcher in the installed pair.
  Guest driver SHA-256 was
  `4e959e2b787cbdec5cf32135c91bde63cd2327da43d6653017b3d21a67712a37`.
- Next. Verify the rebuilt pair without an overlay before qualification.
  A silent failure later in the exec chain remains outside these checks.
  Defer the full pass to the release gate. This change addresses the two
  launcher preconditions without changing the authorization boundary.

### 2026-12-19 C1 kernel selection (#1691)

- Source. Both readers require `unshare(CLONE_NEWPID)` before forking.
  The native cut adds `@KERNEL_PID_NS` to the library. The public feed,
  installed executables, grant checks and process lifetimes are unchanged.
- Host. The export test checks both dependency lines. With a two-package
  metadata fixture, OpenWrt v25.12.5 `scripts/package-metadata.pl config`
  emitted `depends on KERNEL_PID_NS` for the app and the library. Linking
  the reader with `--wrap=unshare` to return EINVAL for CLONE_NEWPID
  yielded exit 125 and empty stdout with both sets of reader limits.
- Limit. The menu constraint does not travel in APK dependencies.
  A prebuilt package on a kernel without PID namespaces or permission
  to create them cannot serve Rules or reverse DNS. The host check
  simulated refusal. It did not boot such a kernel.

### 2026-12-19 private C1 source export (#1666)

- `host` — `tests/fwlive-upstream-cut.test.sh` compares selected source
  bytes, ACL and private modes after the simulated LuCI preparation.
  The fixture preserves a dispatcher formatting change, rejects a tracker
  reference and a C1 symlink, checks the private library version floor
  and excludes stock readers. The app-only cut retains its shell checks.
- `manual` — Built the private pair in isolated x86-64 and ARM64 SDKs
  from the C1 files at `ab94f82e`. The extracted launcher, dispatcher,
  policy, admission, WAN adapter, load helper, WAN modules and ACL matched
  their sources. Verified private modes and the `1-r6` dependency.
  Repeat the byte and mode checks on the combined release candidate
  under #1667. These builds do not qualify runtime behavior or upgrades.

### 2026-12-14 installed RPC smoke (#1623)

- `lab` — [Four disposable OpenWrt 25.12.5 boots](../evidence/issue-1623-installed-rpc.md)
  checked published v0.1.63 with and without runtime 1-r5 on x86 and ARM64.
  A stock-role subset of the ACL smoke covered the separate System Log
  grant, all-method denials for two roles and both read-only write denials.
  Guest-only mounts recorded native and standalone shell worker labels.
  Poll returned the injected event. Both WAN methods exercised staged
  refusal and changed operations in fresh offline overlays.
- `host` — The ACL harness checks the guest control wiring and manifest
  pins, then tests fixed labels and forwarding with a stand-in interpreter.
  `manual` — Reviewed the guest guards, private staging and teardown.
  A changed base index failed the fixture check before QEMU launched.
  No shipped ACL, rpcd, package or publishing changes. Full audit deferred
  for this lab-only delta. Crash recovery and hardware remain outside it.

### 2026-12-18 poll runtime diagnostics (#1663)

- `manual` — Only exact runtime error codes select the two translated
  repair messages. The status line uses `textContent`. Neither message
  interpolates RPC values. Dispatch, grants and feed fallback are unchanged.
- `host` — The poll-error test checks a markup-shaped unknown code, retained
  rows on both runtime failures and recovery after a successful poll. The
  fetch-budget and layer2 tests exercise rejected rules calls and resolver
  backoff. The LuCI E() harness covers the existing renderer separately.
- Next: exercise these responses on an installed upstream pair. Full audit
  deferred because this UI change exposed no broader issue or release gate.

### Installed read fallback checks (#1663)

- Host. The [guest assembly tests](../../tests/qemu-acl-session-harness.test.sh)
  verify separate public and C1 probes within the worker trace and reject
  mixed profiles. Both generated scripts passed shell syntax and ShellCheck
  0.11.0. All six pre-existing guest variants matched their previous bytes.
  The archived v0.1.67 app passed its package payload check. The rpcd
  security suite and BusyBox self-test with 25.12 jshn passed.
- Manual. On each architecture the public and rebuilt profiles rejected
  each other's app before creating the fixture disk. The public run reuses
  the migration pins and published key digest. The [two probes](ucode-rpc-validation.md#installed-fallback-comparison)
  use fixed paths and labels inside disposable networkless guests.
  The worker trace omits credentials, arguments and reply bodies. Removal
  follows the restored-file hash check. The shipped launcher, helpers and
  ACL are unchanged.
- Lab. Networkless x86-64 KVM and ARM64 TCG guests traced standalone
  shell reads and healthy native workers on public v0.1.67. With the
  optional runtime, a changed fingerprint selected guarded shell Poll.
  Removing the resolver selected guarded shell PTR. Both returned the
  expected data and selected native workers again after repair. C1
  rejected both unequal valid fingerprints and equal malformed ones.
  The app-only session still got `poll_access_denied`. The reader with
  both grants got `poll_runtime_mismatch` and no rows. Rules and PTR
  still worked, and repair restored native Poll.
- The C1 lab used the optimized private APKs from `02cd571`. A private
  runner copy selected their manifests in place of the archived
  `--rebuilt` pins. The signed index SHA-256 was
  `51ca7f561e9087dc26e61f8a18b5296baf20566bf9fd7e22ca534e3d6889127e`.
  On both targets the generated guest SHA-256 was
  `c2675b8c3d0979cbefedc525d2c454bd01dcc3005a940a08fec79fb9b550da9c`
  for public and
  `bfca76cd03e881db9784e913d16b234cdc08e670bc811eb6ad32f1cc74e21ee5`
  for C1.
- Next. Keep package transition checks separate. Defer the full audit
  because this lab-only change raised no broader finding.

### 2026-12-19 WAN status helper separation (#1701)

- `manual` — Traced the shell entry, both prepared feed companions, native
  dispatcher, removal hook and development sync. Only shell status and
  self-test source the new module, using the existing libexec directory and
  a constant filename. No RPC parameter selects a path. C1 excludes that
  module. The recovery entry still sources the common helper alone. ACLs,
  transaction code, locks, reload and rollback are unchanged.
- `host` — Both export layouts check the module boundary. A missing IPv6
  logger initially caused strict mode to exit after removing the cache flag.
  The explicit successful return and regression test preserve both blocker
  fields. Real-UCI tests under dash and BusyBox exercise logger limits,
  staged edits and the no-replay boundary. Over-limit Enable still needs
  shell capture. See the [measurements](../evidence/issue-1701/README.md).
- `lab` — Disposable OpenWrt 25.12.5 guests exercised installed native
  transitions on x86-64 and ARM64. Standalone x86-64 tested the optional
  runtime present and absent, both companions and shell fallback. These
  checks use private packages. Physical routers remain untested.

No new authorization or recovery issue was identified in this scoped review.
Next, require separate review before changing any locked operation or
removal fallback. Those paths remain shared and were outside this prototype.

### 2026-12-19 WAN removal with real UCI (#1664)

The `native-host` PR job builds pinned host tools and runs this fixture
through `native_status` in `scripts/lib/native-contracts.sh`. The general
host runner also runs that lane when `FWLIVE_NATIVE_UCI` is set.

`tests/fwlive-wan-native-prerm.test.sh` runs the extracted package
hook, staged adapter and native worker with real libuci and the UCI CLI
under dash and BusyBox ash. The APK version-shaped removal path commits
mask 2 before a forced reload failure. The hook succeeds and logs the
failure. The trace shows a single native restore and zero shell UCI calls.
The v2 marker and reload intent survive until an explicitly invoked retry
reloads the committed mask.
The shell helper restores a bound v2
marker when either the adapter or worker is missing. Upgrade guards preserve
the active state. Staged edits, a committed operator mask and legacy markers
survive removal attempts, including when both marker versions coexist.

- `manual` — Reviewed the private fixture paths, the ambient delta check,
  the fixed worker arguments and reload substitution. Both shells detected
  a test mutation that replayed a failed native restore. The delta is confined
  to host evidence and documentation, so the full audit remains deferred.
  Next, qualify package-manager transitions and actual firewall reloads on
  the proposed C1 pair. The tests exercise hook arguments and simulated
  reload outcomes with the shell recovery helper present.

### 2026-12-19 WAN transitions with installed C1 APKs (#1664)

- `manual` — Reviewed the [disposable test](../evidence/issue-1664/wan-transitions.md),
  board and mount guards, private staging, network isolation and fixed APK
  and UCI arguments. The two private package trees have identical WAN code.
  No changes to production hooks, fallbacks, grants, commands or state paths.
- `host` — Both private indexes matched all four APK records and failed
  verification with no keys. Each target refused a changed image, key,
  index, app, library or resolver before fixture creation. The existing
  dash and BusyBox tests still distinguish a refused check from a possibly
  committed failure. Both incomplete installations restored a bound v2
  baseline through the shell, including the outer missing-adapter branch.
  A failed native transaction did not trigger a second writer.
- `lab` — On networkless 25.12.5 x86 and ARM64 guests, six replacements
  each preserved the active state, including three with a pending edit.
  All seven removals per guest completed. Each refusal preserved the
  operator choice and v2 marker. The forced reload failure left the
  restored mask committed and the live rule active. The guest counted
  one reload attempt and verified that a fresh removal retried the reload
  and retired the marker and intent.
- Next, repeat for changes to the WAN implementation or package hooks.
  The local root calls here exercise the lifecycle. Session authorization
  has separate HTTP coverage. Defer the full pass because this test-only
  change introduced no broader finding or production change.

### 2026-12-13 merged-PR delta at `f8c6890` (#1491–#1532)

| Surface | Proof class | Result and limit |
|---|---|---|
| Shipped rpcd status and ACL | `host` + `manual`; prior `lab` remains dated 2026-12-11 | Traced `logging_status` dispatch to the direct ucode worker, its 32 MiB address-space ceiling, 256 KiB effective UCI preflight, metadata recheck and 64 KiB reply cap. The 23.05/24.10 preparation still selects the shell path. The ACL retains separate read/write scopes and no `ubus log.read`. The four package-input boundary tests and rpcd security suite passed on this head. The native UCI parity suite was not rerun locally because this host has no native `uci`; #1499 records installed 25.12 and legacy-package checks. The stamp is best effort against same-size in-place edits, and rpcd's deadline does not bound every filesystem wait. |
| Shipped WAN Enable/Disable and uninstall marker | `host` + `manual`; earlier `lab` evidence remains scoped to its original head | Reviewed #1527/#1532 pre-lock capture, original selection/canonical ID checks, post-lock rechecks, and the pinned write ID at commit. The zone-baseline suite and ShellCheck passed on this head. No caller-controlled value was added to a command string, no new temporary path was introduced, and read/write method ownership is unchanged. The native libuci and installed race lanes were not rerun locally; the accepted privileged-writer race and indistinguishable same-value edits remain limits. |
| Ucode rules, poll, DNS, classifier and worker-lifetime experiments | `manual` + selective `host`; prior `lab` rows below retain their dates | Traced fixed command strings, same-session dual poll grants, request/log/reply byte caps, validated numeric address inputs, and worker-slot release. The RPC contract, slot-accounting, bounded poll contract and resolve host tests passed. The optional native `resolv` stdin case skipped because that module is absent on this host. The experiment files are not shipped or registered under the `fwlive` ACL. The existing rules-process cleanup, trusted ingress, installed legacy grants and platform resource limits remain activation gates, not claims of deployed protection. |
| Test and tooling changes (#1493, #1506) | `host` + `manual` | The QEMU argument fixture places stub `pgrep`/`pkill` ahead of the host tools; its lifecycle test passed. The standalone logging suite has a two-minute outer timeout and the runner avoids a duplicate run. Neither change adds a router or release trust boundary. |
| LuCI text rendering and release workflow spot checks | `host` + `manual` | No files in either surface changed in this PR range. The LuCI-accurate `E()` harness passed. A source sink scan found only empty-string `innerHTML` clears; no nonempty HTML assignment. The workflow remains SHA pinned and uses environment variables for event input. These spot checks do not renew the earlier full-pass proof dates. |

**Non-findings:** no new HTML sink, `ubus log.read` grant, unquoted log-to-command
path, or secret-mount path was found in the merged delta. The existing
root-managed UCI and privileged-writer limits are unchanged. **Next:** full
surface re-pass remains deferred under the skill gate: no cross-surface class
finding emerged, and the shipped root paths already have host plus earlier
guest evidence. At the next `v*` tag, recheck release pins and full usign;
before packaging experimental RPC methods, prove the documented installed
authorization, byte, deadline and process-tree boundaries.

### 2026-12-19 C1 read cancellation and WAN completion (#1662–#1664)

- `lab` — The [lifetime probes](ucode-rpc-validation.md#c1-worker-lifetime)
  run inside the pinned C1 overlay. The read probes identify the rpcd
  parent, dispatcher, direct worker and peer namespace by procfs. They
  compare process start times and slot device and inode numbers. Blocked
  HTTP calls cannot count as successful replies. In the write probe the
  committed mask, marker and intent survive rpcd stop. The held worker
  finishes one reload before a fresh Disable restores the firewall.
- `host` — PR CI runs `tests/fwlive-rpcd-security.test.js` against the
  shipped RPC implementation and `tests/fwlive-wan-recovery.test.sh`
  under Dash and BusyBox ash. The latter distinguishes pre-transaction
  refusal from failure after a possible commit and checks for replay.
- `manual` — Checked the assembled guest's shell syntax, ShellCheck
  results and observer compilation locally. Rejected contradictory
  error and result fields in the interrupted-response check. The
  host-only PR job does not boot QEMU. The host-runnable subset for
  #1667 is fixture generation, shell syntax, observer compilation and
  synthetic reply checks. Process and lock observations still require
  the isolated guests in the #1667 qualification run.
  Reviewed fixed mount targets, private request files, scoped
  guest process signals and the separation between read cancellation and
  the write adapter. No package or ACL change. Full pass deferred for
  this isolated test delta. The substituted peers prove reader teardown,
  not slow DNS or nft behavior. The packaged build and broader #1664
  recovery matrix still need qualification.

### 2026-12-18 isolated executable lab (#1662, #1663)

The [C1 lab](../../experiments/ucode-rpcd/c1/README.md) changes only an
offline guest overlay. The launcher execs the installed guard. The dispatcher
binds both poll grants to one session, bounds input, validates the fingerprint
and holds a private slot through the owner call. Peer commands are constants.
Only the two write methods select the WAN adapter. No ACL or package change.

Host checks cover schema, invalid input, grant ordering and marker rejection.
The guest checks both missing readers, missing poll workers, marker failure, separate
grants, all six replies and WAN restoration. The harness verifies pinned inputs
before staging and reuses the no-network boot. The overlay is test code outside
the signed packages. Cancellation, descriptor inheritance and resource limits
remain review gates before rollout.

**2026-12-19 host follow-up.** The original oversized fixture produced only
three bytes and passed with the size guard removed. With valid JSON and
mocked grants, `authorizePoll` accepted 131,072 bytes, connected once and
checked both grants. It rejected 131,073 bytes before connecting. The revised
test failed in separate copies that removed the guard, rejected the exact
limit or connected before rejecting overflow. This test-only change leaves
the dispatcher, ACL and WAN recovery unchanged. Full audit deferred because
the gap was confined to the fixture. Next, check transport limits separately.

### 2026-12-19 archived package switches (#1665)

The [migration lab](upstream-openwrt.md#replaying-the-1-r5-switch) runs the
installed hooks on disposable 25.12.5 overlays with `-nic none` and a read-only
fixture. Only pinned public verification keys enter the guest. No signing,
release, ACL, exporter or shipped code changed.

- `manual` — The runner rejected the #1662 pair in either feed position and
  a modified public APK before boot. The guest script refused a host launch.
  Reviewed fixed commands, quoting, read-only fixture checks, private
  temporary directories and loopback requests. ShellCheck and the existing
  rpcd security tests passed. The runner records the actual emulator command
  and input hashes.
- `lab` — On x86-64 and ARM64, the private index failed verification without
  the lab key. The public v0.1.67 → private #1665 → public sequence used
  separate signed indexes. Both co-install directions failed simulation on
  the declared conflict. App-only selection, file owners, private modes,
  plugin inventory, one visible object after restart and all six HTTP methods
  passed. Explicitly retaining the companion kept it available through app
  removal. Each pre-deinstall restored the firewall hash and WAN mask, cleared
  the marker and removed the applied nft logging rule. Removing the companion
  then restored the original package inventory and APK world, with no stale
  helpers or registration after restart.

Full audit deferred because this lab delta exposed no broader issue or
release gate. Next, repeat on the new dispatcher package. This proof covers
only the archived 1-r5 companions and orderly removal without concurrent
requests. It does not establish recovery after an interrupted transaction.

### 2026-12-02 scoped review at [`8f997ae8be`](https://github.com/lucas-albers-lz4/fwlive/tree/8f997ae8bef4685ea9ff8e5a350b04e2a4d3e1e7)

| Surface | Evidence | Result |
|---|---|---|
| LuCI text rendering | Host harness and manual source trace | The LuCI-accurate `E()` harness passed. The traced log, filter, hostname, rule label, and summary paths use text children or `textContent`; direct `innerHTML` assignments clear containers. This is scoped evidence for the exercised paths. |
| rpcd poll authorization and ACL | Host suite and manual source trace | The read and write grants remain separate. The ACL contains no `ubus log.read` grant. The production authorization program requires both affirmative replies before forwarding sanitized poll arguments. The host test exercises ucode exit-status mapping and checks that failure makes no log read. Prior installed uhttpd and direct ubus evidence remains scoped to [PR #1388](https://github.com/lucas-albers-lz4/fwlive/pull/1388) and [PR #1396](https://github.com/lucas-albers-lz4/fwlive/pull/1396). |
| Shipped helper and uninstall lifecycle | Host ShellCheck and logging suite plus one-off host fixture | The uninstall baseline stores only a value. In a two-zone fixture, selecting a different WAN zone before restore caused the shipped helper to apply the old value to that new zone. The fixture stubbed zone discovery, commit, lock, and reload. The existing tests still pass and cover restoration to the same zone. |
| Release signing and deployment | Host tests and one-off host fixture | Workflow pin, tag validation, key-mode, SDK digest, partial-index failure, and deployment guard tests passed. With no repository digest, the image-ID fallback left a mutable tag selected while `feed_publish_apply_sdk_pin` returned success. Key validation and both signing paths use this helper or its underlying pin call; all three mounts use `--network none`. No real keys or live deployment were used. |

**Next.** [#1398](https://github.com/lucas-albers-lz4/fwlive/issues/1398)
tracks the SDK pin regression, and
[#1402](https://github.com/lucas-albers-lz4/fwlive/issues/1402) tracks the
two-zone uninstall regression.
The signing review covered all three secret-mount callers after the pinning gap
was found. A full repository security re-pass was deferred. The remaining
installed lifecycle, live signing, and release-tag pin checks retain their
existing proof boundaries. The closed dispositions for #1096 and #1068 below
were checked against the tracker.


> **#1134 lab controls (host/lab):** bounded selector validation, quoted nft
> input, owned cleanup, and reversible console threshold are covered by the
> dated delta above, `tests/qemu-highrate-controls.test.py`, and
> `lab/forwarding-slo/2026-10-02-highrate-controls/`. Post-filing review is pending.

> **2026-10-14 #1286/#1287 lab ping-helper delta:** `fwlive-nft-ping-log.sh`
> remove matches the installed `log prefix "fwlive-ping "` /
> `"fwlive-ping6 "` strings (trailing space included).
> `fwlive-iptables-ping-log.sh` inserts LOG at INPUT position 1 and ACCEPT
> at 2 so LOG stays ahead of the terminating ACCEPT. Host proof:
> `tests/fwlive-ping-log-helpers.test.sh` drives the production add/remove
> guest bodies through stubbed `nft`/`iptables` (add-shaped listing, unrelated
> handle control, resulting INPUT order). Skill step 4: quoted prefixes, no
> `eval`, no log content in a command string. Proof class `host`. Lab-only
> helpers; no ACL, DOM sink, or shipped rpcd change. Full re-pass deferred.

> **#1066 logging lock delta:** existing non-regular lock paths are rejected before
> the first append; absent locks are still created and type/symlink checks precede
> fd 9 acquisition. `tests/fwlive-logging-lock.test.sh` exercises missing/regular
> locks and bounded FIFO/directory/symlink refusal with dash and BusyBox (`host`).
> No ACL, UCI, or rollback contract changes; no new installed-guest proof is claimed.
> Full surface re-audit deferred: this is a local lock-type guard in the existing
> protected directory; privileged replacement races remain outside this guarantee.

> **#1060/#1067 classifier delta:** trusted rules are validated at core/LuCI module
> initialization and build gates, not for each attacker-influenced log line.
> KV names are restricted to identifier tokens before regex/awk interpolation.
> Host tests check malformed module-load failure, short-circuit branches, invalid
> quote/backslash/control names, source/mirror parity and generated awk syntax.
> No DOM sink, ACL or command-string boundary changed. Full surface re-audit
> deferred: this is a bounded classifier delta, not a new trust boundary.

> **2026-10-14 #1280/#1283/#1284/#1251 generated-classifier delta:** Action
> detection and TCP flag parsing skip KEY=value spans, so `IN=br-drop` /
> `IN=br-accept` / `IN=br-ACK` are metadata, not verdicts or flags. nf_log
> `OPT (...)` trailers no longer drop a valid SYN run. #1251 glue remains
> first-KEY-only (no uppercase-character guard). Core, LuCI mirror, and
> `gen-shell-classifier.js` stay aligned; generated
> `fwlive-is-firewall-event.sh` / `.awk` come from `./scripts/gen-all.sh`.
> Host proof: parser sync/filter goldens plus shell-filter summary of
> `IN=br-drop`. The generated strip uses the same word boundary as the JS
> span, so `tagX=DROP` still counts as DROP. Logs remain stdin data; no
> command-string sink. Proof class `host`. Full surface re-pass deferred.

### 2026-10-01: startup polling delta (#1073)

Capture the bootstrap poll promise during registration rather than after metadata
RPCs settle. Host view tests cover fast, pending and rejected polls, explicit
refresh, scheduled polling, visibility and disposal. This changes startup
scheduling only; RPC arguments, ACLs, untrusted text sinks and later request
semantics retain their existing boundaries. No guest timing proof or full
surface audit is claimed; those remain deferred to review and installed smoke.

### 2026-10-01: TLC downloader delta (#1087)

The host-only TLC launcher preflights Java before downloading and bounds each
curl connection/transfer; retries retain separate per-transfer limits. SHA-256
verification precedes execution. PATH fixtures cover missing Java, failed
transfers and cached jars with stubbed Java; no new TLC/model result is claimed.
No router surface changes. Full host/toolchain audit remains deferred.

### 2026-10-01: feed staging path delta (#1090)

Physical paths now use one leading separator, including root-parent joins and
protected home/repository/runner comparisons. Read-only host guard fixtures
cover depth-one protected home, `/`, repeated separators, symlinks and absent
allowed targets without clearing protected paths or changing HOME. The clear
allowlist is unchanged. This scoped audit does not claim race-free deletion
against privileged path replacement; full publication/host review is deferred.

### 2026-10-01: lab image mount ownership (#1095)

The host image helper uses a private mountpoint, records successful mount
acquisition, and verifies its source before unmounting. Failed or unverifiable
unmounts retain the loop device instead of detaching under a possibly live
mount. PATH fixtures cover acquisition failures, source replacement and
concurrent private mounts; no real mount or installed-guest result is claimed.
Private paths reduce accidental overlap; privileged replacement races remain
outside this scoped guarantee. Router configuration changes are still lab-only.

### 2026-10-01: corrupted lab pidfile delta (#1084, #1089)

Invalid pidfiles now return the unverifiable status rather than claiming no
live target. Explicit force-stop reaches the existing pattern backstop;
non-force does not kill untracked processes. Start reports invalid-handle
removal. Host fixtures use exact disposable argv0 patterns, verify actual
exit and unrelated-process survival, and retain mismatched/unreadable PID
safeguards. No real QEMU guest result or full host/process audit is claimed.

### 2026-10-01: artifact reinstall delta (#1097, #1079)

The lab installer keeps maintainer-script helpers through package-manager
reinstall, then checks installed entry points and RPC registration. IPK status,
version and file hashes derive from the supplied artifact; no source sync is
used. APK membership and entry points are checked separately, without claiming
IPK-equivalent hash/transition proof. Local packaging inputs also pin GNU
timeout absence. Host fixtures distinguish setup and verification failures;
installed guest evidence is recorded in the PR. This is a scoped host/lifecycle
review; full package-manager and privileged-path race review remains deferred.

### 2026-10-01: budget fixture argv delta (#1062)

The guest profiling shim matches `ubus -t 5 call log read`, serves the pinned
fixture, and rejects other argv rather than accidentally reading real logd.
Its poll result must contain 2000 received messages and no error. The host test
executes the extracted shipped shim against independent bytes; installed
profiling evidence is recorded in the PR. No runtime execution deadline or
router ACL change; full profiling/security review remains deferred.

### 2026-10-01: native flock denial smoke (#1098)

The lab smoke accepts denied-open status 66 only with verified util-linux
provider output and retains the separate BusyBox status-1 path. Root lock
setup, provider availability, unexpected success and timeout remain fail
closed. Host fixtures distinguish supported/unsupported providers; native
installed-provider evidence is recorded in the PR. No logging-helper/ACL
change. This scoped smoke review is not a full security audit.

| Surface | Last reviewed | Depth | Notes |
|---------|---------------|-------|-------|
| Private WAN admission (#1716, #1721) | 2026-12-21 | Scoped manual, host and offline guest | [Owner limits](../../experiments/wan-contract/owner-readiness.md). Rejected duplicate actions preserve state. Independent recovery remains outside admission. |
| Experimental WAN reload owner (#1716) | 2026-12-21 | Scoped manual, host and private guest | [Timeouts and recovery](../../experiments/wan-contract/reload-ownership.md). No ACL or installed feed changes. |
| Standalone WAN recovery experiment (#1716) | 2026-12-21 | Scoped manual, host and private guest | [Study](../../experiments/wan-contract/recovery-study.md). The private helper preserves revision updates, identity checks and staged changes. No shell toggle fallback, ACL change or release path. Guest timings cannot establish a safe production input limit. |
| C1 dispatcher name (#1704) | 2026-12-20 | Scoped manual and host | Each recipe selects one fixed companion at compile time. The C1 launcher checks the executable ucode file. If exec then fails, discovery returns an empty object and calls fail silently. The export fixture checks guard paths, executable modes and the library floor. The historical overlay alias stays outside both packages. ACLs, parent verification and worker lifetime are unchanged. Next, verify installed discovery and calls in disposable guests. Full audit deferred because the change adds no trust boundary. |
| Fixed peer readers (#1703) | 2026-12-20 | Scoped manual and host | Both build recipes require fixed PEER_PATH values. Neither worker takes nft arguments. Only rules.uc invokes nft. The native cut test compiles both binaries, checks target separation and rejects extra arguments. No change to ACLs, namespace isolation, deadlines or byte caps. Next, check both workers in installed guests. Full audit deferred because this delta changes no input or privilege boundary. |
| QEMU module sync (#1707) | 2026-12-20 | Scoped host | Development sync sends only a validated hexadecimal digest in the command. A private temporary file in the target directory must match it before chmod and rename. The SSH fixture truncates a transfer, checks preservation and cleanup, then verifies a successful replacement. Artifact-only installation and the package hooks are unchanged. No new trust boundary. Other development overlay files still sync separately. |
| WAN selection and identity (#1701) | 2026-12-20 | Scoped manual and host | [Read-path comparison](../evidence/issue-1701/README.md#selection-and-identity-follow-up) covers both shell readers, omitted bindings, duplicate names and ordinal handling. Raw identity, two-read coherence, staging checks, locks and recovery ownership remain intact. The predicates have no external calls or assignments. No new privilege boundary. Full audit deferred. Repeat installed recovery before promotion. |
| Private v2 recovery and APK evaluation (#1708) | 2026-12-20 | Scoped source, UCI, private SDK builds and QEMU checks | [Package evidence](../../experiments/wan-contract/package-evaluation.md) covers missing workers, masked edits, conflicting records, upgrade, reboot, removal and staged failed reloads on x86-64 and ARM64. Original guard, ACLs, library and removal hooks retained. Private test indexes only. No production promotion. |
| Failed reload with staged edits (#1708) | 2026-12-20 | Private dispatcher and host lifecycle tests | [Race checks](../../experiments/wan-contract/owner-routing.md#failed-reload-during-a-staged-edit) cover both native routes and actions. Existing lock, generation and marker ownership are unchanged. Only a failed reload can carry an explicit null change through the compatibility validator. Operator staging blocks compensation and explicit retry. No ACL or installed package change. |
| Lost WAN transaction results (#1708) | 2026-12-20 | Scoped source and shell review, isolated UCI and LuCI tests | [Dispatcher fixtures](../../experiments/wan-contract/dispatcher/test-dispatch.py) discard committed results on direct and compatibility routes. No writer retry, new command input or ACL grant. The compatibility response uses the existing JSON-encoded zone. Only a private copy of LuCI receives the warning patch. Follow-up on both 25.12.5 architectures confirmed null over rpcd/HTTP and matching live fw4 state. The compatibility validator passes worker data on stdin to fixed ucode, checks the expected zone and canonical reply and never replays a write. [Chromium checks](../../experiments/wan-contract/owner-routing.md#lost-reply-guest-and-browser-checks) cover both widths on x86-64, including a blocked refresh. Full audit remains pending before promotion. |
| Independent v3 recovery (#1708) | 2026-12-20 | Scoped host UCI, source review and execution trace | [Private restore tests](../../experiments/wan-contract/test-typed-marker.sh) move the worker directory aside. A read-only ucode check revalidates the typed binding while the original shell owns mutation. The marker supplies no selector or command. A list-valued log, nonempty observer delta at marker reads and absent validator block recovery. Replacements during simulated reload retain evidence. The system interpreter and modules are still required. No installed change or new grants. Full pass deferred for the isolated fixture. Next, verify installed recovery before considering a writer change. |
| Dual WAN baseline reader (#1708) | 2026-12-20 | Scoped private host UCI and source review | [Reader transition tests](../../experiments/wan-contract/test-typed-marker.sh) exercise fresh processes and stub reloads. Pinning the format in memory alone did not survive retry. The dual reader detects format swaps while its own intent survives. Earlier experimental untagged v3 intents paired with v2 replacements remain indistinguishable from v2 retries. Existing v2 recovery works in both directions. Shell alone preserves v3 and cannot restore it. No installed paths, RPC inputs or grants changed. Full pass deferred for the fixture. Next, qualify missing-worker recovery and reboot before a format change. |
| Typed WAN baseline (#1708) | 2026-12-20 | Scoped private host UCI and source review | [Fresh workers](../../experiments/wan-contract/test-typed-marker.sh) compare typed binding bytes under the existing lock. Changed types, malformed evidence and conflicts preserve the checked state without reload. Escaped input fills the 16 KiB marker exactly. One additional byte blocks Enable before generation advances. Old restore refuses the experimental format, while explicit shell Disable can clear bit zero and retain the marker. Private paths and stub reloads only. No installed changes, new RPC inputs or grants. Full pass deferred for this isolated test. Next, qualify reader compatibility before proposing a writer. |
| WAN readiness prototype (#1701) | 2026-12-20 | Scoped manual and host | The IPv6 probe retains the same quoted inventory path and fixed grep expression. The layout comparison uses a private temporary directory, a pinned release helper and synthetic UCI data. It checks for residual state after each read. No change to RPC, ACL, writer or restore boundaries. Full audit deferred. Next, repeat installed checks before promoting this experiment. |
| WAN status separation (#1701) | 2026-12-19 | Scoped host and lab | [Feed-only module, readiness boundaries and installed recovery](#2026-12-19-wan-status-helper-separation-1701). |
| Disposable Poll harness (#1667) | 2026-12-19 | Scoped host and lab | The driver creates its FIFO in the private mktemp directory under umask 077. Quoted paths, exclusive lane markers and a fixed one-byte token keep log and session data out of the command and wakeup paths. Host checks cover cancellation, duplicate markers and timeout. Stock x86 guests exercised the release path. The submitted package versions remain bound to both architecture manifests. Next time, revisit if the harness accepts external paths or inputs. Full review deferred because this change is confined to test tooling. |
| C1 qualification (#1667, #1688) | 2026-12-19 | Scoped host and lab | [Installed controls and comparator](#c1-private-qualification-update-1667-1688) retain overages for review. |
| Optional and required runtime behavior (#1663) | 2026-12-19 | Scoped host, manual and lab | [Installed fallback checks](#installed-read-fallback-checks-1663) cover fixture separation, selection, refusals and repair. |
| C1 reader kernel selection (#1691) | 2026-12-19 | Scoped source and host | [Kconfig and refusal checks](#2026-12-19-c1-kernel-selection-1691). Full review deferred to the release gate. |
| Native Poll row encoding (#1687) | 2026-12-19 | Scoped source, host and lab | [Validation and encoding checks](#poll-row-validation-and-encoding-1687) cover both complete and sparse log rows. |
| C1 discovery loader (#1690) | 2026-12-19 | Scoped source, host and lab | [Loader failure and repair](#c1-discovery-failures-during-dispatcher-loading-1690) on the C1 overlay. |
| Shared adaptive poll cap | 2026-12-07 | Scoped source + host shell and rpcd fixtures | #1440 bounds record-time recovery by observed duration and the poll maximum. #1466 carries the planned cap from the rpcd helper into the record step. When the cap changed and the completion used a different size, non-hot feedback skips the state write. Unmatched hot feedback still sheds and cannot relax the recovery bound. Tests cover late warm and cool completions, late hot recovery, and current short requests. The protected state paths, numeric inputs, and atomic write policy remain the same. |
| Assurance evidence — successful slow poll and SDK index failure | 2026-10-21 | Scoped source + regression tests + local research fault probes | At `9fd99d6965`, successful-slow-poll and SDK-only filter-status faults exposed missing regression oracles, not current runtime or signing defects. #1365 and #1366 add permanent host assertions; the SDK test runs the production helper and captured shell payload through a Docker shim with temporary path mapping and dummy tools, not a real container or signatures. Full history, execution/fidelity limits, independent review and next checks are in the [behavior-assurance record](../evidence/behavior-assurance-2026-10-21/README.md). Installed load/signing proof is not claimed. |
| RPC poll orchestration — successful slow-sample induction | 2026-10-21 | Scoped host production-path test + controlled fault | `tests/fwlive-rpcd-security.test.js` runs the shipped poll/filter/classifier/adaptive code with BusyBox ash and matched jshn. It asserts persisted hot state, the next actual `ubus -t 5 call log read` cap, reply count/shed/truncation, and the expected healthy recovery sequence. A fault that drops successful samples at or above 800 ms fails on missing persisted state. Clock, ubus, and jsonfilter seams are controlled/stubbed; this is not installed logd, elapsed-time, or forwarding evidence. No ACL or production poll change; user sessions still do not receive `ubus log.read`. |
| Release pipeline — release assets and SDK secret mounts | 2026-12-02 | Scoped source + host tests + read-only API shape | #1398 rejects missing, malformed or wrong-repository pins before all three SDK secret mounts while preserving metadata fallback; #1399 rejects extra draft packages and compares the complete published package name/digest set after release publication and before feed deployment. Workflow helpers are selected from the immutable workflow revision. Host fixtures cover the three key paths, old-tag overlay, API failures, mismatches and publication branches. No live signing or deployment; full pass deferred. |
| Release pipeline — SDK output ownership | 2026-10-18 | Scoped source + host contract + failed release-run reproduction | #1320/#1321: Docker copy-out and later `cp -a` restore SDK ownership on output directories, so reproducibility cleanup could not unlink prior package artifacts. Workflow and copy-out reject symlinked output paths; the workflow and each copy-out assign only directory ownership to the runner. The current helper is overlaid only for reproducibility verification, then the release-tag helper is restored before feed staging. Package bytes/file modes and signing/feed inputs are unchanged. `tests/release-tag-validation.test.py` and `tests/sdk-matrix-copy-out.test.sh` cover the guards, overlay/restoration order, and ownership command. No publication succeeded in either failed run. |
| Release pipeline — i18n artifact version selection | 2026-10-18 | Scoped source + host tests + failed release-run reproduction | LuCI-generated translation package versions can differ from app `PKG_VERSION`; exactly one artifact per locale is now required while app selection remains version-bound. Current feed helper overlays the release tag only for feed staging and GitHub Release asset selection, then restores on all outcomes. `tests/feed-publish-find-artifact.test.sh`, `tests/feed-publish-release-assets.test.sh`, and `tests/release-tag-validation.test.py` cover selection and workflow ordering. The failed run stopped during feed staging before deployment or release asset upload; no feed or release content was published. |
| LuCI logd export (#1655) | 2026-12-17 | Scoped source and host tests | The cut removes the legacy reader and its authorization exception. Both same-session grants remain mandatory. The exported rpcd harness checks denial without a log read, ubus failure and normal counting. The native prepare hook must substitute the guarded collector exactly once. The host view tests exercise repeated polls, Pause and Clear with the exported buffer. No ACL, DOM sink, package signer or feed source changes. Full re-audit deferred because this export-only change introduced no new trust boundary. Next, exercise the built pair on disposable routers. |
| Release pipeline — upstream-cut first-cut locale drop | 2026-10-17 | Scoped source + host tests | #1313 drops every `po/<lang>/` directory except `po/templates` and counts the actual locale files removed (plus CSS). Verify fails closed if any other `po/*` entry remains. `tests/fwlive-upstream-cut.test.sh` covers a scratch-repo extra `po/fr` fixture; no installed-router or release run. Binary-feed locale publishing is unchanged. |
| Release pipeline — upstream-cut README fence boundary | 2026-10-11 | Scoped source + host tests | #1206 flags invalid backtick openers and checks following Path/Role rows. Properly closed fences skip their contents and later rows remain checked; unterminated or mismatched fences fail at EOF without parsing rows inside the open fence. Tilde info strings may contain backticks. `tests/fwlive-upstream-cut.test.sh` covers these boundaries; no installed-router or release run. |
| Release pipeline — upstream-cut CSS exemption boundary | 2026-10-11 | Scoped source + host tests | #1207 masks JS comments and string/template bodies before shape matching; regex source remains scanned and cannot supply the multiline carrier shape. Only the generated `styleText` declaration receives the hex-color exemption. `tests/fwlive-upstream-cut-gate-contract.test.sh` covers wrapped fake carriers, fake values, and accepted literals; no installed-router or release run. |
| Release pipeline — matrix artifact identity | 2026-10-11 | Scoped source + host test + 24.10.8 SDK/QEMU validation | Validation requires exactly one package in the requested target/version output and passes its exact path to install. `tests/validate-matrix-artifact.test.sh` covers exact-cell selection, propagation, and stale cleanup before compile. `validate-openwrt.sh --version 24.10 --qemu-target x86 --sdk-target armsr-armv8 --skip-baseline` built/selected the 24.10.8 SDK artifact, installed it into an OpenWrt 24.10.8 x86 guest, and passed smoke. Other SDK cells and QEMU architectures were not run. |
| QEMU validation — uninstall-smoke artifact identity | 2026-10-17 | Scoped source + host fixture | #1311 pins every reinstall to the caller artifact or one unambiguous architecture/version-cell artifact. A stale same-cell fixture is rejected, ambiguous discovery fails closed, and the test proves real `out/` artifacts remain unchanged. No live QEMU guest run. |
| Frontend rendering sinks (`E()` string children) | 2026-12-08 | Scoped delta (full source pass 2026-10-01) | #1129: action label is static translated text; filter values remain array children. Recording harness and mocked Chromium role/name keyboard smoke passed; no installed guest or assistive-technology proof. #1414: the legacy baseline diagnostic uses a static translated path through the existing logging text notice. Host view toggle fixture passed. Current rule-target delta adds only object lookups and uses the existing text-node rendering path; mocked Chromium smoke and source sink check found no new HTML sink. |
| Shell helpers — legacy WAN baseline diagnostic | 2026-12-03 | Scoped source + host tests | #1414: mutating Enable distinguishes the unbound legacy marker under the existing lock and refuses before UCI staging. Host zone-baseline fixture covers legacy alone, both markers, already-on Enable and generic mismatch. |
| Shell helpers and frontend — versioned baseline mismatch diagnostic | 2026-12-05 | Scoped delta + host proof | #1419: a valid v2 record and captured unique identity mismatch produce the distinct notice before UCI staging after a successful section listing confirms any failed optional reads are absent. Configured fields with failed reads, unsuccessful listings, unreadable records and ambiguous identity use the generic notice. Legacy and already-on paths retain their existing behavior. Static translated notices use the existing text-node sink. Host zone-baseline and view tests cover the outcomes; installed-router UI verification remains open. Full surface pass deferred for this diagnostic-only delta. |
| Untrusted-input trace (log fields, PTR, URL hash, UCI) | 2026-12-08 | Full source 2026-10-01 + scoped UCI target proof | Full source-to-sink trace across parser, view, chips, links, labels, caches and summaries. Host hostile-input checks passed; no new injection mechanism confirmed. The current UCI target path now gates folded fallback with bounded positive markers; host rules-map and view tests cover ambiguous names. Backend reply-size dependence remains an explicit limit. |
| WAN mutation experiment — installed UCI paths | 2026-12-14 | Scoped native host suites and disposable 128 MiB Q35 with private mount and nft namespaces | The adapter exercised the installed config, CLI delta and state paths with a confined writer savedir. The installed firewall init script applied the Enable and Restore rules. Shared CLI staging, a later operator mask, and a configured override each blocked Restore without changing the checked files or reloading. The stock config, delta and stateless nft rules matched on exit. Actual package RPC and uninstall dispatch remain outside this proof. |
| WAN mutation experiment — boot-scoped reload recovery | 2026-12-14 | Native host lifecycle and two boots of a networkless 96 MiB Q35 guest | A superseded intent cannot authorize discarding a private stage. After an exit between commit and reload, a clean boot applied the committed nft rule and reset the native runtime state while preserving the shell-compatible baseline. Restore preserved `002` and removed the rule. The guest restored the original config and stateless rules and powered down. Package downgrade and power loss remain separate gates. |
| WAN mutation experiment — installed package RPC and restore | 2026-12-14 | Pinned 25.12.5 SDK and disposable 128 MiB Q35 guest | A private APK used the shipped owner, stock grants and installed UCI paths. HTTP denied both write methods to a read-only login. Authorized toggles preserved a shared edit and changed the applied rules. APK downgrade retained the baseline, stock removal restored it, and native pre-deinstall restored a named WAN. The guest restored the pinned local app, config, ACL and nft state. Active package changes and public activation remain open. |
| Unbound WAN markers on the 25.12 feed (#1615) | 2026-12-14 | Scoped source and native UCI host fixtures | [Paired cases](../../experiments/wan-contract/test-legacy-markers.sh) compare replies, mask, generation, reload and retained files for shell and native toggles. A legacy file may be empty and have read bits from the historical umask. Type, owner, link count and write restrictions remain enforced. The worker retains both markers and checks their bytes and file identities alongside generation and the exact intent before compensation. No legacy data enters the persisted intent. Competing state blocks rollback or cleanup. Existing intent with legacy state defers before dispatch. No migration, ACL, override or removal change. Independent privileged edits remain non-atomic. Independent Astra reviews and signed OpenWrt 25.12.5 x86/64 and ARM64 guests verified native toggles and marker retention with shell capture prohibited. After restoring the stock helper, app removal retained both unbound markers and the off mask. The operator re-enable race is covered by the paired host fixture. Signed 23.05.5 and 24.10.8 IPKs passed delegated Poll, downgrade and uninstall restore. |
| WAN preflight with staged UCI edits (#1615) | 2026-12-14 | Scoped source and private native UCI fixtures | [Host cases](../../experiments/wan-contract/test-preflight.sh) compare both toggles against shell for effective zone selection, readiness, held lock and pending changes. A nonempty unparsed delta also blocks the native writer. Tests cover separate byte comparisons, a missing writer directory, invalid reload intent, marker preservation, changed selection and a mask-only edit cleared during lock contention. The transaction rechecks pending data and identity under the same lock before entering the existing write path. RPC input, grants, override and legacy fallback, reload and removal are unchanged. Independent UCI writes remain non-atomic. Signed x86/64 and ARM64 OpenWrt 25.12.5 guests exercised both installed WAN RPCs with shell capture prohibited. Staged requests returned the pending error and preserved the firewall base, staged delta, marker, reload intent and writer directory. |
| WAN preflight — 25.12 feed (#1615) | 2026-12-14 | Scoped source and native host fixtures | [Prepared package checks](../../experiments/wan-contract/test-preflight.sh) compare shell and native capture with private libuci paths and proc fixtures. They cover mixed named and anonymous zones, readiness ordering, a same-size edit and preservation of pending data. A stub worker checks that only an explicit pre-transaction refusal runs shell capture. The installed worker accepts one fixed action and uses the existing transaction and response mapper. No new RPC arguments, grants, reload command inputs or uninstall path. Independent UCI changes remain non-atomic. Signed 0.1.62-r4 APKs from the identical package tree passed installed WAN dispatch and reader denial on x86/64 and ARM64. Changed Enable and Disable applied the expected mask and nft rules. The x86/64 downgrade retained the bound baseline, and app removal restored the baseline after optional runtime removal. Signed 23.05.5 and 24.10.8 IPKs passed upgrade, delegated Poll, downgrade and uninstall restore. Independent Astra reviews and guest details are recorded in [#1619](https://github.com/lucas-albers-lz4/fwlive/pull/1619). |
| WAN mutation candidate — 25.12 feed recipe | 2026-12-14 | Stock and native host suites, regular r4 APK on networkless Q35 and ARM virt | The transaction fixtures link to the shipped modules. The RPC owner captures WAN selection and checks kernel logging readiness. The native writer revalidates the selected section under the shared lock and discards unfinished private state only after validating its type, owner, link count and mode. The regular guests verified HTTP grants, legacy fallback, stale-state recovery, real fw4 reload, downgrade and removal after completed operations. Host regressions cover a successful commit followed by a raced read-back. The writer reloads outside the lock, preserves the baseline, and reports the race or reload failure without rollback over another writer. The upstream cut retains the stock route. The active downgrade and removal evidence in #1611 uses a private APK. Active upgrade or restart, power loss during libuci writes and public deployment remain outside these tests. [Regular package evidence](../../experiments/wan-contract/current-apk-lab/README.md#check-the-regular-current-feed-recipe). |
| Rules and PTR candidate — 25.12 optional runtime | 2026-12-14 | Current package recipe and split-reader host and guest fixtures | The existing rpcd owner supervises both bounded peer readers. Rules use a five-second deadline and a 64 KiB reply cap. PTR uses a three-second deadline and a 16 KiB cap. The separate two-slot pool survives optional runtime replacement. Stock paths honor the active pool, and the stock resolver handles requests when the optional module is absent. Rules transport failure keeps the previous snapshot. The app ACL governs Rules and PTR. Poll requires its separate System Log grant. |
| Native PTR default — 25.12 runtime dependency | 2026-12-14 | Signed APK solver, pinned x86/64 and ARM64 SDK metadata, disposable 25.12.5 guests | #1615 adds the OpenWrt base resolver module as a dependency of the optional runtime. The signed staging test verifies dependency selection on both runtime architectures and the app-only install on an unsupported architecture. Feed smoke requires the module to load. The installed guest checks requested only the app and observed the authorized root-owned PTR reader and its ucode worker. An authenticated session without the app read grant produced no reader or DNS query. The ACL and worker bounds retain the previously reviewed paths. Published 23.05 and 24.10 IPKs passed payload and dependency checks. Full surface review deferred for the scoped package and smoke change. |
| Native Poll classification and summary | 2026-12-14 | Scoped source, deterministic host contracts and disposable 25.12.5 x86/64 guest | #1615 selects the native filter with a root-owned runtime capability after the existing same-session grants and slot admission. The fixed source and classifier each write to a separate private spool capped at 4 MiB. The classifier has a two-second deadline and receives the validated row limit and summary mode. A failed classifier yields the existing error without publishing partial rows or recording a healthy adaptive sample. The signed guest matched stock classification and summaries on captured boot and numbered logd batches, proved native dispatch with the AWK worker unavailable, and checked role denial, concurrent admission, timeout and rpcd stop cleanup. This delta covers the guarded worker and installed Poll path. |
| WAN mutation experiment — installed state paths | 2026-12-14 | Scoped host state/lifecycle and disposable OpenWrt 25.12.5 Q35 | The native fixture and shipped shell shared the root-owned lock, baseline and generation at the installed paths. The native code checks directory/file ownership and matches the open lock to the path. Both handoff directions restored the padded mask, an independently held lock denied mutation, and a legacy marker was preserved. UCI remained private with a stub reload. Production UCI writes, applied rule verification and package dispatch remain outside this proof. |
| WAN installed writer — active downgrade | 2026-12-14 | Disposable networkless Q35 | The committed native Enable actor and baseline marker survived an r1610-to-r2 downgrade while real firewall reload was paused. After release the real rule was applied, but the original HTTP client returned transport status 4 and its cause is unknown. Subsequent stock removal and full baseline restoration passed. Active removal/restart remain open. [Evidence](../../experiments/wan-contract/guest-active-downgrade.md). |
| WAN installed writer — active removal | 2026-12-14 | Disposable networkless Q35 | Native r1610 removal restored the mask and marker and completed a second real fw4 reload while an earlier committed Enable actor was paused. Releasing that actor left the restored mask, absent marker and absent rule unchanged after a short settle; stock baseline restoration passed. The original call returned `ok: true` for its earlier operation. Active restart and upgrade remain open. [Evidence](../../experiments/wan-contract/guest-active-remove.md). |
| WAN mutation experiment — interrupted private UCI save | 2026-12-14 | Scoped host direct/lifecycle suites and disposable 25.12.5 Q35 | The fixture uses the current intent and generation under flock. It reclaims only the exact single-option delta in the exclusive writer directory after comparing the selected zone, current mask, parsed delta and serialized bytes. An extra staged option keeps the whole delta and committed UCI intact. Recovery was tested after a completed save and before commit. The shipped package and recovery during partial libuci writes remain outside the proof. |
| WAN mutation experiment — interrupted reload | 2026-12-14 | Scoped host state, disposable Q35 private UCI and staged APK with private nft | The experiment publishes a bounded reload intent under the existing fixture lock before UCI commit. A retry confirms zone, mask and baseline before reloading the observed config. It preserves staged CLI changes and later operator masks, rejects malformed or linked intent state, and checks generation ownership before clearing the intent. Tests cover process interruption of Enable, Disable and Restore, retry failure, staged APK restore and isolated fw4 application. The shipped RPC owner, ACL and WAN writer are outside this proof. Recovery during libuci writes and power loss remain open. |
| WAN mutation experiment — applied overlap | 2026-12-13 | Scoped disposable 25.12.5 Q35 HTTP + private UCI and nft namespaces | #1505 exercises a staged private operator delta during the unlocked applied check and one ordered overlap of authorized writer calls using private request/reply identities. It checks generation, pending data and actual private nft state, with source and cleanup limits documented in the [lab harness](../../experiments/wan-contract/guest-applied-rpc.md). This is not exhaustive concurrency, crash recovery, packet, or production proof. Full surface pass and independent final-head review remain required. |
| WAN mutation experiment — isolated applied RPC fixture | 2026-12-13 | Scoped disposable 25.12.5 Q35 HTTP + private UCI and nft namespaces | #1505 routes private Enable/Disable through the installed owner and the same fixture transaction used for restore. An isolated fw4 worker verifies a benign named canary and the expected WAN log-rule count in private nft chains before acknowledging changes; a controlled valid-state removal of the canary makes a no-op Enable return failure. Reader/writer HTTP scopes, private restore, original stateless nft listing, configs, signatures and ACL cleanup passed. The namespace has no live interfaces or ubus socket. This is structural applied-state evidence, not packet delivery, live service reload, actual package hooks, concurrency or production authorization proof. Full surface pass deferred; independent final-head review remains required. See [lab harness](../../experiments/wan-contract/guest-applied-rpc.md). |
| WAN mutation experiment — installed RPC fixture | 2026-12-13 | Scoped disposable 25.12.5 Q35 HTTP + private UCI fixture | #1505 used a temporary executable overlay and unchanged stock ACL roles. A read-only HTTP session was denied both WAN writes without private fixture path or file-content changes; a writer enabled, disabled and enabled the native fixture, and the same adapter restored its private baseline. Six signatures, native status, installed executable, ACL, configs and real WAN marker checks passed on cleanup. The reload was stubbed and restore simulated removal; no real firewall, package lifecycle, concurrent selector, older-release or production writer behavior was tested. Full surface pass deferred; independent final-head review remains required. See [lab harness](../../experiments/wan-contract/guest-rpc-overlay.md). |
| WAN mutation experiment — real UCI contract | 2026-12-12 | Scoped host lab | #1505: isolated native-libuci fixtures check pending-change refusal, concurrent staged-option preservation, later operator mask edits, held-lock refusal and rollback after stubbed reload failure. Actual reload and package lifecycle are not exercised; the original lab left #1490 open. No shipped writer changed. See [contract](../../experiments/wan-contract/README.md). |
| WAN mutation experiment — staged APK private applied state | 2026-12-13 | Scoped disposable 25.12.5 Q35 APK + private UCI and nft namespaces | The actual staged fwlive package exercises transition guards and private restore through isolated fw4. A controlled stub failure leaves a retry marker and a later package removal applies the private off state. ACL and stock-state restoration are checked. This is not live firewall, packet, crash or production proof. Full surface pass and independent final-head review remain deferred; see [lab details](../../experiments/wan-contract/current-apk-applied/README.md). |
| WAN mutation experiment — staged current-package hook | 2026-12-13 | Scoped disposable 25.12.5 Q35 APK lifecycle | The staged actual fwlive recipe uses a fixed private dispatch after its existing lifecycle guards, with stock ACL, private UCI and stub reload. This is package-dispatch evidence, not shipped code or production firewall proof. Independent final-head review remains required. See [lab details](../../experiments/wan-contract/current-apk-lab/README.md). |
| WAN removal hook with real UCI | 2026-12-13 | Scoped host lab | #1505 runs the Makefile hook against private UCI and marker paths. Both upgrade guards preserve state. Pending edits, a changed mask and lock contention retain the marker. A failed reload can retry. Reloads are stubs. See the [25.12.5 APK transitions](../../experiments/wan-contract/README.md#installed-apk-transitions-1505) for real package dispatch. See also the [opkg guest runs](../../experiments/wan-contract/README.md#installed-opkg-transitions-1505). |
| WAN mutation experiment — private APK hook dispatch | 2026-12-13 | Scoped disposable 25.12.5 Q35 APK + private UCI fixture | #1505 built a separate offline test package, leaving the installed fwlive package and its ACL untouched. APK upgrade, reinstall and downgrade retained the private marker; each removal dispatched one fixed native fixture restore. A failed stub reload retained the retry marker, and a fresh removal retried and retired it. Stock firewall, package world, RPC owner and ACL hashes and signatures matched. This is test-package hook dispatch, not actual production hook metadata, live fw4, packet, concurrent or crash-recovery proof. Full surface pass deferred; independent review remains required. See [fixture](../../experiments/wan-contract/apk-hook-lab/README.md). |
| WAN Disable and restore contract | 2026-12-12 | Scoped host lab | #1505 extends isolated real-UCI checks for foreign staged edits, marker reuse, reload retries and operator overrides. The initial #1490 reorder check recorded the failure before the writer correction below. No shipped writer or live firewall changes. |
| WAN mutation experiment — native fixture response mapping | 2026-12-13 | Scoped source, host mapping and disposable 25.12.5 Q35 | #1505 verified eleven private response and state checks against the installed shell helper, including reload failure on each action and successful restore retry. Restore failure preserves the committed mask and marker. Mask, marker retirement and reload records matched on retry, with one extra native generation increment before retrying to supersede older native intent. Unsupported outcomes fail closed. Real firewall, rpcd and ACL hashes matched after both fixtures. Reload uses a stub. See the [run record](../../experiments/wan-contract/installed-writer.md). |
| WAN Enable performance experiment | 2026-12-12 | Scoped host measurement | #1507: real UCI and isolated fixtures measure lock and stubbed-reload Enable times across the #1480 boundary. An isolated x86 QEMU run measured actual stock firewall reload separately; Both guest entry points share disposable-guest preflight and state checks; a host test covers refusal before setup. Representative low-power hardware and race coverage remain required. No shipped code changed. [Results](../../experiments/wan-enable-timing/README.md). |
| WAN Enable exact-master timing repeat | 2026-12-13 | Disposable 25.12.5 x86/64 Q35 | #1507 reran the existing isolated UCI fixtures against `291339b590b6633bd7222f6ab5fa734cc6846d81` with both historical controls. Current used 72 locked UCI calls per fixture, versus 73 after #1480 in the same run. Stock reload was timed separately. Firewall and network hashes matched, the default UCI delta check passed, and the private guest was discarded. Representative low-power hardware and contention remain unmeasured. [Guest results](../../experiments/wan-enable-timing/README.md#exact-master-disposable-guest-repeat-2026-12-13). |
| rpcd experiments — fixed nft worker lifetime | 2026-12-11 | Scoped source + host + lab | Two non-shipped readers use fixed nft argv and cap stdout and publication time. Host tests cover stalled publication and owner loss. Guest success replies matched stock nft. Substitute worker restart tests show direct-owner cleanup; a live ucode intermediary delays PID namespace cleanup until the reader deadline. Group escape and guardian death remain explicit group-model limits. Installed cancellation, real nft/DNS fault tests, admission and platform dependencies remain open. |
| rpcd experiments — ucode namespace init | 2026-12-12 | Scoped source + host + disposable guest | #1500: The guest harness removes only a link it created. Host fixture comparisons resolve symlinks. ucode as namespace PID 1 contains a detached host fixture. On a fresh 25.12.5 x86/64 guest a temporary fixed-method rpcd object removed stalled nft and nslookup trees on reader deadline and restart. Stock rpcd timeout also removed the nft tree. Client timeout alone left it running at the first check. Two nonblocking file locks limited the probe to two concurrent requests. The [guest harness](../../experiments/ucode-rpcd-pidns/guest/README.md) repeated all four cases with the x86 SDK reader, rejected output above 4 MiB and verified cleanup after an injected failure. The unchanged experimental rules worker also matched the direct reply over local ubus with a 64 KiB reader cap. Arm64 and PowerPC builds were compile-only. No shipped method or ACL changed. [Evidence and remaining limits](../../experiments/ucode-rpcd-pidns/ucode-lifetime.md) cover client timeouts, output bounds and platform cost. |
| rpcd experiment — typed ucode classifier decision | 2026-12-11 | Scoped source + host + lab | Host and 25.12.5 guest fixtures matched generated BusyBox awk on 2,034 typed log messages and two synthetic cases where the JS and awk decisions already differ. The test injects the core spec and the prototype rejects NUL before native regex use. The shipped classifier, verdict and summary path, RPC methods and ACLs are outside this delta. |
| rpcd experiment — supervised native PTR | 2026-12-12 | Disposable OpenWrt 25.12.5 guest | #1504 and #1500 use a temporary local exec object with two slots, a seven-second deadline and 16 KiB reply cap. Checked missing module, loopback PTR, hot state, busy response, stalled input and restart recovery. No new HTTP grant or shipped change. |
| rpcd experiment — bounded native PTR | 2026-12-13 | Scoped host and disposable guest | #1504 limits raw stdin, array length, token bytes, lookup time and serialized output. Optional native PTR queries spawn no child. On 25.12.5 x86/64, the temporary rpcd method retained its reader, namespace PID 1 and slot when the one-second client timeout expired. In two runs, a three-second reader deadline removed the reader and worker and released the slot. A subsequent procfs scan confirmed the namespace was gone, and the same rpcd process served a known PTR reply. [Evidence](../../experiments/ucode-rpcd-pidns/native-resolver-deadline.md) also records installation of the optional module from the signed feed on the disposable guest and static checks for older releases. Production admission, older runtime and low-memory validation remain open. |
| rpcd experiments — shared rules and PTR admission | 2026-12-13 | Scoped source, host fixture and disposable guest | #1500: A temporary two-method object uses fixed reader paths and two fd-bound nonblocking locks inside a root-owned lab directory. On 25.12.5 x86/64, one rule blocked in UCI and one native PTR call filled both slots. Both methods returned busy during initial contention. A rules retry still returned busy after the resolver client timed out. Each independent reader deadline cleared its namespace and freed its slot. The same rpcd process served matching recovery replies, and removing the object restored system and session. [Shared admission evidence](../../experiments/ucode-rpcd-pidns/shared-admission/README.md) records host coverage of slot-open failure. Production admission and embedded resource gates remain open. |
| rpcd experiment — rules lock contention | 2026-12-12 | Disposable 25.12.5 guest | #1500 checked the real rules reader under a temporary firewall file lock. Deadline and restart cleared the process tree before unlock. Both recovery replies matched the direct baseline. No shipped files or ACL changes. |
| rpcd experiments — ucode poll and resolve | 2026-12-11 | Scoped source + host + lab | The poll seam rejects invalid session and line-count types, checks both grants on one session, and strips non-contract row fields before invoking the generated classifier. Host and guest coverage compare the mixed and 2,000-row classifier fixtures. The resolve worker validates numeric tokens, caps lookup admissions and limits PTR and callback byte sizes. Paired host fixtures compare the shell and ucode with deterministic resolver output and time. Neither experiment is wired into an RPC method. The 25.12.5 v0.1.61 APK passed the installed four-session ACL and WAN lifecycle smokes. A temporary native method observed each of two HTTP sessions in the declared argument; uhttpd rejected a reserved session field in the call body. Direct root ubus could supply an arbitrary argument with the same peer metadata. Process supervision, adaptive state and deployed ucode permissions remain open. |
| rpcd experiment — native filter behind the installed poll method | 2026-12-13 | Paired host contract and disposable OpenWrt 25.12.5 Q35 | A temporary bind mount replaces only the log filter on the existing executable RPC path. Five stock-role HTTP checks preserve the six signatures and separate grants. Only the session with both read grants invokes the native filter. The native reply matches the shell for the same log window. Host checks exercise ordered parity, the compact adaptive merger contract, and 4 MiB worker stream and reply caps. The overlay, rpcd, firewall and packaged ACL were restored. Earlier ubus decoding and shell buffering remain unchanged, and legacy replacement remains outside this experiment. |
| rpcd experiment — matched installed poll state | 2026-12-13 | Disposable OpenWrt 25.12.5 Q35 | Both authorized lanes use the same hot-state seed and 250-row window. The fixture verifies exact native input bytes, compact filter and full HTTP parity, feedback publication, and unchanged feedback and invocation count through all four denials. Cleanup removes its adaptive files and verifies the original filter, signatures and configuration hashes. Ingress byte limits and legacy package validation remain open. |
| rpcd experiment — shared poll request deadline | 2026-12-13 | Scoped source, host contract and disposable 25.12.5 Q35 | The disposable poll endpoint shares one two-second timer across both same-session grant checks and the log read. A timed-out request retains its slot until the local deferred transport drains. Host fixtures verify no late grant starts another stage, no expired render publishes feedback, and duplicate callbacks do not release admission twice. A native uloop probe using synthetic deferred callbacks verified slot retention and recovery. The installed one-second delayed-log HTTP fixture also passed. Synchronous work and remote cancellation remain separate. The packaged rpcd and ACL are unchanged. |
| SDK copy-out — historical app-only checkouts | 2026-12-14 | Scoped host regression | The current SDK helper requires the 25.12 Poll companion only when the checked-out tree contains its runtime recipe. Readiness, setup, clean, compile and copy-out follow the same selector; app-only old checkouts remain buildable. Mocked copy-out covers absent, stale and ambiguous companions. This is host workflow evidence, not a signed-feed or guest build proof. |
| rpcd Poll feed candidate — runtime metadata stage | 2026-12-14 | Scoped host, deterministic SDK artifact and prior disposable guest probe | The SDK stage inspects the noarch app version and repacks only the matching-architecture runtime, requiring exact ADB manifest, modes, ownership, timestamps and hook equality plus deterministic repeat. It adds only the app-version and libc install-if conditions and uses no signing keys. The inspected r2 collides with stock and blocks publication; active retirement, feed architectures, signed staging and independent final-head review remain open. See [candidate evidence](../../experiments/ucode-rpcd-poll/package/optional-feed-candidate.md). |
| rpcd Poll feed candidate — optional runtime fallback | 2026-12-14 | Scoped host, SDK metadata and disposable 25.12.5 x86/64 Q35 | A noarch app without the runtime dependency used its packaged stock shell when the runtime was absent and the fixed guarded collector when an explicit runtime was present. Stock HTTP roles and same-version restoration passed. Install-if metadata, active package transitions, runtime retirement, all-architecture selection and signed-feed qualification remain open. APK hook failure cannot veto purge. Independent final-head review remains required. See [candidate evidence](../../experiments/ucode-rpcd-poll/package/optional-feed-candidate.md). |
| Poll feed preparation excluded from LuCI cuts | 2026-12-14 | Host cut and fresh LuCI message extraction | The cut removes both feed-only preparation directories and their Makefile includes. The original rpcd entry remains in the cut and the split APK dispatcher stays in the package feed. |
| Rules and PTR experiment — split APK, installed roles and admission | 2026-12-14 | Pinned 25.12.5 SDK and disposable networkless 96 and 128 MiB Q35 guests | The staged app retained stock readers without the runtime and used the same owner and ACL when the runtime was present. Rules and PTR used separate peer slots from Poll. A full peer pool returned a Rules transport failure and typed PTR failure, and fresh requests recovered. Both stock and signed-module PTR resolved loopback. The guests restored the pinned local APK and configuration. Active peer replacement and mixed resource limits remain open. |
| rpcd Poll feed candidate — active runtime replacement and purge | 2026-12-14 | Scoped host, pinned SDK and disposable 128 MiB 25.12.5 x86/64 Q35 | An app-owned admission helper shares two root-only boot-lifetime slot inodes between native and stock companions after authorization. Actual runtime reinstall and purge left the original two authorized Polls pinned and a third Poll busy. Reinstall completed both old replies after resuming logd. Purge left logd paused through bounded failure and slot release in 5,030 ms. Fresh reads recovered and exact stock restoration passed. Active app replacement, version-changing runtime upgrade and public delivery remain open. See [active transition evidence](../../experiments/ucode-rpcd-poll/package/active-runtime-transition.md). |
| rpcd Poll feed candidate — active version-changing app transaction | 2026-12-14 | Scoped host, two pinned SDK source trials and disposable 128 MiB 25.12.5 x86/64 Q35 | Actual APK upgrade auto-selected the newer runtime and app downgrade purged it. Both transactions left the two original workers holding the same slot inodes and a fresh authorized Poll busy. Original clients exited without a JSON reply. The replacement cleared the original workers and slots after resuming logd, 160 ms from the admission sample. The purge cleared them in 5,020 ms from that sample while logd remained paused. Fresh guarded and stock fallback reads recovered, stock roles passed, and the pinned local r2 package, configuration and six signatures were restored. See [version-changing trial](../../experiments/ucode-rpcd-poll/package/active-runtime-transition.md#version-changing-trial). |
| rpcd Poll feed candidate — split runtime | 2026-12-14 | Scoped host, SDK metadata and disposable 25.12.5 x86/64 Q35 | The actual 25.12 feed recipe builds a noarch app and native bounded runtime. A private unsigned pair passed stock HTTP roles and idle rollback. Admission state is runtime-owned; the retirement hook is best effort and apk failure is not an atomic veto. Runtime upgrade, active dependency purge, every supported architecture and signed-feed/matrix integration remain open. The unconditional dependency blocks release until compatibility is resolved. Full surface and independent final-head review are required. See [candidate evidence](../../experiments/ucode-rpcd-poll/package/feed-candidate.md). |
| rpcd poll request byte budget | 2026-12-13 | Scoped source, native host and disposable Q35 guest checks | #1562 reads at most 128 KiB plus one overflow byte of rpcd-serialized poll stdin before application JSON decoding. Overflow and read errors return the existing authorization-unavailable reply before checking grants. Host tests exercise ASCII and UTF-8 boundaries and same-session decisions. The 25.12.5 SDK APK passed the five-role poll and upgrade/downgrade fixture. Overlays of the same reader change on 23.05.5 and 24.10.8 passed stock live and configured-file authorization checks supported by each release. HTTP parsing, rpcd formatting, log-reply bounds and device memory cost are separate. |
| rpcd experiment — serialized log reply budget | 2026-12-13 | Scoped source, host and disposable 25.12.5 Q35 | #1502 collects the fixed source's serialized reply into an unlinked file, enforces a 4 MiB publication cap and supervises source execute and publication as separate direct children. Host cases cover exact and oversized replies, legacy status 3 policy, signaled and stalled producers and blocked publication. The installed lab overlay matches 50, 500 and 2,000 logd rows byte for byte, preserves both authorization grants and leaves adaptive feedback intact on source failure. Earlier transport allocation, shared production admission and owner-loss guarantees remain open. |
| rpcd experiment — installed poll owner loss | 2026-12-13 | Scoped source, host guard, SDK builds and disposable 25.12.5 Q35 | #1502 verifies the installed rpcd to poll owner, collector and fixed ubus chain during an authorized HTTP request. The paired guest fixture requires the guarded chain to exit after stock rpcd stop. It requires the compile-time control to retain all three live workers through two seconds after rpcd exits, with the original logd still paused. It then tears down the pinned control workers before resuming logd. Both runs require fresh-session recovery and restore the executable, configuration, ACL, signatures and fixture-owned adaptive state. Host tests cover invalid launcher inputs and blocked direct publication. The scope is the modern direct chain. Legacy supervision, arbitrary descendants, remote work and target-device resource costs remain separate. |
| rpcd experiment — installed collector byte cap | 2026-12-13 | Scoped source and disposable 25.12.5 Q35 | The installed private APK accepted exactly 4 MiB from a fixed synthetic source byte-for-byte. A one-byte overflow returned no direct output and produced the stock typed HTTP read error before filter or adaptive state changes. The original collector hash was restored and package role, owner-loss and downgrade fixtures passed. The synthetic source uses a temporary collector bind. Live transport sizing remains separate. See [fixture](../../experiments/ucode-rpcd-poll/guest/packaged-reply-cap.md). |
| rpcd experiment — installed poll admission | 2026-12-13 | Scoped source, host locks and disposable 25.12.5 Q35 | #1502 compares two dedicated poll slots with the existing rules and resolver pool. The modern overlay attempts admission only after both grants on the same session. The private root-owned slots retain their inodes and the owner holds an open descriptor throughout work. The guest checks busy and denial under saturation, unmodified adaptive state, both peer methods, the reciprocal case with two waiting rules workers, slot reuse after rpcd stop and fresh-session recovery. Host tests exercise a busy slot, second-slot fallback, release and refusal of symlink paths. Production failure replies, resource sizing and older sources remain separate. |
| rpcd experiment — installed poll reply memory | 2026-12-13 | Scoped source, procfs measurements and disposable 25.12.5 Q35 | #1502 compares installed stock and guarded poll replies from the same authorized role with synthetic firewall rows. The observer reads the rpcd descendant tree, logd and guest-wide shared memory through procfs. Summed RSS can count shared pages more than once. Process samples omit unmapped page cache and can miss short-lived allocations. The fixture restores the original app and system configuration and removes fixture-owned adaptive files. Production pool sizing and older targets remain separate. |
| rpcd experiment — sampled poll overlap with active peers | 2026-12-13 | Scoped source and disposable 25.12.5 Q35 | #1500 and #1502 recheck the rules and resolver workers and slots at the guarded poll start gate. A one-second release lets rules finish independently within its five-second deadline. The native resolver runs against silent loopback with its three-second deadline. The fixture requires a sample with four verified rpcd workers, complete poll replies, matching rules and resolver recovery, the original firewall hash, and cleanup of temporary state and both pools. Resolver expiry and namespace removal are verified before same-daemon recovery. Batch peaks include the later poll tail. Production device sizing and older targets remain separate. |
| rpcd experiment — legacy guarded peer service stop | 2026-12-13 | Scoped 23.05.5 and 24.10.8 x86/64 Q35 | #1500 pins an opt-in legacy guard overlay and two controlled installed peer chains. Stock rpcd stop removes the chains and frees their original slots before deadlines; fresh-session recovery and baseline restoration passed. This is not an activated package, external DNS, hardware or other-architecture proof. See [legacy observations](../../experiments/ucode-rpcd-pidns/installed/legacy-x86.md). |
| rpcd experiment — legacy installed peers | 2026-12-13 | Scoped 23.05.5 and 24.10.8 x86/64 Q35 | #1500 uses guarded legacy poll packages and private peer overlays, stock grants and signed local resolver packages. Normal Rules/PTR parity, denial, controlled deadline cleanup, same-session recovery and baseline restoration passed; no rpcd-restart, production package, physical device or external DNS proof. Reusable input acquisition remains open. See [legacy observations](../../experiments/ucode-rpcd-pidns/installed/legacy-x86.md). |
| rpcd experiment — rules and PTR through the installed owner | 2026-12-13 | Scoped source and disposable 25.12.5 x86/64 Q35 | #1500 exercises the original `fwlive.rules` and `fwlive.resolve` methods through a private companion on the r1503 APK. Stock app-read HTTP grants allowed both methods and the log-only role was denied. Default rules and known IPv4/IPv6 PTR matched stock replies, and a completed nft failure retained UCI labels and targets. A one-second resolver client timeout kept the exact workers and separate slot inodes live until method expiry. Namespace and slot cleanup, original signatures and hashes, and same-session recovery passed. An opt-in guard variant also armed the installed rules and resolver owners. With both real calls outstanding, ordinary rpcd stop removed the owners and both namespaces and released both original slots in 6 centiseconds. Fresh app authorization and ordinary replies recovered after restart. Full-expiry view handling and package activation remain separate. |
| rpcd experiment — Rules expiry and view snapshot | 2026-12-13 | Disposable 25.12.5 Q35 HTTP and host replay with its installed LuCI RPC module | #1500 propagated the whole-reader deadline as nonzero with empty stdout. Stock HTTP returned ubus status 5. The existing Rules declaration fulfilled with the numeric status, so the view cleared its prior snapshot without a retry. A private Rules-only declaration with `reject: true` replayed the exact ordinary, partial and expiry replies. Full expiry rejected and retained the snapshot and retry; ordinary and completed partial replies still applied. No shipped declaration or view code changed. |
| rpcd experiment — current-target installed collector APK | 2026-12-13 | Scoped source, pinned SDK package and disposable 25.12.5 Q35 | #1502 stages a private unsigned architecture-specific APK with one installed executable owner and root-only fixed guard paths. The fixture verifies installed file modes, the six RPC signatures and status, stock same-session grants, bounded source behavior, local owner-loss cleanup and downgrade to the original APK. The package stage and SDK run use disposable copies. Production admission, other architectures and older targets remain separate. |
| rpcd experiment — dedicated admission in the installed APK | 2026-12-13 | Scoped source, host locks, pinned SDK and disposable 25.12.5 Q35 | The private x86/64 lab APK places two root-only lock inodes beside the installed guarded collector. Stock same-session grants precede admission and feedback. One-CPU 128 MiB and 96 MiB guests confirmed distinct locks for two authorized HTTP calls, a third `poll_busy` in 1–2 centiseconds, and an app-only denial with unchanged adaptive state. The same session recovered after both original inodes were available. A second pair released both inodes within 1 centisecond of stock rpcd stop while the original logd stayed paused. A fresh session then recovered. Both guests restored the original APK, executable, six signatures and configuration hashes. The shared pool, upgrades between admission-enabled packages and production sizing remain separate. |
| rpcd experiment — integrated current read-side APK | 2026-12-13 | Scoped source, pinned SDK package and disposable 25.12.5 x86/64 Q35 | The private r1504 APK retains one installed owner, stock grants and separate poll and peer slots. Five installed poll/WAN role cases, guarded poll owner loss and admission passed. The Rules and PTR methods passed stock HTTP roles, UCI partial results, missing-module behavior, and IPv4/IPv6 loopback PTR after installing the signed optional module. Full Rules expiry returned ubus status 5 with the staged Rules-only LuCI rejection option. Stock rpcd stop removed both held peer namespaces and recovered fresh-session reads. Downgrade restored the original executable, view, ACL, configuration and signatures. The APK is local, unsigned and current target only. |
| rpcd experiment — installed Rules expiry browser replay | 2026-12-13 | Disposable 25.12.5 Q35 HTTP capture and real Chromium localhost replay | #1500 replays ordinary, completed UCI partial and full expiry responses from the integrated private r1504 APK through its extracted view and matching installed LuCI RPC decoder. Status 5 retained the Rules snapshot and visible label. The registered poll callback fetched poll data at 4,999 ms without sending a Rules retry. The first timer tick at 5,000 ms issued the retry. The partial reply applied and the next ordinary reply cleared the diagnostic. This uses controlled HTTP replay and does not exercise browser authentication to a live guest. |
| rpcd experiment — ARM64 integrated lab APK | 2026-12-13 | Scoped build review, ELF and package inspection, and networkless 25.12.5 ARM virt smoke | The target selector pins the SDK, validates SDK config and verifies output metadata. Cache inputs are read-only and the container has no network. Matching APK package metadata and inspected AArch64 ELF files cover the owner and both peers. The guest checked all six signatures, unchanged ACL/configuration/WAN status, a split Poll grant and real log row, a Rules reply, and typed PTR output with the resolver absent and after signed-feed installation. It downgraded to r2 and restored original owner and view bytes. This exercises a private package. Full role and worker-lifetime proof remains in the current Q35 fixture. Feed publication and physical-device resource checks remain separate. |
| rpcd experiment — delayed log reads | 2026-12-13 | Host and isolated 25.12.5 Q35 | #1503 pauses logd only in the opt-in guest deadline test. Three delayed reads preserved shared feedback. The same login recovered after resume with the original hot cap. The harness checks process identity before signaling and arms a backup resume guard. No shipped files or grants change. |
| rpcd experiment — drained lab APK version transitions | 2026-12-13 | Scoped source and networkless 25.12.5 x86/64 Q35 | #1496 reuses the two admitted HTTP poll chains and pinned worker and slot checks in r1503 and r1504. It stops rpcd, verifies that both original chains exit and both original slots are released, resumes the same logd, and only then replaces the package in both directions. Fresh stock sessions recover a real log row. The role denial, ACL and configuration hashes, version-specific peer paths and exact restored r2 owner and view passed. Public upgrade behavior retains a separate acceptance gate. |
| rpcd experiment — installed legacy source deadline | 2026-12-13 | Scoped source and disposable 23.05.5 and 24.10.8 Q35 | #1502 keeps stock System Log roles and denies independent raw log access. Both installed legacy source overlays returned the typed live-read failure in 5.02 seconds, recovered using the same session and original daemon identities, and restored installed source, configurations, ACL and signatures. The fixture disables adaptive state and tests live fallback, leaving owner-loss and file-source lifetime separate. See [guest fixture](../../experiments/ucode-rpcd-poll/guest/legacy-source-deadline.md). |
| rpcd experiment — legacy installed poll owner loss | 2026-12-13 | Scoped source, pinned legacy SDKs and disposable 23.05.5 and 24.10.8 Q35 | #1502 keeps the installed legacy same-session grants and source identity checks in a private guarded overlay. An authorized 23.05.5 live read and 24.10.8 live fallback and regular-file reads pinned the direct rpcd, owner, collector and fixed source identities. The old chains disappeared within 1 centisecond of stock rpcd stop. Live logd remained paused until cleanup. The file check used a fixed wait before the installed reader and verified ordinary snapshots before and after. Fresh authorized requests recovered and both guests restored installed hashes, stock ACL and RPC signatures. Legacy packaging, deployment and uninterruptible filesystem waits remain separate. |
| rpcd experiment — installed guarded legacy IPKs | 2026-12-13 | Pinned baseline IPKs and SDKs, disposable 23.05.5 and 24.10.8 Q35 | #1502 installed the private x86/64 IPKs and verified stock same-session grants, six signatures, direct live-source cleanup on both releases and configured regular-file cleanup on 24.10.8. Fresh authorized sessions recovered. opkg downgrade restored the baseline files and hashes and the harness removed the empty lab directory. Source fixtures use bounded waits. Public releases, other architectures and embedded hardware remain separate. See [package experiment](../../experiments/ucode-rpcd-poll/legacy/package/README.md). |
| rpcd experiment — legacy ARM64 IPK compatibility | 2026-12-13 | Pinned armsr/armv8 SDKs and stock 24.10.8 and 23.05.5 QEMU virt guests | Both private `aarch64_generic` IPKs built offline. Stock opkg installed them over the pinned baselines. Through stock HTTP the app-only session got `poll_access_denied`, and the session with stock legacy source grants received the controlled live row. Original ACL and configuration hashes, package modes, six RPC signatures and stock `logging_status` matched after rollback. Default x86/64 IPK hashes were reproduced. See [ARM64 package evidence](../../experiments/ucode-rpcd-poll/legacy/package/README.md#arm64). |
| rpcd experiment — installed legacy ARM64 lifecycle | 2026-12-13 | Networkless stock 24.10.8 and 23.05.5 QEMU virt guests, unchanged private IPKs | Ordinary stock rpcd stop removed the pinned guarded live chains while the original logd was paused. On 24.10.8 the pinned configured-file chain also disappeared before its fixture hold and collector deadlines. Fresh authorized HTTP sessions recovered both applicable sources. Both final guests restored the pinned packages and configurations. See the [lifecycle evidence](../../experiments/ucode-rpcd-poll/legacy/package/README.md#guarded-lifecycle) for timings and the TCG profile. |
| rpcd experiment — installed shared feedback | 2026-12-13 | Host contract and disposable 25.12.5 Q35 | #1503 uses a private fixture directory for temporary HTTP samples. Both grants precede state access. Count and denied calls leave state unchanged. Two runs verified a seeded hot cap across rpcd restart with a fresh login, real logd parity, one nonblocking lock attempt, measured publication and cleanup. Filesystem operations remain synchronous. No shipped files or role changes. |
| rpcd experiment — measured poll feedback | 2026-12-13 | Private host fixture | #1503 uses the monotonic dispatcher clock for optional executable timing. A delayed FIFO read induces hot state across processes. Failed reads and oversized replies preserve it. Timing mode is controlled by the harness. No live logd access, package or ACL changes. |
| rpcd experiment — native log reply before JSON formatting | 2026-12-13 | Scoped source, pinned host and SDK formatter tests and disposable 25.12.5 Q35 | #1496 compares the serialized collector with a fixed native `log.read` source. The native reader checks native and formatted lengths after the pinned libubus receive allocation. It verifies the stock row shape before formatting. The installed owner checks the same two session grants and the native guarded child preserves source errors, matched rows, recovery and local shutdown cleanup. Formatter, schema and ABI parity are pinned to the current target. No package path or ACL changes. |
| rpcd experiment — shared poll feedback | 2026-12-13 | Private host fixture | #1503 exercises independent native workers with a shared state file. A bounded lock retry covers the completion update only. The fixture verifies atomic replacement, byte verification before publication, failed updates, stale reads, contention, orphan cleanup and disabled mode. No package, live bus or grant changes. |
| rpcd experiment — bounded poll adapter | 2026-12-13 | Host fixture only | #1503 bounds request and log stream bytes before parsing and checks the serialized sample cap. The caller supplies a session independently of the body. Both simulated grants precede fixture access. Trusted ingress, live transport, deadlines and shared feedback remain open. No shipped or ACL change. |
| rpcd experiment — real logd outage | 2026-12-12 | Disposable 25.12.5 guest | #1518 discards the disposable guest log buffer. It kept the same authorized HTTP session across three unavailable reads and a successful sample after log service restart. The guest harness checks the rpcd PID and restores the service on exit. No shipped or grant changes. |
| rpcd experiment — installed recovery replay | 2026-12-12 | Disposable 25.12.5 guest | #1503 exercises the same two grants with a fixture-only clock and two injected read faults. Only the local harness selects the replay. Both errors preserved the hot cap and all successful samples matched the expected projected replies. No package changes. |
| rpcd experiment — adaptive forwarding sample | 2026-12-12 | Disposable OpenWrt guest | #1503 uses the existing two-grant sample method with a fixed 50-row window. The forwarding harness reports aggregate counts and checks the adaptive fields. The native and shipped HTTP comparisons at 10 Gbps and without pacing used the same two-grant role and restored configuration hashes. No shipped or ACL changes. |
| rpcd experiment — installed filtered sample | 2026-12-12 | Host and disposable guest | #1502 and #1503 share a two-slot dispatcher. The temporary sample method requires both existing permissions before reading 50 rows, projects only approved fields and limits the encoded payload to 64 KiB. Five-role checks, full shell comparisons and burst recovery passed. Pre-decode limits and disconnect cancellation remain open. No shipped changes. |
| rpcd experiment — native poll summaries | 2026-12-12 | Host and guest CLI | #1503 aggregates only validated, selected rows. Differential cases cover the compact summary cap, tie order and collisions. The temporary fw1502.sample method returns projected rows and a summary for nonempty selections. No shipped changes. |
| rpcd experiment — installed native classifier | 2026-12-12 | Host and disposable guest | #1503 requires two grants, validates the whole batch, and classifies only top-level messages. The fw1502.count control returns only the total and selected row counts. Five role checks and ordered host parity passed. No shipped change. |
| rpcd experiment — installed poll count | 2026-12-12 | Disposable guest | #1502 checks five stock role combinations over HTTP. The temporary endpoint defers both existing session permission checks before a bounded row request and replies with a count only. No app ACL change. Cleanup hashes matched. Legacy sources and packaged integration remain open. |
| rpcd experiment — overlapping poll roles | 2026-12-13 | Host-only synthetic contract | #1502 exercises all 16 pairs of count and sample read roles through the shared dispatcher. Each pair uses two distinct synthetic sessions and checks grant routing, replies, read counts and slot reuse. No ACL or shipped changes. Installed HTTP and legacy file and CGI verification remain open. |
| rpcd experiment — poll role model | 2026-12-12 | Host-only synthetic contract | Four independent synthetic sessions cover both read decisions and separate WAN write scenarios; checks use the same session and the shipped ACL keeps write methods separate. This does not authenticate sessions or authorize installed legacy sources. Prior 23.05.5, 24.10.8 and 25.12.5 stock-role smoke reports are recorded as shell-handler baseline only; the documented installed replacement HTTP and legacy-source matrix remains required. |
| rpcd experiment — bounded poll classifier seam | 2026-12-12 | Lab host and QEMU | Mixed malformed batches fail as a whole; serialized input, intermediate rows and replies have explicit 4 MiB limits and typed rows retain the prior field bounds. Five fixture replies match the shared generated classifier, including ordering and summary counts. Host stdin checks bound reads before parsing. A deterministic paired harness keeps the shipped adaptive policy in both lanes and compares replies and state through hot shedding, failed read and recovery. A malformed native batch preserves shedding. Installed transport, native adaptive policy and timing, authorization and device resources remain open. |
| WAN timing experiment — cooperating UCI writer | 2026-12-14 | Host guard + disposable Q35 | Both timing runners reuse the release, board, UID and ambient-delta guard. The cooperating writer uses only the sample’s private UCI directories and the same lock inode. The measured Enable preserves the committed peer change, leaves no private delta and reloads the unchanged guest firewall. Matched preflight and exit checks cover the guest firewall, network and default delta. |
| rpcd experiment — ucode rules worker | 2026-12-11 | Scoped source + host + lab | The guest-only native wrapper forwards no caller data to its fixed exec worker. The host contract checks rule-map equivalence, failed and oversized dumps, and bounded replies. On 25.12.5 the separate native object returned the same structured rules as the shell on the default firewall, capped concurrent calls through the wrapper, and left the shell object's logging status responsive. A timed-out child and an active worker tree after rpcd restart survived in the lab. A host defer fixture checks once-only slot release and reply behavior on immediate and delayed failures; it does not prove process cleanup. Package integration needs process-tree containment and installed session tests. |
| rpcd experiment — failed and incomplete UCI rules reads | 2026-12-13 | Scoped source, paired host contract and LuCI view fixture | #1501 selects the prototype reply for failed or byte-limited UCI dumps. Independent nft labels retain their key and reply budget, the UCI input cap sets truncation, and both target maps are empty. Paired shell and worker fixtures cover provenance, exit after the record cap, input boundaries and the 64 KiB reply cap. The LuCI fixture verifies that an nft-only reply removes stale exact and folded targets from buffered rows, clears a pending transport retry and warns only for the capped case. Installed reply checks precede package adoption. Installed deadlines and process cancellation remain under #1500. |
| rpcd plugin + ACL scope | 2026-12-08 | Scoped delta (full source pass 2026-10-01) | Exact UCI label keys precede folded aliases; capped positive `target_folds` markers authorize only valid, consistent fallback targets. Host rules-map fixtures cover both rule orders, display resolution and reply bounds under dash and BusyBox ash. The #1372 `testRulesReplyByteBoundWithTargets` fixture verifies target overflow omits suffixes without setting the rule-label `truncated` flag. No method, ACL, or session `log.read` change; no installed-router proof. The 2026-10-01 full input/output/method/tempfile/control review remains the baseline (matched real jshn on all three supported pins; #1059 resolver fixtures; 24.10 grant/all-six-deny/read-only and 25.12 read-only/all-six-deny; #1054 native `ubus -t 5`; #1053 GNU-timeout removal). Direct-helper residual retained. |
| rpcd experiment — native ucode logging status | 2026-12-11 | Scoped source + host + lab | Native UCI and capped procfs reads matched the shipped status reply in six host fixtures, including staged values without mutation. On 25.12.5 a temporary executable RPC overlay preserved six signatures and passed the four-session HTTP authorization smoke. This is installed source overlay evidence, not a package build. Native UCI still loads the full effective firewall config; resource bounds and parity with the writer under concurrent or malformed config are activation gates. Source and guest state were restored after the lab. |
| Split Rules/PTR — active rpcd stop | 2026-12-14 | Disposable networkless Q35 | With both authenticated native peers held, ordinary rpcd stop removed their pinned process chains and namespaces and released both original slots before the resolver deadline. Both interrupted HTTP clients returned transport exit 4 with no body; fresh authorized calls recovered. The stock r1 package predates this pool and is outside the claim. [Evidence](../../experiments/ucode-rpcd-poll/package/split-peers/active-stop.md). |
| Split Rules/PTR — active runtime reinstall | 2026-12-14 | Disposable networkless Q35 | Both native readers retained distinct slot FDs and their namespace identities across a same-version runtime reinstall. An immediate ordinary rpcd stop removed the pinned chains and namespaces and released the same slots before restart; both original HTTP clients ended with transport exit 4 and no body. New authorized calls recovered. A direct runtime deletion was not effected by APK; old r1 predates the pool. [Evidence](../../experiments/ucode-rpcd-poll/package/split-peers/active-reinstall.md). |
| Split Rules/PTR — active app-qualified downgrade | 2026-12-14 | Disposable networkless Q35 | A local app downgrade purged an automatically selected runtime while both native peers were held; immediate rpcd stop removed the pinned chains and namespaces and released their original slots. The interrupted clients returned transport exit 4 without bodies, then stock calls recovered. No additional calls were made during the downgrade: older r1/r2 do not share the peer-pool guarantee, and this is not an atomic admission barrier. [Evidence](../../experiments/ucode-rpcd-poll/package/split-peers/active-app-downgrade.md). |
| rpcd package candidate — native ucode logging status | 2026-12-11 | Scoped source + host + OpenWrt 25.12.5 APK | The existing executable owns the six RPC methods and executes the native read-only status worker for current feed builds. The installed candidate ACL is byte-identical to v0.1.61-r1 and grants no `ubus log.read`. Four installed HTTP session combinations and WAN marker lifecycle tests passed. A fresh 25.12.5 install preserved the six signatures. A blocked ubus status call returned at the stock 30-second rpcd timeout. An independent run verified the direct worker was gone while the lock holder still held the same file. Status recovered after release. The worker preflights 256 KiB of effective UCI input, compares metadata around the load, caps serialized replies at 64 KiB, and runs under a 32 MiB virtual address-space ceiling. Caps and detected input failures return the typed no-WAN status when the worker can complete. The metadata guard is best effort and the process ceiling does not bound filesystem or libuci lock waits. See [candidate validation](../../experiments/ucode-rpcd/logging-status.md#package-candidate). |
| Shell helpers — WAN Enable selection (#1530) | 2026-12-13 | Scoped source and native fixtures | Both toggles capture identity across matching firewall snapshots before waiting, then check the original bindings and selected canonical section under the lock. Enable retains post-publication checks. The [contract](../../experiments/wan-contract/README.md) covers replacement before capture, during lock acquisition and on the already-on path, plus a mask-only edit. Unrelated edits during capture can conservatively refuse the request. The lock cannot serialize independent UCI writers. Reloads were stubbed. |
| Shell helpers — WAN Disable selection (#1490) | 2026-12-13 | Scoped source and host/native proof | Disable requires an unchanged firewall snapshot across selection and initial identity capture. This can conservatively reject unrelated edits during capture. It verifies the name, network, device and canonical section ID under the lock, and uses the same ID for the mask read and write. Unreadable identity now refuses the forward change. Host coverage includes a second eligible WAN, same-name replacement before capture and at lock acquisition, and a named section with an omitted name. The [native reorder check](../../experiments/wan-contract/README.md#disable-selection-regression-1490) failed on the old helper and passed under dash and BusyBox ash with masks, marker, generation and committed configuration preserved, no pending changes and no reload. No new shell evaluation, paths, ACLs or marker format. Reloads were stubbed. Independent privileged edits remain non-atomic (#191), and identical identity reuse remains under #1479. Full pass deferred to the existing review gates. |
| WAN recovery boundaries (#1664) | 2026-12-19 | Scoped source, host fixtures and [installed APKs](../evidence/issue-1664/wan-transitions.md) | Host traces distinguish pre-transaction fallback from failure after possible commit. Neither toggle nor restore replayed a failed worker. Missing adapter and refused restore checks reached the shell helper. Legacy and malformed markers survived with a warning. Installed C1 tests cover package replacement, operator edits and recovery after a failed reload. No change to production commands, grants or write boundaries. |
| WAN scan refusal and LuCI diagnostic | 2026-12-17 | Scoped source + host and native libuci | #1656: Shell and ucode report `wan_zone_limit_exceeded` only when selection needs the bounded fallback above eight zones. `tests/fwlive-ucode-logging-status.test.js` compares both readers for multiline input, quoted bindings, ordinary large inventories and true absence. `experiments/wan-contract/test-preflight.sh` compares both toggles under Dash and BusyBox ash before identity reads. `tests/fwlive-logging-zone-baseline.test.sh` checks the refusal before lock, extra UCI calls or reload and retains the marker. LuCI receives a fixed code and renders translated text in arrays, covered by the E() and toggle harnesses. No new ACL method, writer or command input. Next: package-level verification on a router with an unsupported scan. Full pass deferred because this diagnostic delta raised no wider class finding or release gate. |
| Shell helpers — WAN selection and identity reads | 2026-12-08 | Scoped source + host/native/lab proof | #1437 and the #1470–#1472 audit: Mutating Enable checks firewall/section snapshots for selection, uniqueness, bindings, canonical id, raw log value and absence. Native escaped apostrophes decode as data; malformed or multiline records remain ambiguous. The per-option fallback is capped at eight zones and fails closed above that. Forward Enable pins a canonical write id before marker publication and rechecks selected WAN identity after marker handling; the already-on path also attests the pinned section's non-log snapshot. Rollback requires proved anonymous/named class and a framed non-log section match. Host tests cover failed reads, changed snapshots, fallback, absent fields, malformed framing, named replacement, anonymous reorder, post-marker selection and device changes in mutating/already-on Enable, and multiline rollback suppression; the 32-LAN native quoted fixture measured 73 locked calls under dash and BusyBox ash with the #1467 commit gate on the stacked identity head. An isolated 25.12.5 guest passed normal Enable, Disable, direct restore, and already-on marker creation using the source-overlay helper; no installed race injection or package artifact proof. The marker is retained on an aborted post-marker change. Byte-identical section-ID reuse and V2 marker reuse remain tracked in #1479; later privileged on-mask edits to non-filter bits are guarded by #1482; same-value edits remain indistinguishable. Full surface pass deferred: no broader class finding or full-pass gate. |
| Shell helpers — injection and quoting | 2026-10-22 | Scoped delta (full source pass 2026-10-01) | #1371: a hot sample never holds a previous warm/hot limit above `FWLIVE_ADAPTIVE_HOT_FLOOR`. Host: `tests/fwlive-adaptive-cap.test.sh` characterization including `hot-hold-warm-then-hot` and `hot-p0-warm-prior-above`. Log/PTR/UCI values remain data; no new interpolation. The 2026-10-01 quoting/injection proof remains the baseline (guest jsonfilter fixtures, installed nft pipeline on 24.10/25.12, native `ubus -t 5` on `poll`). |
| Lab firewall helper — ping-rule family identity | 2026-10-17 | Scoped source + host fixture | #1312 tightens the IPv4 add guard to `log prefix "fwlive-ping "`, preserving exact family identity. The stubbed helper regression checks a v6-only chain still inserts IPv4; no live-router nft run. No shipped app/ACL change. |
| Native host contract CI | 2026-12-15 | Scoped workflow and native host tests | The read-only Ubuntu 26.04 job builds checksum-pinned 25.12.5 host sources in a temporary prefix. The ucode build applies the checksum-pinned OpenWrt stable const-pointer backport without fuzzy matching and retains upstream compiler diagnostics. Isolated fixtures and failure probes cover required modules, failed tests and zero-exit skip reports. |
| Developer tooling — AST-grep gate | 2026-10-01 | Full source + scoped fresh proof | Pinned CLI/version, rules, invocation and generated/source paths inspected; configured baseline gate passed. Dynamic identifier/call children also require source/harness review. |
| Shell helpers — **file modes and lock ownership** | 2026-10-01 | Full source + scoped fresh proof | Fresh host mode/directory/symlink checks and installed 0600 unprivileged denial. #1066 now rejects existing non-regular paths before append/open; dash and BusyBox host fixtures preserve missing/regular lock behavior. Privileged replacement races still rely on the protected directory; adaptive nonregular lock rejection is safe but setup skip remains silent (#1068). |
| WAN toggle reload rollback identity | 2026-12-05 | Scoped source + host and native libuci proof | #1444 binds compensation to the operation identity, requires the original selector and pinned canonical ID to remain consistent, and retains generation and staged-delta guards. Detected post-stage identity drift preserves staging for review. Failure and reorder are exercised with stubbed reload; non-cooperating UCI writes between checks remain a residual. No installed-router proof; full pass deferred. |
| WAN logging lock wait and reload rollback | 2026-10-22 | Scoped delta (full source pass 2026-10-01) | #1373: `restore_wan_zone_log` no longer forks `uci` for an unread `committed` value (which also clobbered the caller's global). Host: `tests/fwlive-logging.test.sh` restore stubs. Rollback remains option-scoped; lock/generation contract unchanged. The 2026-10-01 fault/race suites, TLC configurations, and artifact-only 24.10 held-lock proof remain the baseline. No installed ABA or scheduling-bound proof. |
| Shell helpers — **uninstall baseline restore (`prerm`)** | 2026-10-01 | Full source + scoped fresh proof | Current hook/metadata matrix and fresh actual IPK/APK uninstall restoration on 24.10/25.12 passed; APK same-version reinstall preserves marker. PR #1114 preserves installed helpers through the manager transition; repaired same-version opkg reinstall passed twice on a disposable 24.10.8 guest with payload hashes, version and RPC checks. The December #1505 APK run below covers r1 and r2 upgrade, reinstall and downgrade on 25.12.5. |
| Shell helpers — WAN baseline on-mask ownership | 2026-12-08 | Scoped source + host/native/lab proof | #1482: the enabled-current restore branch compares non-filter bits with the saved numeric baseline before staging. A later committed operator log=5 after Enable from 2 to 3 retains the marker, mask, and no-reload state; native dash and BusyBox ash fixtures cover this, already-on edit, normal restore, raw leading zeros and equivalent-off retry. An isolated 25.12.5 guest passed normal restore and refused a committed log=5 edit using the source-overlay helper, retaining the marker and zero staged changes; no package artifact uninstall or installed race injection. Invalid/oversized values fail closed; same-value privileged edits cannot be distinguished. Full surface pass deferred. |
| Shell helpers — unreadable baseline in uninstall (`prerm`) | 2026-12-05 | Scoped delta + host proof | #1416: the extracted prerm and shipped helper under dash and BusyBox ash retain an unreadable regular marker, log the failure, release the lock, and exit successfully; the logger is captured by a test stub. Strict v2 parsing remains covered by host logging tests. No installed-router read-open failure was tested. Full surface pass deferred: this is a narrow open-failure handling change without evidence of a broader class gap. |
| WAN baseline equivalent off masks | 2026-12-05 | Scoped host and native libuci proof | Equivalent off masks retry reload without rewriting; raw current and marker checks still gate retirement, and unset equivalence requires a confirming section read. No installed-router proof; full pass deferred. |
| Shell helpers and frontend — retained WAN baseline | 2026-12-05 | Scoped source + host and native libuci proof | #1433: failed unlink is reported after applied Disable; stale differing off masks fail closed on Enable and uninstall, while equality keeps reload retry. Identity, pending-change, generation and post-reload gates remain. No installed-router proof; full pass deferred. |
| Shell helpers — WAN mask commit gate | 2026-12-07 | Scoped source + host proof | The pre-stage gate rejects a committed mask different from the value used to compute the target, before advancing the generation or staging. Host fixtures cover Enable and Disable with an intervening privileged commit, and reject an omitted expected value; matching-value controls remain in the toggle suite. For an unset mask, the native fixture spends five additional locked UCI calls on identity and two coherent pre-stage views (53 versus the parent's 48); a configured log=2 remains at 48. The package-wide privileged race after this check remains. No ACL or command surface changed; installed-router race proof remains open. Full surface pass deferred for this bounded gate change. |
| Shell helpers — Disable current value | 2026-12-07 | Scoped source + host proof | Failed log reads are checked against a verified zone listing before the no-op path can advance generation, reload, or remove the baseline. Host fixtures cover a configured option unreadable through both routes, a coherent section-read recovery and a verified unset control. No ACL or command surface changed; installed-router read failures remain untested. Full surface pass deferred for this bounded read-handling delta. |
| Shell helpers — already-off Disable retry report | 2026-12-08 | Scoped source + host proof | #1481: after a marker-backed retry reload and the existing baseline-cleanup attempt, a coherent identity-bound read reports `firewall_commit_raced` if the same selected WAN is now on. Host fixtures cover the privileged log=2→3 reload race with successful and failed marker unlink, cleanup failure without a race, and a logged LAN at a reordered anonymous ordinal. A verified on-mask takes precedence over the cleanup notice, and unlink failure remains in syslog. The read is best-effort, outside the lock; no router race injection or guarantee against a later privileged write. Full surface pass deferred for this reporting delta. |
| Shell helpers — **disable baseline retirement** | 2026-10-05 | Scoped source + host coverage + installed 24.10.8 IPK smoke | Successful disable/reload, including already-disabled retries and raced commits, retires the marker only when the fwlive generation is unchanged and UCI reads successfully. Host cases cover cleanup success/failure, pending changes, generation mismatch, raced commit, operator mask edits during reload, the explicit drop sentinel, and the #1177 case where positional zone differs from caller-global `zone`. `scripts/qemu-logging-uninstall-smoke.sh` passed on a fresh OpenWrt 24.10.8 x86_64 QEMU guest with IPK `0.1.51-r1`: the existing enable → uninstall baseline restore passed with pre-existing `log=2`; the added cycle seeded explicit `log=0`, verified enable → disable cleared it and retired the marker, then operator `log=2` commit/reload → uninstall preserved that mask. APK runtime verification was not repeated for this delta; the 2026-10-01 installed IPK/APK evidence above remains historical and unchanged. No ACL or command-surface change. |
| Shell helpers — **UCI commit scope and zone grammar** | 2026-10-01 | Full source + scoped fresh proof | Full source/host fixtures, current UCI grammar and named/anonymous identity rechecked. Installed artifact refuses foreign staging without committing or dropping it. Privileged package-wide commit race remains accepted. |
| Release pipeline — secrets and key handling | 2026-10-01 | Full source + scoped fresh proof | Full source and both storage-format mode tests; full SDK usign/RSA validation plus three-line local signed feed staging with dummy keys. Native opkg/APK signatures and manifest hashes checked. No real keys or live publication. |
| Release pipeline — optional 25.12 runtime index | 2026-12-14 | Scoped host checks and signed synthetic APK transactions | The local stager pins the OpenWrt SDK before mounting the RSA private key read-only in a networkless container. It verifies the signature, the app version trigger, and each read-only input archive's name, version, architecture, and digest against its index record before moving the output into place. Only the public key is copied to the feed. Host APK transactions selected the matching optional companion on x86/64 and ARM64 and upgraded without one on MIPS. Downgrade purged the auto-installed companion, APK rejected the index without the test key, and staging rejected swapped architecture archives. The ordinary APK and legacy IPK signing paths are outside this delta. Real optional package metadata, guest payload activation and public deployment remain unverified. |
| Release pipeline — optional APK recipe revisions | 2026-12-14 | Scoped host checks and signed synthetic APK transactions | Optional staging reads literal package versions and releases from the checked-out app and runtime recipes. The archive checks require both complete revisions and the exact app trigger, including when both runtime architectures agree on a stale revision. Explicit local trials can supply alternate release integers while retaining version enforcement. The public workflow and ordinary feed signing path are outside this change. |
| Release pipeline — optional publish staging and asset inventory | 2026-12-14 | Scoped host and signed synthetic fixtures | The local publish entry reads the checked-out recipe marker before staging. Marked checkouts use the strict revision gate and move the validated 25.12 cell into feed output. The manifest requires both immutable OpenWrt SDK digest receipts and hashes the served APKs. The fixture rejects empty, wrong-repository and malformed ARM receipts. The asset step takes both runtime APKs from the same signed stage, verifies complete inputs before materializing the release asset set, and keeps the stock APK names for noarch downloads. The synthetic fixture uses disposable RSA material and stub legacy signers. Unmarked checkouts retain the legacy publisher path without the optional validator. Public workflow wiring and deployment remain open. |
| Release pipeline — marked optional APK workflow | 2026-12-14 | Workflow dry run and focused host checks | The workflow reads the tagged recipe profile with helpers from the workflow SHA. Marked releases build and recheck both 25.12 targets with the original SDK digest receipts, requiring complete app, runtime and translation artifacts. Asset enumeration uses the validated signed feed. The marked default 25.12 smoke requests only the app and checks the auto-selected runtime revision, architecture and guard. The old tag route retains its default 24.10 smoke and x86 SDK cells. A manual legacy smoke checks the requested cell without an APK runtime assertion. The ARM smoke helper maps the stock guest alias to the signed package architecture and still verifies the installed revision. The fixture exercised both workflow routes and rejected an unknown profile, a changed runtime, a missing translation and missing, stale or wrong-architecture runtime smoke outcomes. The audit covered inline workflow steps and signing-helper sources. Live workflow, production signing and deployment remain pending. |
| Release pipeline — reused SDK Poll runtime outputs | 2026-12-14 | Scoped host SDK matrix and copy-out tests | Builder and output cleanup evict previous Poll runtime archives in both split and older app-only checkouts. An app-only copy-out also removes a stale runtime copied out of a reused SDK volume. Split 25.12 copy-out still requires one fresh runtime. The host fixture simulated both stale copies and a missing fresh runtime. Signing and publication were outside this change. |
| Release pipeline — optional recipe selection | 2026-12-14 | Scoped host checks | The explicit local optional stager requires the selected checkout’s recognized recipe marker and runtime recipe. Unmarked older checkouts select stock, while malformed or symlink markers fail closed. Public workflow selection remains unchanged; signed production deployment and final-head review remain open. |
| Release pipeline — optional SDK timestamps | 2026-12-14 | Scoped host, paired SDK and disposable Q35 | The marked split recipe passes a validated numeric package epoch; unmarked older checkouts keep their previous make invocation. With a common copied-source cutoff the real x86/64 and ARM64 noarch app and translations were byte-identical. A disposable-key signed index selected the real x86 runtime and removed it on downgrade in a networkless Q35 guest. ARM guest installation, production signing and final-head review remain open. |
| Release pipeline — integrated ARM signed package selection | 2026-12-14 | Paired SDK and disposable ARM guest | For exact source d0d8954, byte-identical noarch APKs and per-architecture runtime metadata were checked before disposable-key signing. In a networkless ARM64 guest, official r1 remained without a companion, exact r3 selected the ARM runtime and rollback purged it. See [evidence](../../experiments/ucode-rpcd-poll/package/r3-arm-signed-evidence.md). Poll authorization, active retirement, production signing and physical hardware remain outside this check. |
| Installed Poll — r1/r3 matched resource sample | 2026-12-14 | Disposable Q35 workload | Networkless 96 and 128 MiB one-vCPU guests completed authenticated 50/500/2000-row one- and two-client batches with exact r1 and r3 packages. The [sampled CPU, latency and process memory evidence](../../experiments/ucode-rpcd-poll/package/r3-x86-poll-workload.md) records partial samples, startup retries and the limits of guest RSS accounting. Hardware, other reader workloads and authorization denials remain outside this check. |
| Private LuCI library export — #1665 | 2026-12-18 | Scoped source + host | The exporter maps the committed runtime to `libs/luci-lib-fwlive` after its link check. Fixed package edits preserve the guard paths. The first SDK build omitted the IPK conflict from APK metadata. The recipe now emits a negative versioned dependency for APK and the host fixture evaluates both package formats. The host cut fixture checks the resolver dependency, changed version floor, generated README, library install target with placeholder binaries, private modes, classifier markers, sole executable RPC owner and ACL byte equality. No public recipe, signing path or command input changed. Next: inspect both SDK architectures and exercise the solver and cross-feed transitions in disposable roots. Full audit deferred because this packaging delta exposed no wider class finding or release gate. |
| Private upstream package pair — #1615 | 2026-12-14 | Scoped host, manual review and offline 25.12.5 x86/64 SDK | The [opt-in cut](upstream-openwrt.md#private-native-package-experiment) checks both committed inputs, rejects links and scans each export. SNAPSHOT hook and locale fixtures passed. LuCI master cd08d96 reproduced the native template byte for byte. The SDK used the 128a781 LuCI makefile. In scratch roots with stock APK state and scripts disabled, app-only install selected the resolver and runtime. A plain dependency retained runtime 1-r4. The version floor upgraded it to 1-r5 both for a new app and an r2 app upgrade. A missing runtime blocked installation. Verified the sole 0700 RPC owner, unchanged ACL, matching classifier markers, three target executables and app pre-deinstall restore dispatch in package metadata. Signed x86/64 and ARM64 25.12.5 guests later verified app-only package selection, retention of the required runtime, upgrade, all six installed paths, staged WAN refusal and removal restore. The exported runtime declares the same maintainer as the app for upstream package metadata checks. The optional feed dependency, legacy recipes and grants retain their existing behavior. Upstream package placement and launcher acceptance remain open. |
| Ucode CodeQL CI | 2026-12-14 | Scoped workflow and local released-tool scan | The [ucode check](build-and-test.md#ucode-codeql-checks) uses the pinned codeql-openwrt consumer to verify the released extractor, CLI, locks and query suite. It validates successful extraction and source hashes before accepting the SARIF. The initial v0.1.63 snapshot extracted all 27 projected modules with zero extraction errors or rule results. The workflow runs with read access, strips GitHub tokens from analysis subprocesses and retains coverage and provenance without result locations. Coverage is limited to the committed source projection and pinned rules. |
| WAN reload command source contract | 2026-12-14 | Pinned ucode extraction and source fixtures | Both WAN entry callbacks contain the expected literal argv. A separate query verifies extraction of all six fixture calls. The inventory checks five by file and line and excludes the unrelated module. Evidence covers direct calls named `system` in those two entry modules only. |
| Rules read command source contract | 2026-12-15 | Pinned ucode extraction and source fixtures | The two literal read commands and the direct read-mode `popen` in the Rules helper match their expected same-file shapes. Fixture checks reject changed or indirect command expressions, a reassigned helper parameter, and alternate sink arguments, modes and arity. Cross-language dispatch is covered by the installed smoke. |
| WAN and adaptive state-file open contract | 2026-12-15 | Pinned ucode extraction and source fixtures | Four named `fs.open` sites use exclusive creation with literal `0600`. The two read/write reopens have a separate expected shape. Fixture checks cover alternate modes, permissions, argument counts and bindings. Path identity and lock behavior still rely on runtime evidence. |
| WAN UCI argument contract | 2026-12-15 | Pinned ucode extraction and source fixtures | The inventory verifies six direct mutation and lifecycle call shapes in `direct.uc`, including literal `firewall` package arguments and the `log` option for set and delete. Fixture checks cover other packages, options and receivers and invalid argument shapes. Cursor identity and committed state are checked in the native and installed tests. |
| Poll, Resolver, and Logging Status source contracts | 2026-12-16 | Pinned ucode extraction and source fixtures | The source inventories verify ten shipped sites and 70 fixture results. The Poll inventory checks fixed stage arguments, deadlines, and the spool chain in `poll-owner.uc`. Resolver checks bounded local parsing, a possible local flow from the parse to the first `resolve()` argument, and the PTR source call with its unchanged timeout parameter. Logging Status checks the named cursor and direct firewall reads, and inventories listed named mutations in the reviewed files. Installed and native host tests cover the runtime paths. |
| Poll worker argument contracts | 2026-12-17 | Pinned ucode extraction and source fixtures | The inventory checks seven observations in the guarded compatibility collector and native filter. The fixtures verify 12 observations, including duplicate, changed, and dynamic argument sites. Shadowed names and an unrelated file stay outside the result. The [coverage guide](ucode-rpc-validation.md#ucode-codeql-coverage) records the extraction counts and the installed tests for launcher transfer and worker behavior. |
| Release pipeline — upstream cut export | 2026-10-06 | Scoped source + host coverage | #1185–#1187/#1191: README path rows are checked across malformed and separated table boundaries; only standalone or nested-`var()` color values receive exemptions, while multi-token values and tracker forms elsewhere (including multiline CSS comments) remain rejected. The `css.js` exception is pinned to the one-line JSON-stringified `styleText` emitted by its generator; unsupported shapes fail closed. Mixed-case generated headers are rewritten. The top-level production script rejects an archived symlink before its first rewrite; the regression runs the actual script in a scratch repo and checks the symlink and external Makefile target remain untouched. `tests/fwlive-upstream-cut.test.sh` passed with fresh sibling-checkout scanner results: msgid parity 229/229 and 252 `.pot` refs. The earlier scanner-unavailable claim is superseded; workflow pins, signing code and secret paths were not changed. This is not a full release-pipeline audit. |
| Release pipeline — version pins, fetch pinning and artifact selection | 2026-10-03 | Delta + targeted host tests | #1096 validates dispatch/push tag syntax inline before checkout, checks out `refs/tags/<validated tag>`, and verifies tag commit == HEAD (and push SHA) before `npm ci` or lab dependency installation in both publish and smoke jobs. `tests/release-tag-validation.test.py` executes both jobs' shell guards against disposable Git repos; `actionlint`/`zizmor` pass. No live workflow, signing/publish, or QEMU was run. Current pin/fetch/cache/selection paths and prior #1059/#1090 evidence remain as recorded above. |
| Workflow inputs into `run:` bodies | 2026-10-03 | Delta + host tests | Dispatch values enter shell only through step `env`; tag grammar/control characters are checked before writing step output or `GITHUB_ENV`. Checkout uses the validated step output in `refs/tags/...`; commit/HEAD and push SHA are verified before repository install/scripts. `tests/release-tag-validation.test.py`, actionlint and zizmor pass; no workflow run. The earlier permission/secret/pinning review remains as recorded above. |
| LuCI view (templates / shipped JS) | 2026-10-02 | Scoped UI delta (full source pass 2026-10-01) | #1129 accessible-name behavior passed in the mocked Chromium fixture; prior installed 24.10 evidence remains dated 2026-10-01 and does not cover this change. |
| Package/install surface (Makefiles, prerm, feed layout) | 2026-10-01 | Full source + scoped fresh proof | All current package metadata/hooks/ACL/menu and generated payload modes checked; real artifacts on all three lines inspected. Actual 24.10/25.12 lifecycle checked. #1097 installer preclear defect is resolved in PR #1114, with host negative controls and two actual same-version 24.10.8 IPK reinstall checks; this does not add an APK transition result. |
| #1624 ucode package payload | 2026-12-14 | Scoped host and SDK checks | [SDK job on abdd292](https://github.com/lucas-albers-lz4/fwlive/actions/runs/49475752200/job/152306778418) matched 3, 4 and 11 app modules and 14 runtime modules per architecture. Host fixtures also reject invalid module sets and bytes. See [scope](ucode-rpc-validation.md#package-evidence). |
| #370 package payload | 2026-10-01 | Full source + scoped fresh proof | Fresh 23.05/24.10 IPK and 25.12 APK SDK artifacts inspected, including 14 JS modules, ACL/menu/libexec, modes and lifecycle metadata. Actual APK lifecycle separately checked on 25.12. |
| #370 installed matrix | 2026-10-01 | Full source + scoped fresh proof | Fresh artifact-only current 24.10 IPK/25.12 APK, helper/ACL hashes, real nft/log pipeline and uninstall restore. 24.10 browser and authenticated roles, 25.12 read-only roles checked. No fresh 23.05/armsr/hardware run. |
| Build inputs (`feeds.lock`, `package-lock.json`) | 2026-10-01 | Full source + scoped fresh proof | All current pins/cache ownership/freshness and locked dependencies reassessed; fresh three-cell SDK builds and within-cell reproducibility passed. npm install audit reported no known vulnerabilities at execution time. |
| Dev tooling (`.cursor/mcp.json`) | 2026-10-01 | Full source + scoped fresh proof | Current config contains no MCP servers; repository/developer-tool configs inspected. Host dependencies are separate from shipped router payload. |
| Lab deploy helper (`scripts/agent-build-and-deploy.sh`) | 2026-10-01 | Full source + scoped fresh proof | Full source/default host-key policy and its host regression checked. Insecure SSH remains explicit lab opt-in. No general remote deployment was performed. |
| Lab feed/QEMU lifecycle helpers | 2026-10-01 | Full source + scoped fresh proof | Full source/config/test pass; process/path/transport ownership controls checked. The #1090 staging guard spelling exception is resolved with physical-path normalization and host fixtures; #1095 now uses private invocation-owned mountpoints and source-verified cleanup, covered by host failure/concurrency fixtures. PR #1113 routes corrupt pidfiles through the explicit force backstop and diagnoses start cleanup; exact disposable process fixtures prove target exit and unrelated-process survival. |
| Lab honest-gap smokes | 2026-10-01 | Full source + scoped fresh proof | PR #1119 recognizes denied-open status 66 only for a verified util-linux provider. The checked-in smoke passed on a disposable 24.10.8 IPK guest with util-linux 2.40.2: lookup cap, native denial, held-lock/inode and foreign-staging checks. Host fixtures retain failure controls; BusyBox native denial was separately observed. Full dummy-key sign/verify ran. Arbitrary helper termination unproven. |
| CLASSIFY_SPEC evaluator and codegen | 2026-10-02 | Scoped delta + fresh proof | The prior 2026-10-01 full core/mirror/generator/generated-asset review remains the baseline. #1060/#1067 validate trusted rules at module initialization/build gates and restore AND/OR short-circuiting. #1131 compiles a finite module-local set from those validated keys; direct non-spec `kvHas` calls retain the original uncached behavior. The shipped `normalizePollBatch(2000)` harness reproduced the old `kvHas` body and measured 4,000 RegExp constructions per batch versus 0 after caching (13 total module-init constructions). One same-process timing sample measured 11.60 vs 10.05 ms/batch over 25 batches and is informational only. Host malformed-config, parity, boundary, corpus and syntax tests pass; no installed-router result. KV identifier restrictions do not claim validation of every other static spec string. Logs remain stdin data. |


## Controls in force

| Control | Proof class | Where |
|---------|-------------|-------|
| Sessions never receive `ubus log.*` | `host` | `tests/fwlive-rpcd-security.test.js` |
| Authenticated grant/read-only/no-grant sessions enforce six-method ACL and omit `log.read` | `host + lab` | Fresh current-artifact 24.10 grant allows six, no-grant denies six, read-only allows four and denies two; log.read denied. 25.12 read-only/no-grant checks passed. Temporary rpcd changes restored and hashes verified, 2026-10-01. |
| Lab `.ipk` deploy keeps SSH host-key verification unless explicitly opted in | `manual` | `scripts/agent-build-and-deploy.sh` — default empty `SSH_OPTS`; `ALLOW_INSECURE_SSH=1` or `--lab-only` required for `StrictHostKeyChecking=no` (#261) |
| Read and write ACL scopes stay separate | `host` | `tests/fwlive-rpcd-security.test.js` `testAclMethodParity` |
| Caller line count validated and clamped | `host` | rpcd `__selftest` |
| Poll line-count clamp rejects over-long digit strings before numeric compare (no silenced `test` overflow) and maps `0`→50 | `host` | rpcd `poll_clamp_lines` helper + `__selftest` (over-long, zero, 2001, 500) — defence-in-depth for read-ACL reachable `poll` |
| Addresses shape-validated before `nslookup` | `host` | rpcd `__selftest`, incl. a literal `$(reboot)` token |
| Missing `nslookup` surfaces `error:no_resolver` (not silent empty names) | `host` | `tests/fwlive-rules-map.test.js` `testResolveNslookup` |
| `json_escape` is defined in `fwlive-logging.sh` (prerm standalone) | `host` | `tests/fwlive-logging.test.sh` type check; rpcd `__selftest` |
| Anonymous and named UCI rule names are mapped without word-splitting; missing UCI/name is non-fatal | `host` | `tests/fwlive-rules-map.test.js` `testUciStreamMergeAndCollision` covers named-section lookup and first-wins merge; `testUciWhitespaceNames` covers whitespace filtering |
| `jsonfilter` declared; missing filter exits non-zero with `error` | `host` | Makefile `LUCI_DEPENDS`; `tests/fwlive-shell-filter.test.js` `runMissingJsonfilter` |
| Generated classifier asset is required; missing asset exits non-zero with `classifier_missing` instead of silently filtering everything out | `host` | `tests/fwlive-shell-filter.test.js` `runMissingClassifier`; codegen freshness covers the `.awk` asset |
| GitHub Release normal-path body is the CHANGELOG section; missing-section fallback is `--generate-notes` with a loud warning (body may be sparse — fold before tagging) | `host` | `feed_publish_release_notes_file` in `scripts/lib/feed-publish.sh`; `tests/feed-publish-release-assets.test.sh` notes assertions; `publish_new` warn on fallback |
| JSON filter unescapes libubox string escapes (`\b` `\f` `\n` `\r` `\t` `\u00XX`) before classify | `host + lab` | `tests/fwlive-shell-filter.test.js` `runJsonGetMsgEscapes` / `runJsonParity`; actual guest jsonfilter used for selected host fixtures via SSH, plus native installed nft/log pipeline on 24.10/25.12, 2026-10-01. |
| JSON string content escaped per RFC 8259 | `host` | rpcd `__selftest` |
| WAN log toggles serialize, bound lock acquisition, and do not roll back a later fwlive intent after an ABA | `host + formal` | `tests/fwlive-logging-lock.test.sh` (Part A flock canary; Part B concurrent serial-outcome sweep plus ownership-at-commit: the UCI stub fails `set`/`commit` unless exclusive `flock` is still held), `tests/fwlive-logging.test.sh`, `scripts/formal-tlc.sh` |
| Reload failure rolls back the UCI write; restore returns non-zero if `uci set`/`uci delete` never staged | `host` | `tests/fwlive-logging.test.sh` |
| `resolve` stops starting additional lookups when its elapsed budget is reached; in-progress lookups have no fwlive deadline | `host + manual` | Budget admission tests in `tests/fwlive-rpcd-security.test.js`; direct-execution source inspection. No whole-call duration or descendant-cleanup guarantee |
| `poll` requests a five-second ubus invocation reply timeout after object lookup; a nonzero reply path maps to `log_read_failed` and does not clear adaptive load state | `host + manual` | `tests/fwlive-rpcd-security.test.js` `testPollUbusFailure` asserts argv/error path (plumbing only) and `testAdaptiveHotSurvivesFailedPoll` covers retained hot state; the exact ubus source revisions pinned by OpenWrt 23.05/24.10/25.12 pass this timeout to `ubus_invoke`. No native stalled-service integration test; lookup, connection and remote cancellation are outside this bound |
| Missing jshn library is `jshn_lib_missing` for poll (syslog) and resolve (JSON), distinct from parse failure `invalid_input`; resolve pairs ignore rules-map caps, still emit NXDOMAIN `""`, and treat a PTR longer than `RESOLVE_NAME_MAX` (253) as no name, bounding the reply at `RESOLVE_MAX` names | `host` | `tests/fwlive-rpcd-security.test.js` `testResolveJshnLibraryMissing`, `testResolveNxdomainEmptyName`, `testResolveBoundsNameLength`, `testPollLinesJshnCauses` |
| `poll` bounded by `POLL_LINES_MAX` | `host` | rpcd `__selftest` (clamp helper tested without jshn) |
| Rules map temp file created only via `mktemp` (`_fwlive_mktemp`, fixed `/tmp` after a sticky-dir check, `TMPDIR` NOT honoured, no `rm`+reuse) with graceful degradation; accumulation via redirect keeps global first-wins dedup | `host` | `tests/fwlive-rules-map.test.js` production-path stubs under `dash` (and `busybox sh` when BusyBox honours PATH); `testNoMktempGracefulDegradation`; `testTmpDirSticky` |
| Rules map has no predictable-path write (no `$$` fallback); `>` follows a symlink if one is there, so safety is the unpredictable mktemp name plus a verified sticky `/tmp` | `host` | `tests/fwlive-rules-map.test.js` `testNoMktempGracefulDegradation` (mktemp shadowed, a unique fixture prefix asserts no new test-scoped temp file of any content; would catch a predictable `$$` fallback); `testTmpDirSticky` |
| Rules map emits each key at most once (global first-wins in `map_add`, plus slug==raw skip) | `host` | same test — raw JSON duplicate-key assertion |
| `/tmp` used for ruleset dumps is a real directory with the sticky bit (fail closed; POSIX `[ -k ]`, no `stat`) | `host` | `_fwlive_tmp_dir_ok`; `tests/fwlive-rules-map.test.js` `testTmpDirSticky` |
| Every examined shipped `E()` string child is array-wrapped | `host + manual` | Recording rendering harness, AST gate and full dynamic-child source sweep; supported pinned LuCI semantics rechecked 2026-10-01. Representative hostile rendering assertions are not exhaustive flow proof. |
| Actions SHA-pinned, including the step receiving `FEED_DEPLOY_KEY` | `manual` | All seven distinct pins resolved in owning repositories, 2026-10-01. Six comment tag refs match; dependency-review pin matches exact v4.9.0 (v4 is its family comment). `peaceiris/actions-gh-pages` pin matches v4.1.0. Recheck before each release (#178). |
| SDK repository digest required before secret mounts | Partial, host and manual | `tests/sdk-matrix-digests.test.sh` covers the qualified pin and records the image-ID-only fallback. The 2026-12-02 host probe confirmed that signing callers can proceed with a mutable tag on fallback. A fail-closed mount regression is pending. |
| Signing-secret containers have no network | `host` | `docker run --network none` on validate usign check and opkg/apk sign steps (Compose v2 has no `--network` on `compose run`); same test |
| Signing secrets stay 0600 through validate-feed-keys rewrite prefix (decode/normalize/chmod) | `host + manual` | Host rewrite-prefix tests plus full SDK usign/RSA validate and local signed-feed staging with dummy keys on 2026-10-01. Real keys and live publication were not exercised. |
| `ipkg-make-index.sh` pinned to a commit SHA and sha256-verified | `manual` | `feed_publish_ipkg_index_script` |
| Only public keys reach `feed-staging/`; both opkg and apk public keys are required | `host` | `feed_publish_copy_keys`; `tests/feed-publish-copy-keys.test.sh` |
| Packages index filtering has no `\|\| true` on either host or SDK path; both paths abort before compression/signing on grep I/O failure | `host + manual` | `tests/feed-publish-copy-keys.test.sh` retains source-shape assertions and injects nonempty partial-output grep failure into the production host helper and SDK staging helper. For the SDK path, a Docker shim captures and executes the production `sh -ec` payload with only fixed `/feed` paths mapped to temporary host paths; both failure cases assert nonzero status and no gzip/usign invocation. The SDK shim does not establish container isolation or real SDK/signature behavior. |
| Publish staging guard normalizes physical paths before protected-path and allowlist checks | `host` | `feed_publish_assert_staging_clearable`; read-only guard fixtures cover depth-one home, repeated separators, root, repository, symlinks and absent allowed targets (#1090, PR #1111). No protected path is cleared; privileged path replacement races remain outside this proof. |
| Signing secrets are mode 0600 | `host` | `tests/feed-keys-mode.test.sh` — both storage formats under umask 022 |
| Fetched build helpers verified before execution | `host` | `tests/fetch-pin-gate.test.sh` — usign commit-pinned; `get-sdk.sh` sha256-verified |
| Publish job is bound to Environment `feed-publish` | `manual` | Workflow binding and current API inspected 2026-10-01: no protection rules configured. This does not establish required approval or scope repository signing secrets. |
| Checkout never writes GITHUB_TOKEN into `.git/config` | `host` | `persist-credentials: false` on every checkout in `publish-packages.yml` (workspace is bind-mounted into SDK) and `fwlive-test.yml`; `tests/ci-workflow-pins.test.sh` |
| Publish `build-publish` lint gate runs under Node 22 | `host` | digest-pinned `actions/setup-node` before `validate-baseline.sh`; `tests/ci-workflow-pins.test.sh` |
| Dispatch/push release tag shape validated inline before checkout; checkout is explicitly `refs/tags/<validated tag>` and tag commit must equal HEAD (and push SHA); checks precede `npm ci` and lab dependency installation | `host` | Both release jobs in `.github/workflows/publish-packages.yml`; `tests/release-tag-validation.test.py` executes dispatch/push, malformed/control input, lightweight/annotated tags, branch collision, missing/non-commit tag, wrong HEAD and wrong push SHA fixtures. No GitHub Actions execution observed |
| SDK feed cache key is exact (no `restore-keys` prefix fallback) | `manual` | same workflow — stale feed pins cannot be restored on cache miss |
| SDK cache dirs owned by buildbot (1000:1000), owner-write + group/other read-traverse; enforced fail-closed pre-build (skipped only when CI pre-chowned both trees, roots AND nested entries; scan errors fail closed) | `host` | `tests/sdk-matrix-cache-owner.test.sh` — #208 (v0.1.36 chown regression) |
| WAN toggle changes only the zone `log` bit | `host` | `tests/fwlive-logging.test.sh` — pending-delta refuse; named + anonymous zone lookup |
| WAN-zone lookup accepts exact `name=wan` or effective `network=wan`/`wan6`, preserves config order, and reports discovered zone names when no supported zone matches | `host` | `tests/fwlive-logging.test.sh` #373 scalar/list/renamed/duplicate/wan6/omitted-name/no-match fixtures; `logging_status.wan_zone_candidates`; LuCI empty-state and toolbar candidate text-node harness; qemu helpers consume `logging_status.wan_zone` |
| WAN zone identity for staged `uci changes` uses canonical cfg ids (`uci -X`), not class-match on `name=wan` | `host` | `uci_canonical_firewall_section` + `wan_firewall_zone_same`; B-1 duplicate-wan foreign `.log` stays foreign (`tests/fwlive-logging.test.sh`) |
| Post-stage WAN `log` cleanup is option-scoped and ambiguity fails closed | `host + QEMU lab (24.10.8, 25.12.5)` | The commit gate requires exactly one expected canonical `firewall.<zone>.log` delta; cleanup reverts only that uniquely attributable option and reports UCI revert failure. Host tests cover scalar/list ambiguity and foreign-delta preservation. `scripts/qemu-uci-stage-revert-smoke.sh` passed on isolated x86 QEMU guests running OpenWrt 24.10.8 and 25.12.5 after copying this PR's helper into the guest; it covers set and delete cleanup, list deltas, and ambiguous same-option preservation. This validates UCI behavior, not full package installation on both versions. Package build/install on 24.10.8 is recorded separately in #1214. The final read-to-revert race is an accepted residual per #1224; libuci's internal flock protects its rewrite, not the helper's preceding comparison. |
| WAN marker compatibility across opkg transitions (#1505) | 2026-12-13, disposable Q35 guests | Two runs each on 23.05.5 and 24.10.8 preserved staged and clean state across upgrade and downgrade. Each removal hook restored the other revision’s baseline. Forced reinstall restored the mask on both 24.10.8 and 23.05.5. The 23.05 guest used 0.1.60 for version changes and checked the two 0.1.61 builds separately by installed helper hash. |
| WAN marker compatibility across APK transitions (#1505) | 2026-12-13, disposable OpenWrt 25.12.5 Q35 | [Installed APK transitions](../../experiments/wan-contract/README.md#installed-apk-transitions-1505) preserved an unrelated staged edit across upgrade, reinstall and downgrade. The r1 and r2 removal hooks each restored both revisions’ saved baselines. This run covers the shell writer on 25.12.5. The preceding row records separate opkg runs. Packet behavior remains outside these tests. |
| Same-zone uninstall restoration of the saved WAN `log` baseline | Historical host and lab evidence, 2026-10-01 | The 24.10 IPK and 25.12 APK tests covered same-zone restore. The legacy marker lacked zone identity. The December 2 change for [#1402](https://github.com/lucas-albers-lz4/fwlive/issues/1402) introduced the zone-bound v2 marker. PR #1114 covered the installer-order repair for #1097 on same-version IPK reinstall. The separate APK transition results above cover r1 and r2 on 25.12.5. |
| The WAN logging lock cannot be held by an unprivileged user | `host + lab` | `tests/fwlive-logging-lock.test.sh` Part D — create+tighten to 0600; installed artifact denied native unprivileged open (rc 66), 2026-10-01; original helper status expectation remains #1098. |
| Lock path rejects symlinks before truncate/chmod/chown | `host` | `tests/fwlive-logging-lock.test.sh` Part E — #204 |
| Production lock dir check works without `stat -c` (BusyBox `STAT=n`) | `host` | `wan_log_lock_dir_safe`: `[ -O ]` + `find -prune -perm`; Part F shadows `stat` |
| Rules map prefers `!fw4:` labels over earlier cosmetics for the same prefix (UCI still first-wins) | `host` | labeled-then-unlabeled passes; `tests/fwlive-rules-map.test.js` `testFw4LabeledBeatsCosmetic` |
| Rules map key cap and complete reply byte cap (labels + targets + envelope) remain enforced after direct `nft list ruleset`; dump duration is unbounded | `host + manual` | `testRulesMapKeyBound`, `testRulesMapByteBound`, `testRulesReplyByteBoundWithTargets` (2026-10-16); direct-execution source inspection |
| mktemp-skip on rules map surfaces `error:mktemp_failed` | `host` | `testNoMktempGracefulDegradation` |
| `rules` dump failure surfaces `error:no_backend`, never a silent empty map | `host` | `tests/fwlive-rpcd-security.test.js` `testRulesNftDumpFailure` |
| `rules` is nft-only: missing nft or a failed detect dump is `unknown`/`no_backend`; `iptables-save` on PATH is not invoked | `host` | same file `testRulesNoBackend` / `testRulesNoIptablesFallback` |
| Dead `logd` on `poll` returns `error:log_read_failed`, not an empty table | `host` | same file `testPollUbusFailure` |
| Adaptive poll cap always on; no UCI; disable only via `FWLIVE_ADAPTIVE=0` or sentinel next to state under `/var/run` (not world-writable `/tmp`) | `host` | `tests/fwlive-adaptive-cap.test.sh`; reply carries `adaptive` |
| Adaptive poll replies add `effective_limit` only for successful adaptive responses; all six filter/read error paths omit it and preserve accurate `messages_received` without duplicate keys | `host` | `fwlive_adaptive_merge_reply` success flag; `tests/fwlive-adaptive-cap.test.sh`; `tests/fwlive-rpcd-security.test.js` |
| Non-zero filter stdout is kept only as a complete shipped error object; truncated bodies become `error:filter_failed` valid JSON | `host` | `fetch_firewall_logs` allow-list; `tests/fwlive-rpcd-security.test.js` `testPollTruncatedFilterBodyIsFilterFailed`; `tests/fwlive-adaptive-cap.test.sh` truncated merge_reply vectors |
| Untrusted rules-map prefix/name strings use `printf '%s\\n'`; `-n`/`-E` unlabeled prefixes stay hints | `host` | nft prepared slug in `nft_dump_fields`; `tests/fwlive-rules-map.test.js` `testDashFlagUnlabeledPrefix`; rpcd selftest |
| `resolve` wall-clock budget uses `/proc/uptime` centiseconds; a backward `date` step cannot stretch the loop | `host` | `fwlive_adaptive_clock_cs`; `tests/fwlive-rpcd-security.test.js` `testResolveBudgetIgnoresDateJump` |
| Adaptive state at `/var/run/fwlive-state.json` — owner/dir check once per record before the lock, atomic rename, non-blocking `flock -n` on sibling `.lock` (fail-open only when `flock` is missing or the lock is busy; fail-closed when the directory check fails or the lock cannot be created, opened, or is not a regular writable file; release by closing fd; busy ⇒ last-writer-wins; lock created 0600), never `source`/`eval` | `host` | `tests/fwlive-adaptive-cap.test.sh`; lock only around short update, never across ubus/filter |
| Hot shed surfaces `shed` + `truncated`; `resolve` returns `disabled:load` when previous poll was hot; failed `log.read` or filter/classifier output does not clear prior bucket; a healthy sample probes upward and a still-hot sample holds the previous limit capped at the hot floor, with no poll-spacing window | `host` | `tests/fwlive-rpcd-security.test.js` `testAdaptiveHotSurvivesFailedPoll` / `testAdaptiveHotSurvivesFilterFailures`; `tests/fwlive-adaptive-cap.test.sh`; `tests/fwlive-adaptive-trajectory.test.sh` |
| Forwarding-SLO lab topology owns only `fwlive-slo-*` network namespaces, bridges, TAPs, and veths; teardown validates the prefix before removing them; setup rollback is prefix-scoped; no shipped surface or runtime ACL is changed | `host + manual` | `scripts/qemu-forwarding-slo-net.sh` / `scripts/lib/qemu-forwarding-slo-net.sh`; static shell checks cover names/MAC/model and manual lab verification covers setup/rollback/teardown in #344 |
| Forwarding-SLO guest helper resolves a unique interface by caller-supplied MAC, snapshots/restores test-link and IPv4-forwarding state, uses fixed temporary forwarding/logging rule comments, validates all four rules, validates rule handles as digits during cleanup, and changes no shipped package or ACL | `host + manual` | `scripts/qemu-forwarding-slo-guest.sh`; shell syntax/ShellCheck plus manual armsr/x86 verification in #344 |
| Forwarding-SLO traffic probe requires root-owned named namespaces, validates positive bounded duration/count/stream inputs and a safe label, treats `--bitrate` as aggregate across streams, uses an absolute `iperf3` path, verifies protected temporary-parent ownership, emits raw iperf/ping artifacts for valid and invalid samples, and exits on HUP/INT/TERM after marking an in-progress sample stopped and reaping owned client/server/ping processes | `host + manual` | `scripts/qemu-forwarding-slo-traffic.sh`; ShellCheck and stubbed traffic tests cover aggregate stream-rate calculation, retained raw output, group and helper-only cancellation, cancellation before PID capture, and pre-start marker absence. The owned client timeout wraps Bash timing around the full iperf process. A delayed-wait fixture retains the measurement after client exit, and a real two-stream loopback run verifies CPU timing and process cleanup. Routed qualification remains manual |
| Forwarding-SLO snapshot helper is read-only and records host/guest `/proc` counters, console policy, queue/offload and affinity metadata; it reports console-file byte deltas only when the selected capture is readable and distinguishes dmesg ring occupancy from emitted volume | `host + manual` | `scripts/qemu-forwarding-slo-snapshot.sh`, `tests/lib/fwlive-forwarding-slo-telemetry.mjs`; ShellCheck and synthetic counter-delta tests; lab measurement validates actual host/guest fields |
| Forwarding-SLO paired runner scopes and restores the adaptive sentinel, uses a separate local Playwright worker with traffic-bound marker-file IPC, records response-side details from existing polls without starting another poller, tracks requests through drain, and atomically publishes caller-selected reports with raw traffic and telemetry | `host + manual` | `scripts/qemu-forwarding-slo-run.sh`, `tests/fwlive-forwarding-slo-viewer.mjs`, `tests/lib/fwlive-forwarding-slo-viewer.mjs`, `tests/lib/fwlive-forwarding-slo-report.mjs`; ShellCheck, Node behavior tests and stubbed traffic checks, plus manual paired runs |
| Adaptive poll reply carries accurate `messages_received` (all entries enumerated by `jsonfilter`, before firewall classification); failed reads fall back to `0` | `host` | `tests/fwlive-shell-filter.test.js`, `tests/fwlive-rpcd-security.test.js`, and adaptive merge test |
| Adaptive summary is same-pass, top-of-shown-sample data; values are JSON-escaped and bounded to ≤1 KiB, and adaptive-off omits it | `host` | `tests/fwlive-shell-filter.test.js` `runSummaryContract`; generated classifier + rpcd gate |
| Layer 2 client backoff: visibility pause, RTT cadence, adaptive/shed banners; active summary follows each successful poll and three fast replies restore rows; resolve honors `disabled:load` with a 60s retry cooldown | `host` | `tests/fwlive-view-layer2-backoff.test.js`; banners and summary via `textContent` only |
| Weak-device row rendering is capped at 250 rows while stronger devices retain the selected Limit; cap notice is text-only and uses the server's strict boolean | `host` | `tests/fwlive-view-layer2-backoff.test.js` `testWeakDeviceDisplayCap`; browser matrix in #339 |
| Auto/Manual fetch-budget values are validated against a bounded client option set; poll and resolve pass declared positional address arrays; URL/localStorage state does not widen ACLs and budget/effective-limit status uses text nodes | `host` | `tests/fwlive-view-fetch-budget.test.js`; host/browser RPC adapters map declared positional values to named wire fields; source-to-POT/i18n gates; `view/status/fwlive.js` |
| Empty filter output on `poll` returns `error:filter_empty` | `manual` | Source inspection of the guard in `fetch_firewall_logs`; the shipped filter normally prints `{"log":[…]}`. No fault-injection test drives a zero-exit empty filter through the production rpcd entry point, so this is not `host` proof. Promote only with a focused test of that path. |
| `resolve` without `jshn` / with malformed input returns `error:jshn_missing` / `error:invalid_input` | `host` | same file `testResolveJshnMissing`; `invalid_input` runs only where `jshn` exists (skips on stock hosts). UI keeps the full resolve reply (no `expect` unwrap) so `disabled:load` / `error` siblings reach the view (#306 Layer 2). |
| `logging_status` always returns the full 10-key shape; failures travel as `blockers`/`warnings` with `ready:false`, never a silent empty object | `host` | same file `testLoggingStatusNeverSilent`; #378 `legacy_iptables_detected` warning uses fixtureable procfs table-name probes and remains diagnostic-only |
| `nf_log` readiness is backend-aware and family-aware: empty/`NONE` selectors block a present family, while an independently unavailable IPv6 family is effective-ready | `host` | `tests/fwlive-logging.test.sh` #371 backend matrix through status/enable, `/proc/net/if_inet6` fixtures, dual-ready and IPv4-`NONE` gates; enable asserts `ok:true` on a stubbed lock. #384 QEMU device check on 24.10.8 / 25.12.5 (lab note below); proof class stays `host` for the fixtures |
| `logging_status.weak_device` is a read-only procfs-derived boolean (`MemTotal < 256 MiB` or one processor); unavailable/malformed procfs fails closed to `false` | `host` | `tests/fwlive-logging.test.sh` fixture threshold cases + `tests/fwlive-rpcd-security.test.js` shape/type assertion |
| `enable/disable_wan_logging` with no WAN zone return `error:no_wan_zone` before touching the lock | `host` | same file `testToggleNoWanZone` (asserts lock file untouched) |
| Unknown rpcd method returns `error` with a non-zero exit | `host` | same file `testUnknownMethod` |
| Read helpers execute independently of timeout provider presence; no provider-specific diagnostics | `host` | Direct-execution backend tests, logging/view tests, and package dependency fixtures (#1053); actual artifact/guest validation recorded below |
| Rules-map truncation and lookup errors remain independent; the concise backend warning and conditional Details preserve the live counter / paused class and retained-map state | `host + lab` | `tests/fwlive-rules-map.test.js`, `tests/fwlive-rpcd-security.test.js`, `tests/fwlive-view-rules-diagnostics.test.js`, mocked view smoke; installed UI evidence: [#1038](../evidence/issue-1038-2026-09-29.md). Lab combined states are injected, not installed fault proof |
| `resolveRuleLabel` reads only own string `rulesMap` keys; prototype names fall back to `formatRuleLabel` | `host` | `tests/fwlive-view-poll-error.test.js` `testConstructorHintDoesNotPaintObjectSource` |
| URL-hash filter restore uses `setFilterFieldValue` so unlisted SELECT values stay selected | `host` | `tests/fwlive-chips-hash.test.js` `testApplyHashUnlistedActionStaysSelected` |

| Filter temp directory | host | Real, non-symlink, sticky dump directory is required before root writes; tests exercise non-sticky fixtures under dash and BusyBox ash, while production passes /tmp |

## Open findings

| ID | Severity | Issue | Summary |
|----|----------|-------|---------|
| Private-2026-10-01 | Low | Maintainer private draft reporting | Independently validated finding; details and advisory identifier retained privately pending review. |

## Verified findings (closed in this ledger)

| ID | Severity | Issue | Summary | Verified |
|----|----------|-------|---------|----------|
| #1398 | Low | [SDK pin fallback](https://github.com/lucas-albers-lz4/fwlive/issues/1398) | Require a repository digest before any SDK secret mount | Issue closed; #1408 is recorded in the release-pipeline coverage row above. |
| #1096 | Low | [Issue](https://github.com/lucas-albers-lz4/fwlive/issues/1096) | Validate the release tag before checkout and repository installation | PR #1167 merged; tracker closed as completed. Tag validation host tests passed again on 2026-12-02. |
| #1095 | Medium | [Issue](https://github.com/lucas-albers-lz4/fwlive/issues/1095) | Private acquired mounts checked against their owned loop source before cleanup | 2026-10-01 — stubbed host failure/concurrency fixtures, PR #1112; privileged mount races excluded |
| #1090 | Medium | [Issue](https://github.com/lucas-albers-lz4/fwlive/issues/1090) | Protected staging paths compared after physical-path normalization | 2026-10-01 — read-only host guard fixtures, PR #1111; privileged path replacement excluded |
| #1066 | Low | [Issue](https://github.com/lucas-albers-lz4/fwlive/issues/1066) | Existing non-regular logging locks rejected before append; normal creation and inode retained | 2026-10-01 — scoped dash/BusyBox host fixtures, PR #1106; privileged races excluded |
| B-1 | Low | `wan_firewall_zone_same` class-matched any `name=wan` zone | Canonical `uci -X` cfg id compare; duplicate wan `.log` stays foreign | 2026-09-03 — multi-model audit |
| [#204](https://github.com/lucas-albers-lz4/fwlive/issues/204) | Low | Predictable lock path opened O_TRUNC without symlink check | Lock under `/etc/fwlive/`; `acquire_wan_log_lock` rejects `-L` before create/tighten/open; Part E | 2026-08-23 — security-audit PR |
| [#205](https://github.com/lucas-albers-lz4/fwlive/issues/205) | Low | Unpinned `@playwright/mcp@latest` in `.cursor/mcp.json` | MCP entry removed; tests use pinned `playwright@1.60.0` | 2026-08-23 — security-audit PR |
| [#190](https://github.com/lucas-albers-lz4/fwlive/issues/190) | Low | `is_resolvable_address` hostname-shaped tokens | Strict IPv4/IPv6 validation + selftest cases | merged 2026-08-21 |
| [#191](https://github.com/lucas-albers-lz4/fwlive/issues/191) | Low | `uci commit firewall` foreign-delta sweep | Pre/post-stage gates + post-commit verification; residual window documented | merged 2026-08-23 |


## Accepted residuals

Known, judged acceptable. Reopen only with new evidence.

| Residual | Why accepted |
|----------|--------------|
| Adaptive state recording can silently skip an unusable lock | [#1068](https://github.com/lucas-albers-lz4/fwlive/issues/1068) was closed as not planned. The helper skips the write and retains the previous state; a logging diagnostic remains optional hardening. |
| Any local UID can inject syslog lines that pass the firewall classifier | `logd` chmods its socket 0666 upstream (ubox `log/syslog.c`). Not fixable from this package; the consequence is forged rows in the view, and every field is already rendered as text |
| `/proc/uptime` unreadable during `resolve` prints 0 elapsed, so the budget admission check never trips | `RESOLVE_MAX` still caps lookup count, but each direct lookup can stall indefinitely regardless of clock availability. No duration bound is claimed |
| Direct read helpers may outlive rpcd requests and retain processes/pipes | Maintainer accepted this in #980/#1053 in exchange for simpler code and no GNU timeout dependency. `ubus -t 5` bounds the client wait for `log.read` after object lookup, but does not bound lookup/connection setup or cancel a remote method already running. The filter, nft and nslookup helpers have no fwlive deadline or descendant cleanup; stock rpcd kills only the plugin process (configured 30 seconds). Direct CLI calls to those helpers can stall indefinitely. Adaptive polling cannot cancel an in-progress RPC; real user reliability reports are the trigger to reconsider containment |
| A LuCI admin session is root-equivalent | Structural to LuCI. It is the reason script execution on this page is treated as a root compromise, not a lesser bug |
| `uci commit firewall` is package-wide ([#191](https://github.com/lucas-albers-lz4/fwlive/issues/191) residual) | OpenWrt has no option-scoped commit. Pre/post-stage gates refuse when foreign staging is visible. A second privileged writer can still stage in the short interval before commit and publish those changes in the same `uci commit` — two root processes publishing each other's already-staged work. Unprivileged staging is blocked by libuci dir modes. Reopen only with an unprivileged or cross-session path. |
| Option-scoped `uci revert` may remove a same-option delta staged by a non-cooperating root writer after fwlive's final read ([#1224](https://github.com/lucas-albers-lz4/fwlive/issues/1224)) | libuci's per-operation exclusive `flock` makes the delta rewrite internally consistent but does not compare against fwlive's snapshot. `uci_revert` removes all tuples for the selected section/option; the narrow read-to-lock race cannot be closed through a supported CLI/API. Accepted because cleanup prevents fwlive's own orphaned stage, does not commit the competing edit, and preserves unrelated options. Revisit if UCI provides conditional revert or writers can be coordinated. |
| `feed_publish_ensure_usign` leaves its build dir for the process lifetime | `PATH` points into it and `usign` is called later; the name is unpredictable per invocation, and `/tmp` is reaped on reboot |

## What this pass could not prove

Fresh proof and remaining gaps as of 2026-10-01. Earlier gap/deferral notes are
historical; completed seams below do not imply a complete release/hardware sign-off.

| Property | Current status | Next proof / limit |
|----------|----------------|--------------------|
| Arbitrary read-helper termination, loaded-router scheduling, blackhole DNS and descendant cleanup | Accepted residual; no whole-call bound established. Native ubus wait starts after lookup and does not cancel remote work | Revisit with real reliability reports or a requirement for tighter containment; finite models and successful smoke do not prove it |
| Installed held-lock refusal and foreign-staging preservation | Repaired artifact-only 24.10.8 same-version IPK installs and the checked-in security-gap smoke passed with util-linux 2.40.2 (PR #1119) | New proof is scoped to this disposable guest; APK transition and arbitrary helper termination remain unproven |
| Signing rewrite and local signatures | Full SDK usign/RSA validate and local three-line opkg/APK signed staging passed with dummy keys; signature/hash/public-key rechecks passed | Real signing keys, live workflow and deployment were not exercised |
| Current baseline installed matrix | Fresh 24.10 IPK and 25.12 APK hashes, native pipeline, ACL roles and uninstall proof; 24.10 installed browser | No fresh 23.05 installed guest, armsr, hardware, forwarding load soak, exhaustive theme/browser matrix or APK version-changing upgrade was run |
| Native jsonfilter fixture semantics | Selected filter/parity/corpus fixtures passed using actual 24.10 guest jsonfilter via bounded SSH | Hybrid dependency evidence; full native pipeline separately passed on 24.10/25.12, not every fixture on every platform |
| Grep I/O failure in the host and SDK opkg index paths | Host helper and SDK staging helper: partial-output fault injection returns nonzero before gzip/usign; SDK test executes the captured production shell payload through a host Docker shim | The shim does not prove Docker isolation, real SDK tool behavior, or signatures; use a real disposable SDK/container run if those properties need evidence |
| Universal log-producer/reply byte bounds | Pinned user-socket line cap inspected; client relies on backend count/producer semantics | No universal kernel/udebug/all-platform producer proof or independent frontend byte cap claimed |

## Review procedure

The *how* lives in
[`.cursor/skills/security-audit/SKILL.md`](../../.cursor/skills/security-audit/SKILL.md)
(including § Multi-model pass for gaps → delta → gated full pass).
This section covers only what a pass owes this file.

A pass is not finished until it has:

1. Updated the coverage map dates for every surface it actually looked at — and
   left the others alone. A date that means "someone glanced at it" is worse
   than a stale one.
2. Given every new control a proof class, and downgraded any existing control
   whose proof it could not locate.
3. Filed each finding as its own issue at implementable quality — mechanism,
   location, blast radius, fix sketch, re-verification — and linked it here.
4. Recorded its non-findings. A surface examined and found clean is a result;
   without it the next pass pays for the same reading twice.
5. Corrected any claim it falsified, in the document that **owns** the claim,
   in the same PR. A ledger that contradicts `security-model.md` is worse than
   either one alone.

A feature PR touching the rpcd plugin, the ACL, the shell helpers, or the
release pipeline updates this file in the same PR.

## Rules this repo adopted after being bitten

Each earned by a real finding. They are cheap to apply and they generalize past
the specific bug.

### 1. A control that names a file mode needs a `stat` assertion

Reading `chmod 600` proves the call exists, not that the mode survives to the
end of the function. S1 sat behind a literal `chmod 600` that a later `mv`
undid, and it was on the Known-good list. If a control says "0600", a test says
`stat -c %a`.

### 2. Fix the class, not the site

S2 exists because [#131](https://github.com/lucas-albers-lz4/fwlive/issues/131)
pinned one fetched helper and left its neighbour — twenty lines apart in the
same file — unpinned. When a finding is an instance of a pattern, grep for the
pattern before closing it, and record the sweep in the issue.

### 3. Ask the platform; never re-implement its grammar

S4's zone lookup and the parser divergence in the sibling repo
([usrmanage#108](https://github.com/lucas-albers-lz4/usrmanage/issues/108)) are
the same bug: an ad-hoc regex over a platform format, narrower than the real
parser, deciding something that matters. Call `uci`/`nslookup`/`fw4`, or fail
closed on input the pattern cannot fully model.

### 4. Verify against upstream source, not against our own documentation

Every 2026-08-12 finding came from checking OpenWrt sources — `rpcd/uci.c` for
per-session save directories, `uci.h` for `UCI_DIRMODE`, `flock(2)` for locking
on read-only descriptors. Two of them also *reduced* a severity we would
otherwise have overstated. Our docs are a summary of a past reading; upstream is
the fact.

## Audit history

### 2026-10-03 — #1096 release-tag validation ordering

Both `build-publish` and `smoke-from-feed` now validate the dispatch input (or
push tag ref) in an inline step before checkout, using the strict
`vMAJOR.MINOR.PATCH` grammar and control-character rejection. Checkout receives
only `refs/tags/<validated tag>` via a validated step output. A pre-install
check requires that ref to peel to a commit equal to `HEAD`; tag pushes also
require equality with `GITHUB_SHA`. The smoke job follows the same ordering
and checks identity before installing lab dependencies.

`tests/release-tag-validation.test.py` runs the workflow shell guards in
throwaway Git repositories and covers dispatch/push, malformed and control
inputs, lightweight/annotated tags, branch-name collisions, absent/non-commit
tags, wrong HEAD, and push-SHA mismatch; it also asserts step ordering in both
jobs. Focused tests, `actionlint`, `zizmor` (offline mode), workflow pin tests,
`ruff`, ShellCheck, and the complete `./scripts/fwlive-test.sh` suite passed.
No live workflow, QEMU, signing, or publication was run.

GitHub settings queried for this review: `feed-publish` has no protection rules
or deployment branch policy and permits administrator bypass; repository
rulesets returned empty and the legacy tag-protection endpoint returned 404.
These observations do not establish a protected-tag authority boundary. This
remains low-severity release-input-ordering hardening, not a claim of new
privileges to repository writers, signing-key exposure, or a live workflow
finding. No broader release-surface re-audit was performed.

### 2026-09-29 — #1008 root-level feed staging allowlist

**Scope.** The existing in-repo staging path allowlist in
`scripts/lib/feed-publish.sh`, narrowed by #1008 from basename matching at any
depth to root-level `feed-staging` and `feed-staging-*` paths.

**Method.** Read the canonicalization and clear-guard call path and checked the
publish caller. Extended `tests/feed-publish-staging-guard.test.sh` to keep
root staging accepted and reject nested paths whose basename matches. Checked
workflow expressions/action pins, secret-key ignore entries and temporary
siblings, and the helper's fetch / PATH / chmod sites. No signing key or live
feed publish was used.

**Non-findings.** `RUNNER_TEMP` staging and `$ROOT/out/` paths retain their
existing rules; `--allow-outside` still cannot clear `/`, `$HOME`, or the repo
root. No workflow, signing-key handling, public-key copying, ACL, DOM sink, or
read/write-scope change was found.

**Result.** The root-only allowlist is host-proven by the guard test; release
neighbors remain manual and no live publish is claimed. This narrow hardening
does not meet the full-pass gate; the next-tag pin checklist remains due.

### 2026-09-28 — #891/#923/#893 release/feed consistency

**Scope.** The point-release checklist and its per-patch helper/fallback sites;
the unused `release_patch` assignment in `validate_matrix_run_cell`; and the
release-pipeline ledger trail for #852. #804/#806 were fixed by #852 but had
not been named in the ledger; #766's staging deletion guard already has its
own dated entry. The 2026-09-27 note already recorded PR #854 (issue #841)
and PR #864; this pass adds the explicit #811–#814 issue references and fills
the #804/#806 gap.

**Method.** Read `sdk_matrix_validate_version`, `feed_publish_line_key`, the
per-patch `ipkg-make-index.sh` case, the QEMU installer fallback, and their
focused tests. `tests/sdk-matrix-release-labels.test.sh`,
`tests/feed-publish-release-assets.test.sh`,
`tests/feed-publish-staging-guard.test.sh`, `tests/feed-sdk-wave15.test.sh`,
`tests/wait-feed-pages.test.sh`, `tests/feed-keys-mode.test.sh`, and the new
`tests/pin-sites.test.sh` provide host validation. Checked key-file ignore
rules, found no fixed `.tmp` secret writes, and reviewed release helper/workflow
neighbors for secret staging and SHA-pinned actions; no live publish or QEMU
run was performed.

**Non-findings.** `sdk_matrix_validate_version` rejects off-pin versions before
SDK selection, while `feed_publish_line_key` intentionally maps numeric
off-pin labels such as `24.10.9` to the `24.10` feed line; malformed feed
labels fail closed. Removing the unused `release_patch` local does not alter
cell behavior. The new parity test covers only the per-patch index helper and
installer fallback; the other checklist entries remain manual checks. No
signing-key, ACL, DOM-sink, or read/write-scope change is introduced.

**Result.** The #852 release-label controls and #891 omitted call sites are
now traceable in the ledger and point-release checklist. Proof remains `host`
for tests and `manual` for the remaining pin-site review; no release or lab
result is claimed.

### 2026-09-28 — #957 QEMU lab `iproute2` prerequisite

**Scope.** Host port checks in `scripts/lib/qemu-lab-net.sh`, QEMU validation
preflights in `scripts/lib/validate-matrix.sh` and the validation entry points,
plus the two lab documentation entry points. The checks now explain that `ss`
comes from `iproute2` and give the Mint/Ubuntu install command.

**Method.** Read both port-check call paths and the matrix callers. ShellCheck
and the host port-check CI job provide the validation gates for this change;
no live QEMU host was used in this delta.

**Non-findings.** Invalid ports, missing `ss`, `ss` errors, and occupied ports
still stop the operation. The patch does not change which ports are checked,
the bind address, or QEMU startup behavior when checks succeed. No new command
input, network binding, or trust boundary is introduced.

**Result.** The port checks remain fail-closed, with an actionable prerequisite
message for unsupported hosts. Proof class remains `host`; no live lab result
is claimed.

### 2026-09-27 — #925 bounded QEMU guest readiness wait

**Scope.** `scripts/qemu-wait-guest.sh` readiness and optional `--cmd`
execution. The retry loop now uses the fixed read-only `echo READY` probe,
limits each SSH `ConnectTimeout` and post-failure sleep to the remaining
`MAX_WAIT`, and wraps the full SSH process in a wall-clock timeout. The
optional command runs only once after readiness, with its SSH process wrapped
in the remaining `MAX_WAIT` budget. It recomputes the connection timeout from
that same remainder. The remote command runs through a quoted `sh -c` argument
and returns its status through a per-invocation marker; SSH failures or timeout
after readiness report that the command may have run and are not retried.

**Method.** `tests/qemu-wait-guest-feed-smoke.test.sh` covers bounded timeout
and sleep, a probe that connects but hangs, a hung command, recomputed command
connection timeout after probe delay, nonzero remote command results including
exit 255, a post-probe transport failure, missing status-marker handling, and
the missing-`timeout` install hint. Shell syntax and ShellCheck pass. No live
QEMU guest was used. Documented `--cmd` usage is read-only (`uname -r`); the
matrix caller supplies no command.

**Non-findings.** The fixed readiness probe does not interpolate caller input.
The optional command remains explicit operator input, quoted as one `sh -c`
argument, and is not retried after transport loss. This change adds no SSH
credential source, ACL grant, rpcd method, or frontend sink. Existing disabled
host-key checking is unchanged and was not revalidated as a trust control.

**Result.** The readiness probe, retry sleeps, and optional command SSH process
stay within the configured wait budget to shell-second precision. The optional
command starts only after readiness succeeds and runs once; timeout and
transport failures are reported without replaying a command that may already
have run. No new trust boundary, SSH credential, or privileged command source
is introduced; the optional command remains explicit operator input. No QEMU
behavior or host-key verification result is inferred from the stubs.

### 2026-09-28 — #987 BusyBox awk host-test lane

**Scope.** `scripts/fwlive-test.sh` platform/fetch policy,
`scripts/ensure-busybox-awk.sh` package pin and cache path, and the matching CI
cache and host-prerequisite docs. The cached package is SHA-256-verified on
every run before extraction; cached executables and wrappers are recreated
from that verified package. The test-only binary runs with the test user's
privileges.

**Non-findings.** The URL, cache directory, and expected checksum remain quoted
data inputs; an alternate URL cannot bypass the checksum check. The lane adds
no secret source, root command, ubus permission, or shipped package content.
An explicit checksum override changes the locally trusted artifact and is not
set by CI; the override is enforced on package cache hits. The cache key is
derived from the same checksum manifest the helper reads.

**Method.** `tests/fwlive-test-busybox-awk.test.sh` exercises supported and
unsupported host policy, counted local skip, strict CI failure, the explicit
offline opt-out, cache reuse, poisoned extracted-cache recovery, checksum
override enforcement, and bounded curl flags. ShellCheck and workflow static
checks cover the helper and cache step.

**Result.** Non-x86_64 local hosts record an explicit counted lane skip;
unsupported CI hosts and unavailable required downloads fail. Local network
failure skips only when `FWLIVE_ALLOW_SKIP=1` is set. The pinned snapshot
artifact checksum was verified before selecting its content-addressed URL.

**Proof boundary / next.** New lane behavior is `host` proof; workflow action
pin and cache key are `manual` source checks. No non-amd64 runner or offline
host was used; those branches are exercised by controlled test stubs. No full
surface re-pass was triggered because the delta remains inside host test
tooling and CI configuration.

### 2026-09-29 — #983/#984 CLASSIFY_SPEC validation and awk codegen

**Scope.** The CLASSIFY_SPEC evaluator in core and its LuCI mirror, the awk
classifier emitter, the generated awk asset, and the host BusyBox awk lane.
The spec is validated before evaluation, so malformed values in an
otherwise-matching branch cannot be hidden by short-circuiting. Empty
rules/and/or lists and empty, sparse, or non-string kv/kvAny entries fail
with deterministic messages; known action and true hint values are enforced.
Nested boolean nodes, including bare predicate branches under or, are handled
consistently by JS and generated awk.

**Method.** tests/fwlive-codegen.test.js checks emitter/core error parity,
empty and malformed shapes, the bare-predicate or branch, generated freshness,
and host awk syntax. tests/fwlive-parser-sync.test.js checks identical
core/LuCI validation errors and valid or behavior. The full fwlive host suite
also runs awk -f against the generated classifier through the pinned
BusyBox-awk wrapper.

**Non-findings.** Firewall messages continue to reach awk on stdin as data.
This change adds no command interpolation, DOM sink, ubus method, or ACL
permission; read/write scopes and the no-log.read session boundary are
unchanged. The audit was limited to this classifier delta; no full surface
re-pass criterion was met.

**Result / proof boundary.** tests/fwlive-codegen.test.js,
tests/fwlive-parser-sync.test.js, and the full ./scripts/fwlive-test.sh suite
passed; the host suite reported zero skipped gates. It exercised the pinned
BusyBox awk -f syntax check on the generated asset. ./scripts/fwlive-linkcheck.sh
reported 478 internal links checked with zero broken, plus 75 external URLs
with zero failures or warnings (one local URL skipped). Host proof applies to
the evaluator and codegen checks; no installed router or new device behavior
was exercised.

### 2026-09-29 — #988 hostfwd validation and #986 forced QEMU stop

**Scope.** `scripts/lib/qemu-lab-net.sh` hostfwd construction and PID-file
startup preflight and shutdown, plus the x86 and armsr QEMU entry points. Each
runner now validates the bind address before checking image and port
prerequisites. Hostfwd pair and NIC wrapper functions capture nested command
substitution statuses so invalid binds cannot turn into successful empty
forwarding arguments. During shutdown,
a live pidfile target that is unsignalable, inaccessible through procfs,
unreadable, or has a nonmatching command line is retained and treated as an
error; `--force` then attempts the established pattern-based fallback. Startup
preflight retains a PID file when a process cannot be verified as absent or
its command line cannot be read. A missing `/proc/${pid}` is only treated as
stale when procfs visibility is known to be unrestricted.
The PID-file target is never signaled on that mismatch path. Final stop errors
identify whether SIGTERM or SIGKILL failed.

**Method.** `tests/qemu-lab-ports.test.sh` checks rule, pair, NIC-wrapper, and
both runner rejection paths before QEMU launch. `tests/qemu-lifecycle.test.sh`
checks plain-stop refusal, unsignalable, procfs-hidden, and unreadable PID
handling during startup and shutdown, forced pattern fallback while preserving
the decoy process, the ordinary SIGTERM/SIGKILL paths, and the final-signal
diagnostic.
Only host processes and shell stubs were used; no live QEMU guest was stopped.

**Result.** Invalid bind values stop before QEMU setup, live mismatched
pidfiles cannot report a successful no-op, and `--force` can still find a
matching QEMU process by pattern without killing the recorded decoy PID. The
fallback still signals only processes matching its configured QEMU pattern.

### 2026-09-27 — #894 bounded UCI rule-name map

**Scope.** The rpcd rules map's UCI name enumeration. `uci_rule_names()` now
parses named and anonymous names from one `uci -q show firewall` result,
emits at most `RULES_MAP_MAX_LINES` names, and returns an explicit status when
that line cap is reached. `map_uci_rule_names()` retains the emitted names,
sets the existing truncation signal, and stops map processing at the output
cap. Per-section `uci get` subprocesses are removed.

**Method.** `tests/fwlive-rules-map.test.js` passed across available POSIX
shells, including a 600-section duplicate-name flood that verifies
`rules_truncated`, retention of the first name, and exactly one UCI show
call. `tests/fwlive-rpcd-security.test.js` and `./scripts/fwlive-shellcheck.sh`
passed. `__selftest` exited successfully but skipped its `jshn`-dependent poll
cap check because `jshn` is unavailable in this host environment.
`./scripts/validate-baseline.sh` passed from the clean feature commit; the
upstream-cut subtest explicitly skipped fresh msgid parity because
`i18n-scan.pl` is unavailable. Its three-version jshn compatibility harness
passed.

**Result.** This bounds duplicate-name work in the map and removes the
per-section process multiplier. The named and anonymous rule mapping behavior
is retained. No ACL or read/write-scope change; sessions still do not receive
`ubus log.read`. This is a resource-bounding fix, not a newly identified
security finding. No QEMU result is claimed.

### 2026-09-27 — Post-#869 security delta, master `73a7a6a2f5`
Tracking: [#877](https://github.com/lucas-albers-lz4/fwlive/issues/877).

**Scope.** Changes after the last ledger commit (`ce59e04a19`): #870–#874 are tests, runner, docs and generated comments. Also checked the still-unmapped #854/#857/#862–#867 lab/release/view deltas against the already-recorded #850–#869 controls. No new method/ACL scope or root command-input surface was introduced by the post-#869 commits.

**Method.** `./scripts/fwlive-test.sh`, `./scripts/fwlive-shellcheck.sh`, `npm run test:view`, `node tests/fwlive-e-harness.test.js`, `node tests/fwlive-rpcd-security.test.js`, and rpcd `__selftest` passed on this revision. Reviewed changed renderer/data-flow paths and the recording `E()` harness; inspected shell/ACL and release-workflow greps, key ignore rules, and pin/secret-mount neighbours. The host selftest skipped its unconfigured jshn case; the required matched BusyBox/jshn compatibility tests passed separately. The normal filter tests used a restricted jsonfilter stub. There was no QEMU, real feed signing, or fresh upstream-source pin check; this session has no multi-model/subagent tools, so no independent validation panel was run.

**Non-findings.** No dynamic non-empty `innerHTML` writes in the changed view paths; bare `E()` identifiers in the grep are an array, DOM node, or node list. The hostile hash/chip/table tests and view smoke passed. The rpcd ACL read/write arrays and no-`log.read` invariant remain host-pinned; no workflow expression entered a `run:` body, and secret files plus `.tmp` siblings remain ignored. The #864 tool-probe and #865 artifact-format changes do not mount secrets or bypass the existing SDK digest/signing boundary. No confirmed new security finding.

**Proof boundary / next.** All newly reviewed controls are `host` (where behavioral tests execute) or `manual` (source-only); earlier #392 session enforcement and #761 installed timeout dependency retain their dated `lab` evidence, not a new 2026-09-27 lab pass. The #821 Packages grep-failure assertion is source-shape only; a behavioral I/O failure remains prove-next. Revisit with QEMU/live publish only when those seams change or at the next release sign-off. Full surface re-pass deferred: no new high/medium cross-surface finding or failing class gate; the next tag still requires the pin/full-usign checklist in the existing `Next:` entry.

### 2026-08-12 — Supply chain, file modes, and UCI scope

**Scope.** Release pipeline key handling and fetch pinning; on-device file modes
and lock ownership; UCI commit scope and zone lookup. Frontend sinks and the ACL
were re-swept but not the focus — the audit skill correctly calls the frontend
highest-yield, and it was found clean again.

**Method.** Read-only, plus host reproductions and upstream source checks
(`rpcd/uci.c`, `uci.h`, `flock(2)`, `libuci` file modes). Prompted by an audit of
the sibling repo `usrmanage`, whose findings suggested three classes to look for
here: temp-file mode loss, unswept fix classes, and hand-parsed platform formats.
All three were present.

**Result.** Four findings: S1–S4 above. Two of them falsify entries previously
recorded as settled — the Known-good list asserted "secret-key file permissions"
and "WAN-log bit-0-only manipulation", and both were derived by reading rather
than running. The Known-good list and the supply-chain table are corrected in
the same PR as this file.

**Non-findings**, so the next pass can skip them:

- Frontend sinks: the Step 1 sweep returns four `E()` calls with bare-identifier
  children (`table.js:99`, `chips.js:96`, `logging.js:202`, `fwlive.js:1578`);
  all four pass arrays or element nodes. No `innerHTML` write has a non-empty
  right-hand side.
- ACL: read/write split intact; no `ubus log.*` grant; `__selftest` and
  `__rulesmap_iptables` remain unreachable through `list`/`call`.
- Workflows: no `${{ }}` interpolation into `run:` bodies — inputs are routed
  through `env:`. All three actions are SHA-pinned, including the one receiving
  `FEED_DEPLOY_KEY`.
- `is_resolvable_address`, `poll_lines_from_input`, and `json_escape` hold under
  their selftests; `nft_dump_fields` captures escaped quotes in nft prefixes.
- `/tmp/.uci` is `0700` (libuci `UCI_DIRMODE`), so an unprivileged user cannot
  stage a firewall delta for S4 to commit. This is what keeps S4 at Low.

**Cross-repo.** S3 also exists in `usrmanage`
([usrmanage#111](https://github.com/lucas-albers-lz4/usrmanage/issues/111)),
where the blast radius is larger because the same lock guards every user-management
mutator.

### 2026-08-13 — Frontend delta + S1–S4 verification (record of non-findings, with one miss)

**Scope.** Delta since 2026-08-12 (`ce9df02..4931026`, v0.1.33): #175/#176 UI work, plus execution of S1–S4 remediations. Filed as [#177](https://github.com/lucas-albers-lz4/fwlive/issues/177).

**Method.** Host tests (`./scripts/fwlive-test.sh`) plus the recording-`innerHTML` harness; `feed-keys-mode`, `fetch-pin-gate`, logging lock/UCI tests.

**Result recorded as no findings.** That was wrong for one class: `scripts/validate-feed-keys.sh` still resolved a mutable SDK tag and bind-mounted `OPKG_FEED_SECRET_KEY` without `--network none`. The pass treated validate-keys SDK ordering as usrmanage-only; it is the same R7 pattern. Closed by the 2026-08-15 entry.

**Non-findings that still hold:** frontend sinks (harness, hostile log/PTR/UCI/hash/chips); S1–S4 tests; rpcd/ACL (no diff); workflows SHA-pinned including `FEED_DEPLOY_KEY`; no `${{ }}` in `run:` bodies.

### 2026-08-15 — R7 pin-at-secret-mount and #178 pin checklist

**Scope.** Close [#177](https://github.com/lucas-albers-lz4/fwlive/issues/177) via ledger correction; remaining [#178](https://github.com/lucas-albers-lz4/fwlive/issues/178) process (peaceiris SHA re-check); R7 analog from [usrmanage#128](https://github.com/lucas-albers-lz4/usrmanage/pull/128). Playbook [#179](https://github.com/lucas-albers-lz4/fwlive/issues/179).

**Method.** Port `sdk_matrix_pull_and_pin` + always-pull; `--network none` on secret mounts; host greps and mocked-docker digest tests. No QEMU.

**Result.** Validate path pins `x86-64`/`23.05` before the usign secret mount. Opkg/apk **sign** steps export tools via compose (no secret), then `docker run --network none` with a digest-pinned image and no `/builder` mount (Compose v2 `run` has no `--network`; compose volume names are project-prefixed). Pre-release checklist requires re-checking `peaceiris/actions-gh-pages` tag↔SHA (alert 7 already **fixed**; Dependabot version PRs stay off). Open findings table empty. No L12 analog (no incomplete-marker path).

### 2026-08-18 — Release-pipeline hardening parity with usrmanage

**Scope.** Port four release-pipeline controls already in force in `usrmanage` (there R1/R5 + environment + cache hardening, filed from #63/#70/#117): publish job scoped to Environment `feed-publish`; checkout `persist-credentials: false` (no GITHUB_TOKEN in `.git/config` inside the SDK bind mount); `workflow_dispatch` tag validation (newline/control-char rejection + `^v[0-9]` shape) before `GITHUB_ENV` write; SDK feed cache keyed exactly on `feeds.lock` hash with no `restore-keys` prefix fallback (stale feed pins cannot be restored).

**Method.** Read-diff of `usrmanage`'s `.github/workflows/publish-packages.yml` (the hardened template from #117/#120) against fwlive's; ported the four deltas verbatim, adapted env var names (`FWLIVE_RELEASE_TAG`, `FWLIVE_GIT_TAG`).

**Result.** Controls added to the table above. No new findings; the existing S1–S4/R7 controls are unaffected. Environment `feed-publish` created 2026-08-18 with **no protection rules** (matches usrmanage; adding required reviewers later would gate tag-push publishes on human approval). The environment is an organizational/approval-capable gate, NOT a secret-scoping mechanism — the five feed secrets remain repository-scoped (identical to usrmanage's setup).

### 2026-08-18 — R7 sign-step wrapper regression fix (first publish after R7)

**Scope.** The v0.1.34 publish (first after the 2026-08-15 R7 rework) failed at `index+sign via SDK` with exit 127: `/feed/tools/mkhash: line 5: /feed/tools/../lib/ld-linux-x86-64.so.2: No such file or directory`.

**Root cause.** OpenWrt SDK `staging_dir/host/bin/{usign,mkhash,apk}` are **runas wrapper scripts**, not plain binaries: `bin/<tool>` execs `../lib/ld-linux-x86-64.so.2` with `LD_PRELOAD=../lib/runas.so` against the hidden real binary `bin/.<tool>.bin`. The R7 export (`feed_publish_export_*_tools`) copied only the bare wrapper into `/feed/tools`, so the relative `../lib` and `.bin` siblings were missing. Verified across 21.02.7 / 24.10.8 / 25.12.5 SDK tarballs — the pattern holds in every supported release.

**Fix.** Export the wrapper **and** the hidden `.bin` into `tools_dir` and the shared-lib tree (`*.so*` only) into a separate `lib_dir`, mounted as siblings at `/feed/tools` + `/feed/lib` so the wrapper's `../lib` resolution works while `/feed/pkgdir` stays a plain mount. Export runs in the dedicated `sdk-export` compose service (SDK volume only, **no workspace mount**) as the invoking uid — the workspace holds the signing keys, so the export container must never see them; only world-readable `.so*` libs are copied (the 0600 buildbot-owned `meson/` templates are not needed), so root is not required. Sign runs remain `docker run --network none`, no `/builder` mount, digest-pinned image, keys `:ro` — all preserved.

**Result.** `bash -n` clean; actionlint clean; fix verified by re-running the publish workflow (v0.1.34).

### 2026-08-23 — Read-only audit + remediations (#204, #205, #206)

**Scope.** Full-surface read-only pass (log parsing/logging script, rpcd plugin + ACL,
LuCI view, package/install surface, CI workflows, release + signing, build inputs,
dev tooling). Filed [#204](https://github.com/lucas-albers-lz4/fwlive/issues/204),
[#205](https://github.com/lucas-albers-lz4/fwlive/issues/205), [#206](https://github.com/lucas-albers-lz4/fwlive/issues/206).

**Method.** Read-only inspection against `master`; upstream source checks where
relevant. Two findings remediated in the same PR: symlink guard on the WAN logging
lock (#204), removal of unpinned `@playwright/mcp@latest` (#205). Ledger refresh
(#206) records verified state.

**Findings fixed in PR.**

- **#204** — WAN logging lock moved to `/etc/fwlive/logging.lock` (root-only dir);
  `acquire_wan_log_lock` fails closed on `-L` before create, chmod/chown, and
  `exec 9>`; Part E in `fwlive-logging-lock.test.sh`.
- **#205** — `.cursor/mcp.json` playwright MCP removed; UI smoke tests use pinned
  `playwright@1.60.0` from `package.json`.

**Non-findings** (surfaces examined, clean):

- rpcd plugin + ACL: read/write split; no `ubus log.*`; selftests intact.
- LuCI view: no new HTML sinks; untrusted values remain text nodes.
- CI workflows: no `${{ }}` in `run:` bodies; actions SHA-pinned.
- Release + signing: R7 controls unchanged; no new unpinned fetches.
- Build inputs: `feeds.lock` / `package-lock.json` pins intact.

**Result.** Open findings table empty. #204/#205 in Verified findings. `SECURITY.md`
links to this ledger for review state.

### 2026-08-31 — B1 rpcd fixes (Task 1–3)

**Scope.** `build_rules_map` pipeline subshell (rules map empty in production), duplicate JSON keys when slug==raw, `poll_lines_from_input` overflow/zero clamp bypass. File: `openwrt-feed/luci-app-fwlive/root/usr/libexec/rpcd/fwlive`.

**Method.** Host reproduction under `dash` and `busybox sh`; stub-based `rules` method tests (nft + iptables-save on PATH); `__selftest` with `poll_clamp_lines` helper; `shellcheck -s sh`.

**Fixes (minimal, POSIX sh).**

- **Task 1 (pipeline):** The first cut captured fragments via `frag=$(nft_list_ruleset | { OUT=''; map_from_nft_stream; printf '%s' "$OUT"; })` so the map escaped the pipeline subshell. That left no global first-wins `OUT` across backends. R4 (below) replaced it with `_fwlive_mktemp` + redirect so accumulation stays in the main shell. At that time, `run_with_timeout $NFT_TIMEOUT` (superseded by #1053) and the `ip6tables-save` presence check (removed by #378 Phase 2) were unchanged. `rulesmap_from_iptables_file` (redirect path) was already on the non-pipeline path. Verified both shells; test fails before fix (empty map) and passes after.
- **Task 2 (duplicate keys):** Two layers. `map_prefix_with_label` / `map_uci_rule_names` skip a second `map_add` when `slug==raw` (fw4 lower-hyphen identity). `map_add` itself is global first-wins against `$OUT` (`case "$OUT" in *"\"$esc_key\":"*)`), so the same key from UCI + nft + iptables is emitted once. The slug==raw skip is not a substitute for that global state.
- **Task 3 (poll clamp):** Added `poll_clamp_lines` helper: strip leading zeros, if empty →50, if `${#tmp} > ${#POLL_LINES_MAX}` →2000 before any `test -gt`, else safe numeric clamp. `poll_lines_from_input` delegates to helper. `0` now →50, over-long (`99999999999999999999`, `18446744073709551616`) →2000, `2001` →2000, `500` passes. Helper tested without `jshn` (direct `poll_clamp_lines` calls) and with `jshn` via `poll_lines_from_input`; read-ACL reachable `poll` is now defence-in-depth clamped without relying on silenced `test` error.

**Result.** Three new host controls (see table). Accumulation via redirect (no pipeline subshell) enables global dedup. `shellcheck` and `./scripts/fwlive-test.sh` pass.

### 2026-08-31 — R4 temp-file hardening (round 4)

**Scope.** Predictable temp path `printf '/tmp/fwlive-nft-%s' "$$"` fallback in `build_rules_map` (3 sites) gave a root-level arbitrary-write primitive via symlink at `/tmp/fwlive-*` (PIDs brute-forceable). `mktemp` present on OpenWrt (BusyBox) so fallback unlikely but must not exist in root-context code. Same class as #204 (lock symlink).

**Method.** Grep for `$$` / `printf.*fwlive`; host reproduction under `dash` + `busybox sh` with `mktemp` shadowed (absent).

**Fix (minimal, POSIX sh).**

- **Delete fallback:** removed `|| printf '/tmp/fwlive-nft-%s' "$$"` from all 3 sites (no predictable-path code path remains).
- **Single helper:** `_fwlive_mktemp <prefix>` — `_fwlive_tmp_dir_ok` then `mktemp "/tmp/<prefix>.XXXXXX" 2>/dev/null` only. `TMPDIR` is **deliberately not honoured** and there is **no bare-`mktemp` fallback**: bare `mktemp` consults `TMPDIR`, and an attacker-writable non-sticky `TMPDIR` would restore the create-then-reopen (TOCTOU) symlink-write primitive, since `build_rules_map` reopens the path with `>` while running as root. Stickiness of `/tmp` is **checked** with POSIX `[ -k ]` (not `stat -c`, which default OpenWrt BusyBox may omit). Fail closed → skip enrichment. Never `rm`+reuse, never `touch`/`chmod`. If `mktemp` fails, the backend enrichment is skipped and a well-formed map is still returned. BusyBox `mktemp` sane.
- **Graceful degradation:** ``_tmp=$(_fwlive_mktemp fwlive-nft) || _tmp=''`` then `if [ -n "$_tmp" ]; then nft_list_ruleset >"$_tmp" ...; rm -f "$_tmp"; fi` — if `mktemp` absent/failing, backend enrichment skipped, still returns well-formed `{"backend":...,"rules":{...}}` with UCI names. No fixed-path write.
- **Cleanup guaranteed:** `rm -f "$_tmp"` is unconditional inside the `if [ -n "$_tmp" ]` block, immediately after use, with no early `return`/`exit` between creation and removal. nft, iptables, and ip6tables each get a fresh `_fwlive_mktemp` into the same `_tmp` after the previous file is removed. Failure path (`mktemp` empty) never creates a file, so no cleanup needed. The `map_from_*` helpers do not `exit` the shell.
- **tmpfs/RAM:** `/tmp` on OpenWrt is `tmpfs` (RAM). In the historical R4 implementation, `NFT_TIMEOUT=5` bounded the nft dump's **duration, not its size**, while then-present `iptables-save`/`ip6tables-save` ran with **no timeout at all**; dump size was not bounded by code. Typical firewall dumps were <100KB and the file was removed immediately after parsing, so RAM impact was negligible in practice. No pipeline subshell was reintroduced (global `OUT` dedup preserved). **Later supersession:** #378 Phase 2 removed the iptables-save dump path; #1053 removed the GNU timeout wrappers, so this dated entry makes no current helper-duration claim.
- **Cleanup:** inline `rm -f` immediately after parsing, plus EXIT/HUP/INT/TERM traps on `_rules_dump` / `_nft_tsv` so a killed `rules` call does not leak `/tmp/fwlive-nft*` (#775). `testRulesTempsCleanedOnKill` sends SIGTERM while `nft` is blocked.

**Test.** `testNoMktempGracefulDegradation` in `tests/fwlive-rules-map.test.js` — shadows `mktemp` (exit 127) at front of `PATH`, calls `rules` under `dash` (and `busybox sh` only when BusyBox honours PATH; Ubuntu standalone applets skip). Asserts: (1) well-formed JSON + `backend==nft` + UCI names still present (catches missing degradation / malformed JSON), (2) no `/tmp/fwlive-{nft,ipt,ip6t}*` file created (catches predictable-path symlink write), (3) nft-derived key `should-not-appear` absent (catches fixed-path dump still being parsed). `testTmpDirSticky` pins reject of a non-sticky dir and of a symlink. Verified `grep -n '\$\$' rpcd/fwlive` empty and `grep -n 'mktemp'` shows only helper + call sites.

### 2026-08-31 — R5 remaining luci#8992 folds (#228)

**Scope.** Second wave of [openwrt/luci#8992](https://github.com/openwrt/luci/pull/8992) review fixes after B1/R4: hostname resolve without `getent`, declared `jsonfilter` dependency, one-pass awk classifier (poll fork storm), `json_escape` owned by `fwlive-logging.sh` for standalone `prerm`, JSON unescape before classify, UCI whitespace rule-name skip, luci-copy `SOURCE_DATE_EPOCH` / dual-maintenance docs. Sticky `/tmp` via POSIX `[ -k ]` is recorded under R4; this entry covers the #228 surface.

**Method.** Host `./scripts/fwlive-test.sh` (dash + BusyBox ash stubs); `validate-baseline.sh` for `+jsonfilter` in `LUCI_DEPENDS`; shell-filter / rules-map / logging suites.

**Fixes recorded.**

- **Resolve:** BusyBox `nslookup` replaces `getent`; missing resolver → `error:no_resolver` (not empty `names`).
- **Poll filter:** `+jsonfilter` hard depends; missing binary → non-zero + `error:jsonfilter_missing`; classifier is one awk pass; filter is one `jsonfilter` + one awk; libubox string escapes unescaped before classify.
- **prerm / escape:** `json_escape` lives in `fwlive-logging.sh` so `prerm` can source it standalone (#222).
- **Rules map:** UCI names with whitespace are not word-split into junk keys (#226).
- **Docs / cut:** dual-maintenance policy and Dependencies prose for the luci snapshot (#224/#225).

**Result.** Controls for nslookup, `json_escape` ownership, whitespace UCI names, `jsonfilter` depends, and JSON unescape added to the table. Open findings none from this wave; post-merge follow-ups filed separately (#229–#235).

### 2026-08-31 — #232 BusyBox-safe WAN lock dir check

**Scope.** `wan_log_lock_dir_safe` used `stat -c '%u'/'%a'`, which default OpenWrt BusyBox omits (`STAT=n` / `FEATURE_STAT_FORMAT=n`). Fail-closed then made Enable/Disable WAN logging dead on a stock image.

**Fix.** `[ -O ]` for euid ownership; `find -prune \( -perm -020 -o -perm -002 \)` for group/other write. No `stat`. Part F in `fwlive-logging-lock.test.sh` shadows `stat` on `PATH`.

### 2026-09-03 — Multi-model VVAH pass (playbook + delta + B-1)

**Scope.** Document portable multi-model audit (fwlive skill + usrmanage twin); Stage 0 seed; Stage 1 delta packets (warnings UI, zone grammar, Wave B harness, Stage-0 class memory); Fable Stage 2 on flagged packets; validation panel; Composer fix for B-1. Honest-gap lab scripts landed (QEMU not available this pass).

**Method.** Deterministic greps + `./scripts/fwlive-test.sh` / shellcheck; Grok+Luna job packets; Fable 5.1 Engineer Mode on UCI grammar + Wave B proof boundary; Luna validation panel on B-1.

**Finding fixed in-tree (no public issue — Low, fixed same pass).**

- **B-1** — `wan_firewall_zone_same` treated any `name=wan` zone as identical. Duplicate wan `.log` deltas were able to publish with a commit. Now compares canonical cfg ids via `uci -X show`. Host test covers duplicate-wan foreign line.

**Non-findings**

- `#fwlive-backend` / `timeout_missing`: `textContent` + allowlisted `_()` strings only.
- `#fwlive-backend` / `legacy_iptables_detected`: same `textContent` + `_()` pattern; diagnostic, non-gating.
- Wave B Playwright: UX contract only; XSS SoT remains recording-`innerHTML` harness (Fable NON-FINDING).
- Stage-0 class memory: no new `${{ }}` in `run:`, no new temp-mode/pin regressions in delta.
- UCI `.log_*` near-miss grammar (#257) holds under Fable checklist.

**Full-pass gate.** Deferred — no class bug beyond B-1 (fixed), no high/medium blast radius. The pin checklist is not due until the next `v*` tag. Next: QEMU `qemu-security-gaps-smoke.sh` for gaps 1–3.

### 2026-09-06 — Housekeeping hygiene (#293)

**Scope.** Carryover from upstream-readiness review (#288 M10, M12) and live housekeeping scan: stale merged branch + GHAS secret-scanning sub-features (User-account UI toggles; no REST path).

**Actions.**

- **H1:** Deleted remote `fix/rpcd-hardening` (merged via PR #68 on 2026-07-29; predated `delete_branch_on_merge`). Verified `GET .../git/refs/heads/fix/rpcd-hardening` → 404.
- **H2:** **N/A — plan-gated.** Validity checks and non-provider patterns require GitHub Team/Enterprise with Secret Protection; they are not available on personal User accounts (no UI toggle path). Documented upstream in [housekeeping#24](https://github.com/lucas-albers-lz4/housekeeping/issues/24). Base secret scanning + push protection already `enabled` (API-confirmed 2026-09-06). Housekeeping may still report `secret_validity_checks_off` / `secret_nonprovider_patterns_off` as false positives until plan-aware scanning lands.
- **H3:** This ledger entry records H1 complete and H2 N/A.

**Result.** H1 done (no package code change). H2 closed as not actionable on this account; #293 closed 2026-09-08.

### 2026-09-06 — Lint / actionlint / shellcheck baseline (#290)

**Scope.** Upstream-readiness Tier-1 tooling: actionlint CI job (L6) and curated shellcheck `--severity=warning` baseline (L7).

**Artifacts.**

- **actionlint:** job `actionlint` in `.github/workflows/fwlive-test.yml` runs `docker run` (not job-level `container:`) with digest-pinned `rhysd/actionlint@sha256:887a259a5a534f3c4f36cb02dca341673c6089431057242cdc931e9f133147e9` (v1.7.7), same EACCES-safe pattern as zizmor / usrmanage.
- **shellcheck baseline:** `scripts/shellcheck-baseline.txt` (zero suppressions as of this date — shipped libexec/rpcd clean at warning+style) + `scripts/fwlive-shellcheck.sh` uses `--severity=warning` and applies `--exclude` only for justified baseline ids.

**Result.** New SC warnings and Actions config mistakes fail the PR gate. Baseline grows only with an annotated reason per SC id.



### 2026-09-18 — #365/#366 behavior-preserving refactor delta

**Scope.** `view/status/fwlive.js` logging-toggle sequencing and pure render/resolve/poll-tail helpers; `root/usr/libexec/rpcd/fwlive` rules-map dump and selftest comparison helpers. No ACL, ubus method, DOM sink, or untrusted-input contract changed.

**Method.** Read the threat model and prior ledger, then ran the deterministic delta checks: `node --check`, `./scripts/fwlive-shellcheck.sh`, `fwlive-rpcd-security.test.js`, `fwlive-rules-map.test.js`, the LuCI-accurate E() harness, view poll/layer-2 tests, and the new logging-toggle harness. The B1 production `call rules` paths remain covered by `fwlive-rules-map.test.js`; B2 uses quoted `check_eq ... || return 1` and keeps each prior stderr suffix at its call site.

**Non-findings.** The rules-map helper still uses `_fwlive_mktemp`, redirects into the unpredictable sticky-`/tmp` file, keeps the IPv6 command-availability gate, and preserves the IPv6 empty-error precedence. The view changes do not add HTML sinks; the new render helpers retain array-wrapped string children. No new command interpolation, ACL scope, or read/write mixing was introduced.

**Result.** Host proof class remains `host`; open findings table stays empty. A full surface re-pass is deferred because this delta found no class bug or high/medium blast-radius issue and no tag pin checklist is due.

### 2026-09-19 — #383 WAN-zone diagnostics follow-up

**Scope.** The #373 no-zone candidate list is now part of `logging_status` and is
rendered by the LuCI empty state and toolbar as text-node content. The finder
also treats a zone section id as the effective name when both UCI `name` and
`network` are omitted. Screenshot fallbacks reject an empty zone id before
issuing `uci set`. No ACL or command-input scope changed.

**Method.** Added status-shape and `wan6` defaulting fixtures, corrected the
concurrency-test UCI stub to declare a real zone and reject `no_wan_zone` as a
successful toggle, and added a hostile candidate name to the LuCI-accurate E()
harness. The candidate is passed only as an array child, so it reaches the DOM
as a text node and never an HTML sink. Shell syntax, ShellCheck, focused
logging/lock/RPC/view tests, and the full host suite pass.

**Result.** No security finding is known from the follow-up; the existing host
proof class remains `host`.

### #316 — real jshn RPC coverage

Host coverage uses matched, commit-pinned libubox binaries and shell helpers for
21.02, 22.03, 23.05, 24.10 and 25.12. The production RPC copy changes only the
host location of the device library; stdin input, parser, validation and output
paths remain production code. Malformed resolve JSON must return `invalid_input`;
missing fields remain empty names, and poll retains its bounded default.
Nounset/errexit flags are checked after successful return on every tested branch.
JSON element boundaries are preserved before newline transport. The parser's
exit is checked before evaluating its generated assignments (one parse only).
ACLs, DNS timeouts and literal-address validation are unchanged. Lab proof: full smoke on armsr/armv8 OpenWrt 24.10.8 passed for this delta;
installed RPC SHA-256 `8c82a2909d81fa6921fa72bbfc5d864d229f628c3b0f2fe0c8de654663c5d284`
matched the local file. Device malformed resolve returned `invalid_input` and
`__selftest` exited zero. Host tests reject old master on every variant.
Luna delta review found no blockers; Bugbot is unavailable in this environment.
Full surface re-audit is deferred: changes are confined to the parser and its
host harness; no ACL, DOM or logging mutation paths changed.

### 2026-09-19 — #371 nf_log readiness

**Scope.** `fwlive-logging.sh` now normalizes backend selectors
case-insensitively, treats empty/missing/`NONE` as unavailable, and separates
IPv6 family availability from the `/proc/sys/net/netfilter/nf_log/10`
selector. IPv4 remains required by the supported WAN path; an absent or empty
`/proc/net/if_inet6` probe makes IPv6 effective-ready. Status blockers and the
enable gate consume the same computed state. No ACL, DOM sink, or
read/write-scope change was made.

**Method.** The #371 shell matrix covers both nf_log paths for missing, empty,
uppercase/lowercase `NONE`, and real backends. IPv4 backend values also drive
status/blockers/ready and the enable gate (IPv6 stack absent). Family fixtures
cover missing, empty, and populated `if_inet6` (including loopback `::1` as
stack-present). Status and enable tests cover IPv4-only `ok:true` on a stubbed
lock, present-IPv6 `NONE` failure, both-families-ready, and present-IPv4 `NONE`.
Documentation records the IPv4-required product path and that `if_inet6` is an
IPv6-stack probe, not a WAN-address probe.

**Result.** Focused logging tests, shellcheck, and the full host suite pass; no
security finding is known from the code delta.

### 2026-09-19 — #384 if_inet6 device check

**Scope.** Confirm on supported OpenWrt images that `/proc/net/if_inet6` is an
IPv6-stack probe, not a WAN-address probe. Host fixtures stay the #371 proof
class. This note records the live-device check #371 asked for. No probe-design
change.

**Method.** x86_64 KVM guests from [`qemu-lab.md`](qemu-lab.md), package
`0.1.44-r1` plus the `lab/384-if-inet6-probe` libexec overlay at `7d1bcf8`.
Each guest captured `if_inet6`, `nf_log/2`, `nf_log/10`, and
`ubus call fwlive logging_status`. Stock `nf_log/10=NONE` was induced by
writing the sysctl and then restored. The no-stack case used a one-shot
`ipv6.disable=1` GRUB append on 24.10.8; GRUB was reverted after the capture.

**Result.** Both pins match the #371 table. The probe design stays closed.

| Guest | `if_inet6` | `nf_log/10` | `logging_status` |
|-------|------------|-------------|------------------|
| 24.10.8 `r29233-443ec4032a` stock | populated, includes `lo` `::1` plus `br-lan` ULA/link-local | `nf_log_ipv6` | `nf_log_ipv6: true`, no IPv6 blocker |
| 24.10.8 stock, `nf_log/10` written `NONE` | unchanged (stack still present) | `NONE` | `nf_log_ipv6: false`, blocker `nf_log_ipv6_missing` |
| 25.12.5 `r33051-f5dae5ece4` stock | populated, includes `lo` `::1` plus `br-lan` ULA/link-local | `nf_log_ipv6` | `nf_log_ipv6: true`, no IPv6 blocker |
| 25.12.5 stock, `nf_log/10` written `NONE` | unchanged (stack still present) | `NONE` | `nf_log_ipv6: false`, blocker `nf_log_ipv6_missing` |
| 24.10.8 boot `ipv6.disable=1` | **missing** | still `nf_log_ipv6` | `nf_log_ipv6: true` (family not required); `enable_wan_logging` → `ok: true` |

Lab guests have no live `wan` / `wan6` interface (slirp LAN DHCP only). The
stock firewall `wan` zone remains, so `enable_wan_logging` can still return
`ok: true`. IPv6 remains present through `lo` and `br-lan`, so an IPv4-only
WAN does not make the stack absent. `nf_log/10` staying populated under
`ipv6.disable=1` confirms that selector is not an IPv6 availability probe.

No tested supported image contradicted the table (in particular,
`ipv6.disable=1` did not leave a populated `if_inet6`).

### 2026-09-19 — #378 legacy iptables diagnostic warning

**Scope.** `fwlive-logging.sh` reads the network namespace's IPv4 and IPv6
legacy table-name procfs files and appends `legacy_iptables_detected` to
`logging_status.warnings` when either contains a table name. The warning is
diagnostic-only: it does not affect `ready`, `blockers`, or the enable gate.
LuCI now shows the warning in `#fwlive-backend` via `textContent` and one
allowlisted `_()` string (#388). It still does not block logging enablement.

**Method.** Host fixtures cover missing, empty, whitespace-only,
IPv4-populated, blank-first-line/populated-second-line, IPv6-populated, and
both-populated table-name files through `FWLIVE_IP_TABLES_NAMES_PATH` and
`FWLIVE_IP6_TABLES_NAMES_PATH`. Empty fixture files remain exported so later
`logging_status` tests do not read host procfs; no host kernel state or
privilege is required.

**Result.** Focused logging tests pass. The warning intentionally reports any
registered table-name entry, not active rules; a loaded legacy module with an
empty built-in table can therefore produce a diagnostic false positive. That
boundary is documented and does not affect readiness or enablement. No ACL,
DOM-sink, or read/write-scope change was made.

### 2026-09-19 — #378 Phase 2 nft-only rules map

**Scope.** `root/usr/libexec/rpcd/fwlive` `rules` no longer dumps
`iptables-save`/`ip6tables-save`. Detection is nft-only: missing nft or a
failed detect dump returns `backend: "unknown"` with `error: "no_backend"`.
A later nft dump failure keeps `error: "nft_failed"`. The CLI-only
`__rulesmap_iptables` hook and `/tmp/rulesmap` fixture path are removed.
Sticky-directory, mktemp, `NFT_TIMEOUT`, size/key caps, first-wins dedup,
and the nft JSON shape are unchanged. LuCI, classifier, and log
normalization are out of scope.

**Method.** Host tests under dash (and busybox sh when PATH honours stubs):
`tests/fwlive-rpcd-security.test.js` (nft dump failure, no-backend, no
iptables fallback) and `tests/fwlive-rules-map.test.js` (nft success,
mktemp skip, key/byte truncation). #394 ACL exact-array and toggle
lock/baseline failure coverage is retained.

**Result.** No ACL, DOM-sink, or read/write-scope change. The deleted CLI
hook is no longer a privileged surface.

### 2026-09-21 — #416 named UCI rules-map lookup

**Scope.** `root/usr/libexec/rpcd/fwlive` retains the existing anonymous-rule
name extraction and adds a second `uci -q show firewall` reader for named
`config rule` sections. It attempts one filtered
`uci -q get firewall.<section>.name` for each discovered section. Failed or
empty UCI/name lookups remain non-fatal; existing first-wins deduplication and
whitespace filtering are unchanged.

**Method.** `tests/fwlive-rules-map.test.js` runs the rules-map harness across
the available POSIX shells. `testUciStreamMergeAndCollision` supplies a named
section and verifies its returned name plus first-wins behavior;
`testUciWhitespaceNames` retains the no-word-splitting and whitespace-filtering
checks.

**Result.** The tested rules map includes the named UCI rule without changing
the existing collision or whitespace behavior. This is a ledger update for the
implemented behavior, not a new security finding.

### 2026-09-27 — filter error and timeout follow-up (timeout wrapper superseded by #1053)

**Scope.** At that revision, the rpcd timeout peer-drain loop fell back to a whole-second
BusyBox sleep when fractional sleep is unavailable. Its filter error-body
allowlist is checked against every complete error body emitted by the shipped
filter. The output shape and ACL are unchanged.

**Proof class.** `host` for the error-body gate and timeout fallback; `manual` for the unchanged ACL and command-string paths. The touched rpcd and adaptive-helper delta showed no new input-to-shell interpolation or session method. Full surface re-pass deferred: no high/medium cross-surface finding or failed class gate.

**Method.** The filter/source parity assertion in
`tests/fwlive-rpcd-security.test.js` covers the error-body coupling. Existing
timeout descendant cases cover a child that retains or closes stdout after
the parent exits. The fractional-sleep fallback preserves the hard outer
deadline while preventing a tight `/proc` scan on reduced BusyBox builds.

**Result.** No new RPC or session permission was introduced. At that time, the
timeout wrapper returned a failure when its hard deadline killed the process
group; #1053 later removed that wrapper. The fallback only changed peer-scan
cadence on reduced BusyBox builds.

### 2026-09-28 — WAN logging lock wait and rollback generation

**Scope.** `fwlive-logging.sh` now polls BusyBox `flock -n` across five
one-second intervals and returns `lock_failed` when the lock remains busy.
Each fwlive toggle that reaches its locked state check, including a no-op,
advances a root-only volatile generation under the same lock. Reload-failure
rollback requires both the original UCI value and generation to match, closing
the off→on ABA found in #953 F1.
The existing `LUCI_DEPENDS` is unchanged; no package dependency was added.

**Proof class.** `host` for retry count, fd close, fail-closed generation
handling, no-op intent tracking, concurrent serialization, and reload rollback
cases; `formal` for the finite retry model, revised ABA model, and retained
counterexamples; focused `lab` for the bounded lock wait only. This does not
prove guest-side ABA rollback or a built artifact of this branch.

**Method.** `tests/fwlive-logging-lock.test.sh` covers a held lock with stubbed
nonblocking attempts and asserts the fd closes at timeout, then exercises a
disable/re-enable ABA while reload is in flight. `tests/fwlive-logging.test.sh`
covers unsafe revision storage failing before UCI staging and confirms
already-on/off requests still advance intent history. `scripts/formal-tlc.sh`
checks the production-shaped models and asserts that the three intended
counterfactual properties continue to fail. On 2026-09-29, a disposable
24.10.8 x86 KVM guest upgraded from 0.1.44 to the published 0.1.47 IPK;
`qemu-install-fwlive.sh` then source-synced this branch's libexec helper
(host/guest SHA-256 `46d248df440a5b8c6309c7409ec9d32da8ac4cd228ca1670e1f6b27f68fade2d`).
The guest needed `shadow-su` for the lab-only unprivileged check. The first
smoke proved `lock_failed` in 5s but exposed a lab cleanup bug: killing the
host SSH left a guest `flock sleep 120` holding the lock. After stopping only
those observed guest holder processes, the smoke was changed to wait for a
finite guest-side holder. Re-run: 32 resolve entries in 1s, unprivileged flock
rc 1, `lock_failed` in 5s, same-inode lock release, and foreign UCI staging
neither committed nor lost. A separate normal enable/disable on the same
guest returned `ok:true,changed:true` both times; the generation file was
root-only (directory 0700, file 0600) and status returned to `wan_log:false`.
No persistent source image was modified.

**Non-findings.** The lock still ends before firewall reload; no session ACL,
RPC method, `ubus log.read` access, UCI commit scope, or DOM sink changed. The
generation tracks fwlive writers that use this helper; a privileged direct UCI
writer does not advance it. F2's kill-mid-critical-section QEMU experiment
remains deferred because production timeout handling occurs before lock
acquisition and cannot kill a process after it begins UCI staging. The timed
TLA+ counterexample remains in the manual TLC run to guard that boundary.

### 2026-09-29 — formal runner review corrections

**Scope.** The developer-only TLC runner resolves a caller-supplied relative
JAR path before changing model directories. Timed-lock model comments now
refer to the pending-changes check, UCI commands, and `release_wan_log_lock`
instead of stale source line numbers.

**Proof class.** `host`: the pinned JAR passes the same SHA-256 check and all
model/counterexample checks using a relative path with spaces and a renamed
filename, and an absolute path. Manual shell inspection found no new
input-to-command interpolation or download trust change. Full surface re-pass
deferred: this delta changes developer path handling and comments only.

### 2026-09-29 — logging generation failure notice

**Scope.** Both logging toggle handlers map `rollback_tracking_failed` to a
translated notice explaining that logging was not changed. The helper emits
this error before UCI staging or from an already-on/off no-op path, so this
notice matches the backend contract. Generation bumps on no-op requests remain
necessary to fence an older in-flight rollback.

**Proof class.** `host`: enable and disable view tests exercise the mapped error
and unchanged toggle state. The notice is a fixed translated string using the
existing text rendering path; no shell, ACL, RPC scope, or HTML sink changed.
Privileged removal of volatile generation state and kill-before-rename temp
files remain root-only residuals. The models remain bounded sanity checks,
not proofs of every shell/runtime behavior; TLC remains a manual check.

### 2026-09-29 — Luna hostname model reference correction

**Scope.** The hostname-disposal TLA comments and fidelity map replace stale
source line numbers with function names and generation/cache expressions.
The mapping now names `onShowHostnamesChange()` as the other generation bump.
The QEMU lock failure message also names finite holder exit rather than a kill.

**Proof class.** `manual` source mapping and `host` pinned TLC checks. Model
actions, configurations, runtime code, and trust boundaries are unchanged.

### 2026-09-29 — QEMU mixed-action fixture

**Scope.** `scripts/qemu-playwright-lab-smoke.sh` seeds fixed synthetic ACCEPT
and DROP messages with guest `logger` so the action-filter assertion changes
visible rows under keyed rendering.
Before starting Playwright, a bounded `logread` check confirms both messages
are present; log content is passed through quoted `printf` data to fixed-string
`grep`, never interpolated into a command.

**Proof class.** `manual` for shell quoting: the SSH destination uses the
existing quoted arguments and the remote command contains constant fixture
strings, with no log-derived command interpolation. `lab` for the parser/UI
path on OpenWrt 24.10.8 x86_64. Synthetic samples do not prove firewall drops;
the separate required log-pipeline smoke checks real nft ping logging.

**Result.** No shipped helper or ACL changes. Full surface re-pass deferred:
the delta introduces no untrusted command construction or new privileged API.

### 2026-09-29 — #1038 independent rules-map diagnostics

**Scope.** The rules reply now always includes boolean `truncated`; `error`
identifies only discovery/enrichment failures. Truncation is retained even
when mktemp, TSV parsing, backend discovery, or the timeout provider fails.
The view keeps truncation with its map across a failed refresh, distinguishes
a failed initial load from retained names, and updates both on replacement.

**Proof class.** `host` for production-path reply fixtures and view lifecycle
assertions; `lab` for the source-synced 24.10.8 native disclosure, keyboard/touch
activation, literal-text rendering, and healthy installed `truncated:false`
reply. The mocked browser checks use a real DOM with stubbed services. The
installed UI's combined/unknown-code states are deliberately injected; they
do not prove installed backend fault behavior. Retained evidence and limits:
[#1038](../evidence/issue-1038-2026-09-29.md).

**Non-findings.** Diagnostic codes are bounded to 80 characters and assigned
via `textContent`; all new E() strings use array children. No HTML sink,
command interpolation, predictable tempfile, ACL grant, or read/write mixing
was added. Existing processing/output limits and temp guards are unchanged.
The warning does not consume the live counter or paused state; timeout still
belongs to the primary status. Reassurance concerns firewall rules, not live
capture health.

**Next.** Full-surface re-pass deferred: this delta introduces no failed class
gate, cross-surface high/medium finding, or new privileged manual-only control.
Luna/Bugbot/Grok review is scheduled against the draft PR per the owner's
explicit instruction; no external reviewer approval is inferred from tests.

### 2026-09-30 — #1053 direct execution of read helpers

**Scope and decision.** Remove `coreutils-timeout` and all timeout-provider,
watchdog/process-group-drain, missing-provider and provider-recovery paths.
`ubus`, the filter pipeline, nft and nslookup run directly. Resolver elapsed
budget checks admit new work only. The maintainer explicitly accepted loss of
fwlive's shorter deadlines and descendant cleanup, with real user reliability
reports as the reason to reconsider a dependency.

**Method / proof.** `host`: full baseline with fresh POT scan, ordinary error
and limit tests, provider-never-invoked regression, matched 23/24/25 jshn,
package metadata/lifecycle/payload checks, and mocked browser smoke. `lab`:
fresh artifact-only x86 installs on 23.05.5/24.10.8/25.12.5 without timeout;
installed helper hashes match source; four read methods and required firewall
log-pipeline smokes pass. Installed browser recovery/hostname/pause/filter checks
pass on 24.10; authenticated session ACL enforcement and configuration cleanup
pass on 25.12. Finite slow-helper probes confirm successful reads beyond the
former deadlines. The rpcd boundary probe confirms stock configured timeout 30:
plugin gone at about 30.1 seconds, helper still alive. Source inspection of the
pinned rpcd callback confirms PID-only kill. Direct CLI execution lacks this
rpcd bound. Full evidence and limitations:
[#1053 validation](../evidence/issue-1053-2026-09-30.md).

**Formal scope.** The seven pinned TLC configurations retain their expected
outcomes. No TLA+ model/config changed. Safety gates and WAN lock/rollback do
not rely on the read-helper timeout provider; fairness/eventual reply remains
an environment assumption, not a runtime deadline proof.

**Non-findings and limits.** No new command interpolation, DOM sink, ACL method,
read/write grant, or configuration mutation was introduced. Existing input,
map/line/name/count, sticky-directory and tempfile controls remain. Live stalled
helpers, resource accumulation and loaded-router scheduling are not claimed
contained. This is a scoped implementation/static/host/lab delta, not a full
multi-model security review. The full-pass gate remains deferred; the requested
model/bot/human rounds remain subject to the PR review gate.

### 2026-09-30 — #1054 native ubus reply timeout

**Scope.** `poll` invokes `ubus -t 5 call log read`. The CLI's native timeout
applies to `ubus_invoke` after `ubus_lookup_id`; it is not a whole-command bound,
and it does not cancel an already-dispatched method. No wrapper or package
dependency returns. The existing nonzero path remains `log_read_failed` and
does not record a healthy/cold adaptive sample.

**Proof and limits.** `host`: `testPollUbusFailure` checks the exact argv and
structured failure/adaptive reply path. This stub proves argument plumbing only,
not that ubus enforces elapsed time. `manual`: inspected `cli.c` at the ubus
source revisions pinned by OpenWrt 23.05 (`f787c97b34894a38b15599886cacbca01271684f`),
24.10 (`60e04048a0e2f3e33651c19e62861b41be4c290f`), and 25.12
(`24864e7840b3a02a9ef76284a373f6b2f00b8a9b`); each parses `-t` and passes its
seconds value to `ubus_invoke`. No native stalled-service integration test was
run because the host has no `ubus`/`ubusd` executables. Connection setup, object
lookup, remote method cancellation, and other helper lifetimes remain outside
this timeout. The earlier #1053 artifact and 30-second rpcd probes predate this
follow-up; they do not verify its invocation-timeout behavior.

### 2026-09-30 — #1055 summary refresh and #1056 LuCI RPC arguments

**Scope.** The view passes poll and resolve address arrays as positional values
to their `params: ['addresses']` declarations. While summary mode remains
active, every successful valid poll refreshes or invalidates the displayed
summary regardless of RTT; the slow threshold still gates initial entry and
three fast replies still return to rows. Missing, invalid, or empty summary
data replaces the prior values.

**Proof and limits.** `host`: `tests/fwlive-view-layer2-backoff.test.js`
checks repeated middle-band refresh, missing/empty summary replacement, and
successful fast recovery. `tests/fwlive-view-fetch-budget.test.js` checks the
manual poll budget and resolver IP array at the serialized named-argument
boundary. The host and browser RPC mocks now apply `rpc.declare` positional
mapping before invoking mocks. Manual inspection of the supported 24.10
`rpc.js` confirms that array declarations map each positional argument to its
named wire field. Separate local captures used the shipped view and real reply
parser with both the actual `rpc.js` at local LuCI base `421e084c97` and the
official supported 24.10 `rpc.js`. Poll budget 1000 reached matched 24.10
BusyBox/jshn. The resolver wire array was asserted, then a mocked resolver
reply was parsed and its names reached the cache; this did not exercise
resolver addresses through jshn. The browser smoke passed with mocked
services; no installed-device LuCI/ubus session was run for this patch.
Summary values continue to reach the page through `textContent`; no ACL scope
or RPC method grant changed.

### 2026-10-01 — targeted coverage follow-up at v0.1.49

**Scope.** Coverage review of `20c6ef541c`, with the previous #370 review
(`69e0b631d3`) as the escaped-defect baseline. The selected additions change
tests only; this entry updates their proof boundaries.

**Proof class.** `host`: `tests/fwlive-jshn-compat.test.py` calls the shipped
resolver through BusyBox ash and all three matched jshn release pairs, with
separate IPv4, bind-style IPv6 PTR, and BusyBox IPv6 answer fixtures. Exact
returned name maps and lookup arguments discriminate incorrect address/result
correlation. `tests/feed-publish-copy-keys.test.sh` invokes the production host
index/signing helper with a grep fixture that writes a nonempty partial index
and exits 2; the helper must fail before gzip or usign starts. A successful
control checks that filtering, compression, and the signing invocation remain
reachable. The signing command is a stub; this does not prove a real signature.

**Residuals and non-findings.** IPv6 DNS services, installed RPC transport,
and the SDK-contained grep failure are outside the new host assertions.
Previously recorded session ACL and package-lifecycle runs retain their dates;
no new local QEMU run is inferred. The fixed source revision's tag CI did run
its 24.10 feed smoke, with the IPv6 ping-rule step explicitly skipped. No new
ACL method/grant, DOM sink, command interpolation, or production change was
introduced. Direct-helper lifetime and privileged UCI-writer race residuals
remain accepted. The full security surface pass is deferred: these test-only
additions expose no class failure or new cross-surface security finding.

**Next.** Revisit the SDK index failure with a container-boundary check when
that path changes or escapes; retain real jsonfilter and installed-service
proof distinctions. The workflow frequency conflict is resolved by the
following scoped workflow change.

### 2026-10-01 — remove the scheduled 25.12 QEMU smoke

**Scope and decision.** The maintainer selected removal of the weekly trigger
and its `smoke-from-feed-25-12` job to match `test-approach.md`. The obsolete
schedule-only exclusion on `build-publish` is removed. Tag publication and
manual dispatch still use the existing build/publish job and selected-cell
feed smoke; 25.12 remains selectable through the manual smoke-version input.
Release/feed/checklist documentation and the APK readiness helper comment now
reflect those entry points.

**Proof class and non-findings.** `host`: existing workflow-pin and feed-helper
tests plus actionlint/zizmor syntax/security gates; `manual`: source review of
the remaining triggers, job conditions, permissions and pinned actions. This changes invocation
frequency, with no signing, secret-mount, ACL, DOM or shipped-helper change.
No new publish, installed QEMU or live-signing result is claimed. The full
security surface pass remains deferred; no new class failure or cross-surface
security finding was established.

### 2026-10-01 — from-scratch security and separate code-quality audits

User requested a full reassessment rather than the ordinary delta/full-pass gate,
and selected the orchestrator plus three GPT-6-Luna/xhigh reviewers for both
passes. All current surfaces were reassessed from source, deterministic checks
ran first, and candidates received independent mechanism/severity/deduplication
review. Coverage dates and falsified claims above are current; historical entries
remain dated. Proof boundaries, findings, retained residuals and quality issue
links are in [the audit record](../evidence/audit-2026-10-01.md). No implementation
fix, release, live feed deployment or advisory publication was performed during the audit.


### 2026-10-02 — upstream-cut selftest scratch delta (#1120 / #1122)

The CLI-only poll-cause selftest uses the existing checked sticky-/tmp mktemp
helper instead of honoring caller-controlled TMPDIR. No ACL method or runtime
helper deadline changes. Host rpcd security and matched-jshn selftests execute
with a nonexistent TMPDIR; upstream-cut tests include real fresh LuCI scanner
msgid/reference parity. The selftest remains outside the ubus surface. Codex
and GPT-6-luna/xhigh review is tracked in #1135; installed proof is separate.
This touched-surface change does not trigger a new full audit.

### 2026-10-02 — adaptive timing and override delta (#1125, #1127)

Scoped Codex implementation with independent GPT-6-luna/xhigh review in tracker
#1135. The poll records only successful filter replies with nonzero ordered
clock samples; equal nonzero samples remain valid. Clock-unavailable/skew cases
retain prior protective state. Adaptive-off words now match every letter case
using shell patterns, with no new utility fork. The sentinel remains independent.

Host proof: the rpcd security suite copies shipped assets and overrides only the
clock seam; real poll/filter/classifier entry points run with a limited jsonfilter
array-enumeration fixture under dash and BusyBox ash. Both/start/end unavailable
and backward samples preserve seeded state byte-for-byte; equal/forward valid
samples still record. The adaptive suite covers mixed-case override values,
unchanged enabled defaults and metadata. Both suites and shipped ShellCheck pass.
No ACL, command-string, lock policy or helper-lifetime change was introduced.
Installed clock/read behavior is not established by these host fixtures. This
is a touched-surface delta; the full-pass gate is not triggered by these fixes.


### 2026-10-02 — generated summary JSON escaping (#1124)

The classifier generator initializes a small C0/DEL byte table once and uses
Unicode escapes instead of space-collapse or raw DEL in JSON string content.
Quote/backslash and tab/CR/LF branches, NUL-drop decoding, field truncation and
the final escaped 1 KiB summary limit retain their contracts. Generated assets
come from the generator, not manual edits. No new shell command/data sink.

Host proof: the shell-filter suite invokes the actual generated escaper for
bytes 1..31 and 127 with independent encoded/decoded expectations, then drives
retained 0x01/0x1f/0x7f values through the shipped reply path. Existing Unicode,
field-bound and shell-parity cases still pass on host awk and the required
BusyBox awk lane; codegen freshness and core/LuCI parity pass. Review uses the
Codex + independent GPT-6-luna/xhigh workflow in #1135. This is a scoped delta;
installed logd/jsonfilter representation is not established by these fixtures.


### 2026-10-02 — prepared nft rules-map fields (#1128)

The existing single nft dump parser prepares normalization, aliases, cosmetic
values and JSON escapes in one awk process. At most 513 records per priority
class are prepared, retaining an excess record to signal the shared 512-line
map cap. The shell consumer only splits already escaped fields and appends
with the same global first-wins, 512-key and 65,536-byte limits. UCI remains
authoritative before labeled fw4 prefixes and unlabeled cosmetics. Raw TSV
mode remains for the CLI encoder selftests; it is not the production map path.

Host proof: rules-map and rpcd security suites retain precedence, duplicate,
hostile/control-byte, tab/backslash, overflow and failure fixtures. A regression
executes the shipped rules entry with 1 and 400 prefixes and checks independently
expected maps plus fixed/bounded utility invocation counts. Same-host 400-prefix
evidence: before 3.53 s and 2,802 measured awk/cat/sed/tr calls; after 0.048 s
and two awk calls, same 8,225-byte reply. Timings are informational, not a CI
threshold or A7/device result. UCI-name slug/escape work still has bounded
per-name helper costs; this change specifically removes nft-prefix costs.
Shipped ShellCheck passes; no new command-string sink, ACL or helper deadline.
Codex and independent GPT-6-luna/xhigh review and installed evidence are tracked
in #1135. This delta does not trigger a fresh full audit.

### 2026-10-02 combined implementation validation (#1135)

The scoped fixes in PRs #1122 and #1136–#1142 have fresh combined host and
24.10.8 x86_64 artifact-only proof in the [implementation record](../evidence/implementation-2026-10-02.md).
The required-scan baseline has zero runner-level skips; the full Z3 adapter
checks the shipped prepared awk path. Installed payload identity, native
poll/filter control-byte and adaptive-off checks, 400-prefix rules RPC/caps,
real IPv4 nft/logd traffic and built LuCI keyboard/focus/text-node wiring passed.
The installed browser uses explicitly controlled HTTP poll replies and allows
one known no-password guest `uci/get` denial; its result does not establish
logd input or an error-free session. Native logd proof is recorded separately.
#1133 remains a partial pathname mitigation: surviving helper-held anonymous
storage and the initial setup window remain. Formal #1123 proof retains its
model/fairness limits. This extends the named seams of the October 1 full
source baseline; it is a scoped implementation delta. The owner’s additional
reviews are complete; finding dispositions, CI and merges are tracked in #1135. No fresh APK, 23.05, physical-device or full audit
result is claimed.

### 2026-10-03 — #1155/#1156 documentation-only contract corrections

**Scope.** Comments now describe the existing raw `nft_dump_fields` record as
`prefix<TAB>comment` with TSV escaping, and the existing production `prepared`
record as `kind<TAB>key<TAB>alias<TAB>value`, with JSON-string-escaped key,
alias, and value fields, an unquoted classification token, and an empty alias
field when absent. The coordinator docstring now names the optional
`options.onVisible` callback for hidden-to-visible transitions. Definition and
caller inspection, plus review of the existing `fwlive-rules-map` and
`fwlive-poll-coordinator` suites, confirm that `prepared` is the production
rpcd path, the consumer splits the four tab-separated fields, the caller
processes labeled records before unlabeled records, and the shipped view
supplies the resume callback. No implementation, ACL, or behavior changed.
This documentation-only disposition claims no new security mitigation.

**Proof and limits.** `manual`: inspected the existing producer, consumer,
coordinator callback, and view adapter. No tests were added or run for these
comment corrections. Existing runtime behavior and previously recorded proof
remain unchanged; this is not a new security audit or runtime verification.

### 2026-10-14 — #1278 WAN baseline restore read failure

**Scope.** `restore_wan_log_baseline` checks the `cat` status of the
saved marker separately from its contents. A failed read returns
nonzero before any UCI mutation and keeps the marker. An empty
successful read remains the valid originally-unset baseline. #1240
(failed write dropping a truncated marker) is unchanged.

**Delta (skill step 4, shell helpers).** Quoted path; no `eval`; no
command substitution of log or UCI content into a command string. The
read is `baseline=$(cat "$path" 2>/dev/null)` with the assignment
status tested. Host proof: `tests/fwlive-logging.test.sh` injects a
failing `cat` over a nonempty baseline (`2`) with current `log=3` and
asserts nonzero status, unchanged UCI, and a retained marker. Proof
class `host`. Full surface re-pass deferred: local restore-read
fail-closed, no ACL, DOM sink, or command-surface change.

### 2026-10-18 — #1322 Quint polling pilot

**Scope.** Host-only Quint specification, Node observation driver and pinned
verification tooling. The shipped coordinator, view, rpcd and ACLs are unchanged.

**Evidence.** `formal`: Quint 0.33.0 / Apalache 0.62.1 TLC backend checked the
polling invariant through five events (2,243 distinct states). `host`: 307 ITF
traces / 9,056 events matched the shipped coordinator; queue, epoch and disposal
mutations were rejected. Existing coordinator and view Layer 2 tests passed
separately. Pins include npm integrity and archive/jar SHA-256; the scoped
adm-zip override avoids its vulnerable transitive version.

**Boundary.** Initial visible state, two cadence values, explicit API events
and asynchronous runner completion; no unrelated poll entries or timer ticks.
The coordinator model does not prove view stale-result fencing or cancel RPCs.
No universal refinement, temporal-progress, real-time or installed-LuCI claim.
The model/implementation fidelity map owns the detailed domain and source map:
[`formal/poll-coordinator/README.md`](../../formal/poll-coordinator/README.md).
**Review evidence.** PR #1324 records the historical independent reviews and
reviewed heads, including changed-diff confirmations after rebases. CodeRabbit
identified a stale evidence sentence at `4bd5a245da1209b49b81877d4859c342c328fb9e`;
the documentation correction landed at `e9439c3a9419d4aa7fc5ed5ed0af457f830b711a`.
A CodeRabbit comment or skipped status is not itself the required independent
final-head approval. The PR's review record owns that gate; this paragraph does
not certify that every merged head received a pre-merge review.

### 2026-10-18 — #1322 post-review formal tooling follow-up

**Scope.** Host-only path selection, workflow structural checks, mutation
reporting and fidelity documentation. No shipped coordinator/helper, ACL, DOM
or release-payload change. Code under `core/` and shipped resource/helper paths
now runs formal checks conservatively instead of relying on an unrelated-code
allowlist that can become stale as the models expand. Documentation/locales
remain known-unrelated. Both formal jobs have a host structural guard against
a job-level `if:`, including rejected workflow mutations.

**Evidence boundary.** The three original implementation mutations must still
fail at their named observed contracts. Their retained prefixes are shortest
failing prefixes of those directed sequences, not global minima. The removed
stale-finish guard survives the declared API domain and is recorded separately,
not counted as a detected defect. The fidelity map explains its equivalence
argument and the sync-idle poll stub's absent timer/`e.r` behavior. Proof class
`host` for the structural/mutation replay checks; existing bounded `formal`
model-check evidence remains scoped to the unchanged model. Required-check
protection remains a separate owner setting. Full security surface re-pass
deferred because this delta changes only verification and its reporting.

### 2026-10-18 — #1322 expanded rollback observation conformance

**Scope.** Test-only provider capture, observation projection, generated input
schedules, and host generation-limit evidence. The shipped helper, ACLs and
rpcd contracts are unchanged; the failure-aware Outcomes transition relation is
reused without edits.

**Evidence.** `formal`: 57 positive traces passed TLC and three mutation
traces violated the required invariant. `host`: capture/projection, corruption
and generation-limit checks passed. Cases cover enable/disable, unset/explicit-off
baselines, later commit/no-op/failed stage/commit, and restoration/refusal/failure
outcomes. Provider observations rather than English logs select model actions.
Mutation and malformed-observation checks exercise missing generation advances,
wrong failure-state claims, contradictory JSON, missing later-call terminals,
and fatal-lock-history erasure. The generation-limit fixture exercises refusal
at 2147483646 under the real lock and rejects a weakened guard on host dash/ash.

**Boundary.** Finite fixtures and a stubbed UCI/reload boundary, not shell/model
equivalence or installed-service evidence. Host arithmetic is 64-bit, not a
32-bit runtime emulation. Source/action mapping, replay counts/bounds and
reproduction commands are owned by the
[rollback fidelity map](../../formal/wan-log-lock/README-wan-log-lock.md).
Final-head review and current-head CI execution are recorded on the PR.

### 2026-10-18 — #1322 rollback induction

**Scope.** Host-only proof runner and shared Outcomes action parameterization;
no shipped helper, rpcd, ACL, DOM or release payload changes. The existing
`formal-tlc` job adds the pinned Apalache induction check and retains diagnostics.

**Evidence.** `formal`: separate initialization, preservation and implication
obligations for idealized Nat history and deployed generation cap 2147483646,
plus no advancement from an invariant state at that cap. The value-only guard
must produce an invariant counterexample. `host`: B separately checks the
actual helper's cap refusal under dash and BusyBox ash (64-bit host arithmetic).
The runner verifies both archive and jar SHA-256 before execution; failures and
timeouts fail the gate. Final independent runner/CI review is recorded on its PR.

**Boundary.** Cooperating serialized writers and uninterrupted volatile
generation history; no direct-UCI-writer, reset-with-callers, provider-success,
liveness or universal shell-refinement theorem. The owning fidelity map is
[`README-wan-log-lock.md`](../../formal/wan-log-lock/README-wan-log-lock.md#inductive-rollback-safety-1322).
Full security surface re-pass deferred: this delta changes only verification
and its CI execution, not the shipped trust boundaries.


### 2026-10-18 — #1322 regex evidence disposition

**Scope.** Documentation inventory on base `629dd4a892`; the workflow delta
corrects only its F1–F5 comment. Runtime, ACLs, rpcd/shell helpers, solver pins
and gate execution are unchanged.

**Evidence.** Source inspection and file hashes bind the #571 targets and
immediate preprocessing dependencies to current bytes. The maintainer-approved
regexproof #652 research result is a route-local no-go, not product proof.
Existing bounded Z3 predicates, finite JS/shell replay and robustness evidence
retain their distinct limits in the owning
[Z3 verification guide](z3-verification.md#phase-d-disposition-1322).
The October inventory recorded a prefix-mirror hyphen-boundary mismatch.
#1457 aligns that boundary for the bounded F2 token domain and adds concrete
JS and BusyBox controls in F3. First-match/capture, preprocessing, general
case and UTF-16 correspondence remain open. The
[F2 scope note](z3-verification.md#f2-scope-note) and
[F3 scope note](z3-verification.md#f3-scope-note) describe the current evidence.

**Boundary.** No new local test run or installed-device evidence is claimed for
this documentation delta. The original as-written goal remains open, with U9
unchanged and no mirror substitute. Full security surface re-pass deferred:
no shipped trust boundary changed. Final independent review and CI evidence
belong to the PR record.


### 2026-10-18 — release tag formal sign-off

**Scope.** The release procedure now requires TLC, rollback replay, induction
and Quint on the exact clean release commit before tagging, with recorded SHA
and outcomes. The publish checklist links to the release document as owner.

**Evidence and boundary.** Documentation/source inspection confirms the four
commands match the existing formal runners. No formal checks or release were
executed for this documentation change. This is a maintainer procedure, not
new automatic tag enforcement; workflow execution, signing, ACLs and shipped
files are unchanged. Full security re-pass deferred because no execution or
trust boundary changed. Independent review and CI belong to the PR record.


### 2026-10-21 — #1365 successful slow-poll induction oracle

**Scope.** `tests/fwlive-rpcd-security.test.js` exercises the shipped rpcd poll,
filter, classifier, and adaptive helper through BusyBox ash. The fixture uses
matched jshn, a controlled clock, and stubs only the ubus and jsonfilter service
seams. No production poll, ACL, or session permission changed.

**Evidence.** The test asserts the persisted hot decision after a successful
900 ms sample, the exact line cap sent on the next actual
`ubus -t 5 call log read`, matching `effective_limit`, `messages_received`,
`shed` and `truncated` reply fields, and the expected recovery sequence. Five
healthy 20 ms samples recover from the 250-line cap through 500, 1,000, and
2,000. Adaptive decisions follow a sample sequence; the test makes no separate
inter-poll cadence claim. The
`FWLIVE_RPCD_TEST_SOURCE` test seam permits a temporary source-copy fault;
dropping successful samples at or above 800 ms fails because the successful
slow poll does not persist adaptive state. CI and the PR record the executed
commands and exact head.

**Boundary.** This is deterministic host orchestration evidence, not installed
logd/jsonfilter behavior, elapsed-time performance, or forwarding impact. The
fixture does not grant browser sessions `ubus log.read`; production RPC
permissions are unchanged. Full security-surface re-pass deferred because the
change affects only test evidence and its ledger entry.


### Native multiword prefix verdict detection (issue #1431)

For timestamped native nft prefixes, the classifier skips a multiword name
before scanning for verdict words, unless its first token is itself a verdict.
The generated AWK classifier follows the same rule. An IN/OUT-only line whose
only apparent verdict came from the name is now rejected because it has no
known action or qualifying packet-field combination. With that same prefix,
lines with SRC and DST still pass with an unknown action.
Prefix text remains data and shell invocation is unchanged. Host parser parity
and shell summary fixtures cover embedded words and existing fw4 and
verdict-first forms. The full-pass gate is not triggered by this delta;
independent final-head review remains due.

### 2026-10-21 — #1366 SDK index-filter failure oracle

**Scope.** `tests/feed-publish-copy-keys.test.sh` now calls the production
`feed_publish_stage_opkg_sdk` helper. A Docker shim records and checks the
helper's `docker run` arguments, including `--network none`, its four mounts,
the selected image variable, and the exact `sh -ec` payload. The fixture
executes that captured payload on the host after mapping only the fixed
`/feed` mount paths into temporary directories. SDK pin/readiness, tool export,
and Docker execution are controlled host seams; production release code and
workflow are unchanged.

**Evidence.** A dummy index tool and grep shim make the production filter emit
partial `Packages` output and exit 2. Staging returns 2, and neither gzip nor
usign is invoked or leaves a compressed index/signature. A valid-index control
reaches dummy gzip and usign and produces the expected files. The test confirms
the production helper passes its actual `sh -ec` payload to the Docker shim,
which captures and executes that payload. A temporary SDK-only mutation that
appends `|| true` to the filter fails the assertion that staging must reject
partial output with grep status 2; the unmutated source passes. The test is
already part of
`scripts/fwlive-test.sh` through its existing invocation of this test file.

**Boundary.** This is host evidence for helper orchestration, shell payload,
failure propagation, and call ordering. It does not prove Docker isolation,
container filesystem semantics, the real SDK's `grep`/`gzip`/`usign` binaries,
cryptographic signature validity, live secrets, or publication. No new signing
or publication trust boundary was introduced; the focused review checked the
existing key ignores, pinned workflow actions, and secret wiring. Full
security-surface re-pass deferred because the change adds only a host test and
its evidence record. Independent review and CI belong to the PR record.

### 2026-12-06 — WAN snapshot read and raced cleanup

**Scope.** Mutating Enable validates a fresh log value against the captured WAN
identity and confirms an empty read represents an absent option before saving
or reusing its recovery marker. A failed unlink after a raced commit no longer
suppresses the structured race response under shell errexit.

**Evidence and boundary.** Host fixtures exercise fresh committed values,
failed reads with and without a marker, unset values, and cleanup failure; the
operation still cannot make separate UCI commands atomic against a direct
noncooperating editor. The marker remains available when unlink fails.

### Rule target alias ownership (issue #1432)

The rpcd target map emits a case-folded alias only when the bounded rule-label
map assigns that alias to the same UCI rule. The view also stops target lookup
when an exact label has no exact target. This prevents an unrelated rule's
verdict from appearing beside a resolved label after a case collision. The
change preserves first-wins map limits and does not alter ACLs or rule actions.
Rule-label deduplication and target ownership use complete JSON member
boundaries, so a quoted nft prefix cannot masquerade as another member. Proof:
host fixtures exercise quoted prefixes, colliding names, missing targets, map
caps and view lookup. No new trust boundary or HTML sink was introduced. The full-pass
gate is not triggered by this delta; independent final-head review remains due.

### Native RPC package and route evidence

The package job checks each app payload and both 25.12 runtime payloads
against their committed ucode source paths and bytes. The
[native RPC validation guide](ucode-rpc-validation.md) records dispatch,
compatibility paths, and the authorization and privileged operations that
require runtime evidence. The comparison covers extracted `.uc` files only.
It excludes capability markers, ELF binaries, signatures and execution.
The shipped ACL, dispatch and publishing workflow are unchanged.

### 2026-12-19 installed C1 package switches across reboot (#1667)

- `lab` — The [installed 1-r6 switch](upstream-openwrt.md#replaying-the-installed-c1-switch-across-a-reboot)
  ran public → private → public on networkless 25.12.5 overlays. The first
  boot verified both signed fwlive indexes with pinned public keys, checked
  that the untrusted lab index failed, required the declared package conflict and
  exercised all six methods with the installed files. The second boot used
  the same disk and a different kernel boot ID. It preserved APK world, the
  installed package set, WAN configuration and marker bytes. The volatile
  WAN generation was absent and the applied nft rule was present before an
  explicit reload. A new HTTP session reached all four read methods. The
  app's removal hook then restored WAN before the companion was removed.
  Returning to the public packages and removing them restored the original
  package inventory, APK world and configuration.
- `manual` — Reviewed fixed reboot phase arguments, pinned inputs, the
  read-only fixture, the 0700 checkpoint directory and the temporary
  verification keys. Both directions rejected a private feed for the wrong
  profile before guest boot. The boot command used no NIC and a temporary
  writable overlay. The test covers a completed WAN transaction and clean
  reboot. Interrupted transactions, in-place replacement and forwarding are
  separate qualification work. The full audit remains deferred for this
  test and documentation delta.

### 2026-12-19 stock guest process trace preflight (#1667)

- `lab` — The [pinned short-512 probe](../evidence/issue-1667/controls.md#process-trace-preflight)
  completed on a networkless Q35 overlay with a read-only fixture. The stock
  kernel refused a read-only tracefs mount, and the debugfs tracing paths
  lacked the three scheduler events and per-CPU trace stats. The observer
  prerequisite remains blocked. The probe ends at interface availability.
- `manual` — Reviewed the stock-image pin, guest guards, fixed probes, private
  temporary mount and cleanup. Extracting the exact stock kernel offline
  found no embedded kernel config. The delta is limited to disposable guest
  inspection. The full audit remains deferred. Next, require a pinned
  tracing-enabled image and zero-loss proof on a known process tree before
  attempting event-based diagnosis.

### 2026-12-19 Rebuilt C1 qualification (#1667)

- Scope. Disposable test runners select the corrected private pair by hash.
  The archived pair keeps its original refusal check. No shipped code,
  permissions, methods or feed keys changed in this delta.
- Checks. The ACL harness, rpcd security tests and shell checks passed.
  Both architectures rejected swapped and modified inputs. Installed
  guests verified the launcher before component removal and recovered
  sessions and methods after repair without a source overlay.
- Evidence. The [rebuilt results](../evidence/issue-1667/rebuilt.md)
  contain timings and hashes. Raw traces, logs and key material stay
  private. Keep qualification on hold for loaded latency and the two
  earlier Poll exceptions. The full audit remains deferred for this
  test-only change.

### Poll row validation and encoding (#1687)

- Manual. The runtime still validates every row before classification.
  The four allowed metadata names and numeric bounds are unchanged.
  Unknown fields are discarded. The fixed format requires exactly the
  five known fields and encodes every value with `%J`. Sparse rows,
  summaries and the outer response keep the recursive encoder.
  No changes to session checks, privileges, worker lifetime or admission.
- Host. The installed-worker test compares exact output to Python JSON
  with summaries on and off, all 16 metadata shapes, shuffled input
  order, control characters, Unicode and maximum integer values.
  Invalid metadata on an unrelated row rejects the whole sample.
  Complete rows at 4 MiB pass. One extra byte fails silently.
- Lab. The [row processing pilot](../evidence/issue-1667/row-cost.md)
  exercises the same two modules under concurrent load in a disposable
  guest. This does not qualify a new package. Keep the performance
  hold on #1667. Defer the full audit because the change stays inside
  existing validation and output boundaries.
