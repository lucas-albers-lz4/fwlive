# Direct logd poll contract experiment

This host-side test exercises three seams for the OpenWrt 25.12.5 direct
`log.read` path. It adds no rpcd object, ACL, package dependency or request
handler.

- Authorization queries the existing `fwlive.poll` and `log.read` grants on
  one validated session. A literal false response returns
  `poll_access_denied`. An exception, missing response or nonboolean reply
  returns `poll_auth_unavailable`.
- The limit accepts positive integer or decimal string input from
  `addresses[0]`. It defaults to 50 and caps at 2,000, including overlong
  decimal strings. This typed seam defaults on booleans and objects where
  the shell's jshn variable coercion or object access can differ.
- The typed logd check accepts a real array within the requested line count
  and produces bounded rows for the existing generated AWK classifier.
  A malformed row invalidates the response in this experiment. Row fields
  outside logd's `msg`, `id`, `priority`, `source` and `time` are stripped.
  Only the classifier output would be suitable for caller replies. The
  test confirms that a nested, firewall-shaped field cannot promote an
  unrelated top-level message, checks millisecond time and ID zero, and
  compares classifier output against the mixed and 2,000-row fixtures.

### Bounded executable adapter (#1503)

Run `test-contract.sh` as described below. It invokes `poll-stdin.uc` with
a trusted classifier spec and a fixture path as its first two arguments. The
driver supplies a fixed synthetic session and synthetic grants. It never
connects to ubus and must stay outside the package.

`adapter.uc` exposes `pollOnce(input, trustedSid, checkAccess, openLog, classify, state, disabled)`.
The host contract processes one EOF-delimited request per invocation.

1. Read at most 16 KiB plus one overflow byte from stdin before decoding
   the request. This provisional budget matches the native DNS lab. Reject
   oversized, malformed and non-object inputs with `poll_invalid_request`.
2. Check both read grants against the caller's trusted session. A body
   `ubus_rpc_session` cannot supply or override that session. Only the
   requested line count influences the plan.
3. After authorization, call `openLog(plan)` once. Its caller owns the
   stream and should request `plan.lines` rows. Limit the serialized log
   stream to 4 MiB before JSON decode using the same one-byte overflow
   check. Reject bad reads and invalid batches with `poll_read_failed`.
4. Project the full sample and apply the guest's 64 KiB serialized payload
   budget including summaries and adaptive metadata. The driver emits that
   JSON without a newline. An oversized result returns `poll_reply_too_large`.
   All errors carry an empty log and omit the successful sample count.

The tests cover all three exact limits and one byte over, same-session
authorization, short reads, a conflicting body session, hot state and
failed batches. The default driver starts without state. For an executable
integration, a shared owner must supply the snapshot, retain the plan
passed to `openLog` and apply successful timing feedback against the latest
state. Failed reads and rejected replies must leave recovery unchanged.

The byte checks govern the two supplied streams. They do not bound a
previously decoded ubus message, peak memory, read duration or the outer
RPC envelope. Trusted session provenance, live transport limits, admission,
cancellation, legacy sources and package tests remain separate work.
The provisional errors need comparison with the public RPC contract.

### Shared feedback across executable invocations (#1503)

The host contract also runs `test-shared-feedback.sh` with independent
ucode processes. The fixture creates a private directory, a stable lock
file and an initial state file containing exactly `null`. Only the host
harness supplies these optional arguments after the fixture path.

- `--shared DIR measured` measures a real monotonic interval in each
  worker. Timing starts just before opening the log fixture and ends after
  validation, selection, summary generation and the serialized size check.
  It excludes process startup, request decoding, synthetic authorization,
  state loading, planning, fixture close, feedback publication and stdout.
- `--shared DIR MS` uses the directory for state and injects an elapsed
  time in milliseconds. Use `none` for a missing clock. Feedback status
  goes to stderr, separate from the serialized sample.
- `--disabled` ignores shared state, uses the requested size within the
  usual limit and emits `adaptive: 0` without cap, truncation or shed
  metadata. The test compares the fields with the shipped shell helper.

Each invocation reads a complete snapshot before planning. It holds no
lock while reading or classifying logs. After a successful sample, the
worker takes a nonblocking exclusive lock on the separate lock file,
retrying up to ten times with 5 ms sleeps. It rereads the latest state,
applies `recordPoll` to the retained plan and publishes any update by
closing a sibling temporary file, comparing its complete contents to the
serialized state and renaming it. The readback avoids relying on inconsistent
`flush()` results across ucode builds. Only a lock holder can
reclaim a temporary file left by a previous writer. A busy lock skips
feedback and preserves the sample. There is no unlocked write fallback.

The test blocks one worker in a FIFO read, publishes a hot result from
another process and releases the stale healthy read. It checks that a
reader holding the old inode still sees the previous generation. Failed
reads, malformed batches, oversized replies, an unavailable clock and a
contended lock leave the hot state intact. Subsequent successful workers
recover through 250, 277 and 500 rows.

A second FIFO case supplies a complete small log object but withholds EOF.
GNU timeout gives that one host worker three seconds to finish. A peer
must publish a hot decision before the timeout. The interrupted worker
must leave no reply, feedback message or temporary file, and the next
worker must use the peer’s cap and publish its own healthy result.
This exercises external cancellation of a direct host process. The
installed transport still needs its own deadline and recovery tests.

Measured mode shares the dispatcher’s `clock(true)` conversion. Two
nonzero centisecond samples produce an elapsed time in 10 ms increments.
Equal samples count as zero milliseconds. Missing or backwards readings
skip feedback. The test holds a FIFO open for a second after the worker
starts its log read. It checks that the recorded duration includes the
delay, a missing fixture, malformed batch and oversized reply all leave
the hot snapshot unchanged, and a new worker uses the 250-row hot cap.
The test uses no upper latency threshold. The enclosing harness timeout
guards the test process only.

This fixture assumes a trusted private directory. It does not test live
logd latency, installed request deadlines, crash durability, restart policy, sharing
with DNS or compatibility with the installed state file.
The fixture accepts a valid
1,024-byte snapshot. The tests verify that an extra byte, malformed JSON or
a zero limit stops the worker without a reply or a change to the state file.
Filesystem I/O and scheduler delays
are outside the lock retry budget.

### Bounded classifier seam

The lab policy rejects an entire batch if any row is malformed, including a
mixed batch with otherwise valid records. It does not silently return a partial
snapshot. The limit is 2,000 rows, 1,024 bytes per message, unsigned 32-bit
IDs, priorities and sources, and a nonnegative integer timestamp. Extra fields
are discarded. The serialized logd input and classifier reply are each capped
at 4 MiB; the intermediate serialized rows are capped at 4 MiB as well. The
reply check validates the envelope, row count and received count. The AWK
classifier remains trusted code; this is not a general validator of arbitrary
classifier output.

The host drivers apply the byte cap incrementally to stdin before parsing.
The reader requests at most 4 KiB at once and checks at most one byte beyond
the cap. The fixture covers exact-cap input, over-limit input and read failure.
The native ubus probe still needs an input byte limit before decoding.

The host contract passes five fixture batches through the typed seam and the
same generated classifier as the shell, then compares complete JSON replies,
including row order, message content and summary verdict counts.

The same test separately compares the native selector with the shipped AWK
decisions for all five fixtures (2,034 rows). It checks ordered row contents
and received counts, then compares full replies with summaries on. A mixed valid
and invalid batch must fail before any classifier call.

### Adaptive recovery on a host

Run `test-adaptive.sh` with BusyBox ash, OpenWrt `jsonfilter`, `jq`, ucode
with its fs module and a matched host `jshn` installation. Set
`FWLIVE_JSHN_SH` to the installed library and include the corresponding
`jshn` binary and `jsonfilter` on PATH.

The native `UCODE_BIN` lane in `scripts/fwlive-test.sh` and the adaptive
harness both run `test-policy.sh`. It can also run separately
with BusyBox ash, jq and ucode with its fs module. This comparison
replays request starts and completions against the shipped shell and
`adaptive.uc`. It checks the planned size, shed flag and retained cap,
then all seven state fields after every event. Cases cover threshold
boundaries, integer rounding, rejected samples and out-of-order completions.

The native policy runs in memory with adaptive mode enabled. Start with
null state, keep each plan with its request, and pass the latest shared
state to `recordPoll` on completion. Skip recording on failure or supply
null instead of an elapsed time. The disposable guest dispatcher uses the
same policy for full samples only.

The original comparison uses the shipped adaptive planner and reply merge in both
lanes. It replaces the log source and clock with deterministic fixtures
and swaps only the classifier seam in the ucode lane. Both lanes process
a hot sample, a failed read and twelve healthy samples drawn from the
2,000-row fixture. The test compares complete replies and final state,
including shed flags and the return to the requested cap. A separate
ucode-lane test verifies that rejecting a mixed malformed batch does not
clear hot shedding.

Persistent state, in-flight logd cancellation and repeated forwarding
measurements under saturation remain open before packaging.

Run with ucode, its fs module, Node.js, tar, jq, BusyBox ash and awk,
`flock`, `mkfifo` and `timeout`:

```sh
experiments/ucode-rpcd-poll/test-contract.sh
```

Use `UCODE_BIN` and `UCODE_MODULE_DIR` if the host interpreter and modules are
outside their default paths. Set `UCODE_BIN` explicitly (even to `ucode` on
PATH) to run both this contract and the reverse DNS suite in the BusyBox
awk lane of `scripts/fwlive-test.sh`. The latter also needs the 25.12 host
jshn installation. For a separate module directory, pass a quoted search
pattern such as `UCODE_MODULE_DIR='/path/to/modules/*.so'` to ucode.

The disposable guest probe below exercises a temporary native handler.
The packaged handler and legacy file and CGI paths
remain separate work.

## Role contract and installed verification still required

The host test models four distinct session IDs across both combinations of
`fwlive.poll` and the experiment's injected log-read decision. It repeats
the matrix with WAN write permission present and absent, checks that every
lookup uses the same session, and checks the shipped ACL keeps poll in read
scope and WAN changes in write scope. This exercises injected decisions only;
it does not authenticate a session or establish any installed role grant. In
particular, do not grant sessions `ubus log.read` to reproduce this model.

The same host suite runs `test-dispatch.uc` against the dispatcher used by
the guest. It pairs each of the four read roles on a count request with
each role on a concurrent sample request. Each of the 16 pairs uses two distinct synthetic
sessions. Both app checks complete before any System Log check, then the
pending log checks complete in reverse order. The test checks the session
on each lookup, the exact reply for each caller and reuse of both slots.
Only a caller with both grants can cause a log read. This models direct
logd access only. The older releases use different stock permissions.

Before packaging a replacement, use separate authenticated HTTP sessions on
supported releases and verify both, either, and neither read capability. The
same trusted session must bind both checks; a write-only difference must not
change read access, and read access must not imply WAN writes. Exercise the
actual legacy file and CGI paths with their real stock System Log permissions,
including partial grants, denied sources and authorized live/file markers.
Record the release, package and role setup, results and cleanup. The existing
`scripts/qemu-acl-session-smoke.sh` and its source-contract test provide a
starting point; they do not prove an uninstalled native replacement. Keep the
current ACL scopes and independently review the installed handler and matrix.

### Existing installed baseline evidence

These are baseline tests of the shipped shell handler, not proof of an
installed native replacement. The cached stock-role smoke reports record
successful source-specific System Log polling and denial of WAN writes for
read-only roles on x86/64 OpenWrt 23.05.5 and 24.10.8. The 23.05.5 run
used source `9be15cee305c309e0a9001d9211ee078e00861d5` and IPK SHA-256
`f025cf415e8225f2f044ce6466493c8edd795457870433b72820b5a64a2bc8b1`;
its wrapper recorded matching pre/post state. The 24.10.8 report used
source `d6320923553b8158eafb24a551f78cbd7d8762bf` and records restored
rpcd and system backup hashes; the cached IPK SHA-256 is
`26032c76fa1e250324fab6d13a3a0a761a6ced8bd9103ce51fcefbc9ffa6001a`.

A separate 25.12.5 x86/64 baseline run used source
`de35a1ccc402d15fc3418def835b6310324b636a` and APK SHA-256
`132006a2db76cca0dc26046c80dd35e8473517e42db164851b23149f48e4f2f9`.
It passed stock-role source-specific polling and its wrapper recorded clean,
matching before/after hashes. The prior harness also exercised synthetic
roles with temporary ACLs; that is historical evidence, not a proposed ACL
change. The shipped fwlive ACL remains unchanged. No new legacy guest run
was made: the existing harness creates temporary ACLs and does not offer a
stock-only, no-ACL-change mode. All installed replacement checks above remain
open.

## HTTP session binding on the guest

A temporary native method on the 25.12.5 guest declared
`args: { ubus_rpc_session: '' }`. Two independent delegated accounts each
received their own authenticated HTTP envelope session inside the handler.
The probe compared sessions without printing them. Both calls reported
`root/root` in `request.info.acl`. The reader could not invoke a write-only
method, and an anonymous request could not invoke the reader method.

uhttpd rejected `ubus_rpc_session` supplied in the HTTP call body, including
the same session, another live session, an invalid session and null. Direct
root ubus calls reached the handler with null when omitted or the supplied
string when declared. An explicit null failed argument validation.

For the installed poll method, use the session argument from the trusted
uhttpd ingress and recheck both grants against it. The argument alone and the
ubus peer metadata cannot establish that the caller came through uhttpd.
Keep the local ubus access boundary in the installed test.

## Guest evidence

In the isolated x86/64 OpenWrt 25.12.5 guest (r33051-f5dae5ece4), the
ucode 2026.01.16~85922056-r2 interpreter and v0.1.61 package classifier
processed the mixed sample (8 input rows, 5 firewall rows) and the 2,000-row
sample (1,250 firewall rows). A root-only ucode ubus call to stock
`log.read` with `{lines: 50, stream: false}` produced 50 accepted input
rows and zero firewall rows from an idle guest, with no unrelated messages
emitted. This observes the actual decoded stock logd shape. The controlled
fixture supplies the positive firewall classification case.

### Guest classifier measurements

A disposable x86/64 OpenWrt 25.12.5 QEMU guest (2 vCPUs, 512 MiB) ran
ten paired passes per fixture with the installed 0.1.61-r2 classifier.
The pipeline below uses the fixture's known row count for both arguments.
Run in the directory containing the three lab ucode files, setting
`count` to 8 for logread-mixed.json or 2000 for logread-2000.json.

```sh
set -eo pipefail
ucode -S test-input.uc "$count" |
	LC_ALL=C awk -v MODE=json_reply -v SUMMARY=1 -f /usr/libexec/fwlive-is-firewall-event.awk |
	ucode -S test-reply.uc "$count"
```

Feed the same file to the pipeline script and /usr/libexec/fwlive-log-filter.sh.
Measure each with BusyBox `time -f '%e %U %S %M'` and compare parsed JSON
with sorted object keys. Both outputs matched, including array order.
The mixed fixture runs finished within one 10 ms timer tick of each other.

| 2,000 rows | Median / max wall ms | Median CPU ms (user + system) | Max reported RSS KiB |
| --- | ---: | ---: | ---: |
| Shipped filter | 1150 / 1160 | 1120 | 3456 |
| Lab pipeline | 1205 / 1230 | 1335 | 5452 |

Joining the encoded rows once reduced the isolated input stage from
140–150 ms to 30 ms over four paired runs with byte-identical output.
The complete lab pipeline still used more CPU and memory. RSS is the
reported high-water mark, not a sum of simultaneous process footprints.
This measures CLI processes and pipes with file input. Installed rpcd,
live logd, forwarding under load and low-power hardware remain unmeasured.

## Installed poll probe on 25.12.5

Use a disposable, isolated, single-user Q35 x86/64 OpenWrt 25.12.5 guest with
stock LuCI, rpcd-mod-ucode and the 0.1.61-r2 package installed. This test
temporarily changes rpcd logins and normally restarts rpcd twice. Use a fresh guest
with no active users. Discard the overlay if cleanup is interrupted.

The host bundle script requires Node.js and tar. It exports the current
`CLASSIFY_SPEC` from core and includes the existing native classifier.
From this directory, with `guest` set to the guest SSH alias, run

```sh
sh guest/bundle.sh |
	ssh "$guest" 'mkdir -m 700 /tmp/fw1502 && cd /tmp/fw1502 && tar xf - && sh roles.sh --disposable-qemu'
```

The disposable ACL grants access to `fw1502.count` and `fw1502.sample`.
Each account also receives its selected existing roles. No package ACL
changes. The script checks grants returned by normal HTTP login, including
both WAN permissions without invoking a mutation. Both methods require
two affirmative permission checks on the same uhttpd session before
reading the most recent 50 rows. It defers each check so rpcd can answer
requests to its own session service. Only the account with both app read
and stock System Log read received data. Neither, either alone, and an
app writer without System Log read all received explicit denials.

The count method returns only the total and selected row counts. The sample
method returns adaptive metadata, ordered firewall rows, received count and a
summary for a nonempty selection. It validates the whole batch first. If
the ucode JSON payload exceeds 65,536 bytes, the caller gets an error
without partial rows. This budget excludes the JSON-RPC envelope and
does not bound the incoming ubus buffer before decoding. Host tests cover
the exact byte limit and one byte over.

The harness emits a firewall event and an unrelated message. It compares
the parsed sample with the installed shell filter on an adjacent logd
read plus the expected healthy metadata (adaptive enabled, effective
limit 50, no truncation or shedding). Use an idle guest because a changing log window can cause a
mismatch. No log messages are printed by the harness. After each run it
checks rpcd, firewall and application ACL hashes and removal of the
temporary object.

### Shared feedback across rpcd restart (#1503)

Append `--shared` after `--disposable-qemu` to use a private state file in
the harness work directory for full samples. The test performs one extra
rpcd restart. It uses the temporary object above and the real log service.
No HTTP argument selects the state path, window or timing mode.

The five login roles run first. The dispatcher reads the latest snapshot
only after both grants succeed. Count requests and denied samples must
leave the state unchanged. An independent ucode process checks the measured
state and injects a 901 ms sample with a 25-row plan. This deliberately
creates a hot decision. The harness restarts rpcd, checks that its PID
changed and logs in again. Both subsequent samples must match the installed
shell filter on a 25-row logd read and report the reduced cap and hot state.

During the first sample the harness holds the publication lock. The guest
dispatcher makes a single nonblocking lock attempt and returns the sample
without changing the hot state. The second sample runs after unlock.
A separate process validates the new snapshot. Its duration comes from
the monotonic dispatcher clock with 10 ms resolution, so it cannot equal
the injected 901 ms. State I/O itself remains synchronous. The host tests
also check that invalid snapshots prevent a read and that publication
failure preserves a successful reply.

Two runs on disposable OpenWrt 25.12.5 Q35 passed, including cleanup.
The last samples measured 10 ms and 0 ms. A zero value means both clock
reads fell in the same tick. These timings cover the deferred log read
through rendering and the reply size check. They exclude HTTP, login
and state publication. This checks rpcd restart only. Reboot persistence,
end-to-end deadlines, pre-decode ubus limits and package integration
remain open.

### Concurrent requests and recovery

Both methods share two slots. The ubus connection requests one second
per deferred operation and the HTTP client times out after five seconds.
Neither setting proves immediate cancellation when a caller disconnects.
The host dispatcher test holds two requests, rejects a third before any
further bus work, and completes the first pair in reverse order. It also
checks slot recovery after denial, callback errors, synchronous completion,
duplicate callbacks and a caller going away. The same deterministic test
passed on guest ucode.

Append `--parallel` after `--disposable-qemu` to launch eight authorized
clients against the same sample and check a subsequent serial request.
The harness requires at least one matching reply and accepts only exact
matches or explicit busy replies. Scheduling determines how many overlap.
Two guest runs returned five matches and three busy replies, then four
matches and four busy replies. The next serial request succeeded each time.

This temporary fixed-window probe relies on the local ubus trust boundary.
It does not replace the shipped method. Legacy sources, adaptive limits,
transport bounds and cancellation still require work.

### Adaptive dispatcher on OpenWrt 25.12.5

The sample timer starts after both permission checks and ends after
rendering and checking the JSON budget, including adaptive fields.
The dispatcher keeps state in memory until restart. Errors, missing or
backward clock readings and count requests leave the last decision intact.
The HTTP window stays at 50, below the 250-row hot cap. This exercises
timing and metadata but cannot demonstrate a reduction from 500 rows.

Run `ucode -S test-feedback.uc` in the extracted guest bundle or run the
host contract suite. This separate replay uses synthetic logd responses,
a 500-row window and a controlled clock. Both host and guest reproduced
the 500 → 250 → 277 → 500 recovery sequence. A delayed completion at the
old window preserved the current hot decision. Neither window size nor
clock is configurable by the HTTP caller.

On a disposable Q35 guest (2 vCPUs, 512 MiB, fwlive 0.1.61-r1), all
five roles passed. The eight-client burst returned four matches and four
busy replies, followed by a successful serial sample. All 500 samples in
a separate idle-guest run matched. rpcd RSS was 2,308 KiB before sampling,
2,416 KiB at calls 100 and 500, and peak RSS was 2,504 KiB. Both runs
verified cleanup. These observations do not cover forwarding load.

### Installed recovery replay

On a separate idle disposable guest, add `--recovery` to the roles command.
Only this mode installs the alternate dispatcher wrapper. It sets a 500-row
request window, supplies a deterministic clock, and injects a read error
and a malformed row after successful logd reads. HTTP callers cannot
select these settings. Run this on a fresh guest with room for at least
500 short log entries. The harness seeds 510 unrelated rows before the
mixed pair and requires exact row counts on every successful sample.

On OpenWrt 25.12.5 with the 0.1.61-r2 candidate, two runs passed the five
login roles and cleanup checks. The first 500-row read was timed as 900 ms.
The next two polls returned only the expected error. The next success
still reported hot shedding at 250 rows. Healthy polls then read 277 and
500 rows. The successful payloads matched the shell filter on adjacent
reads plus the expected adaptive fields. This demonstrates state retention
through installed HTTP calls with scripted feedback. Natural overload and
a real logd service outage remain separate tests.

### Real logd outage on the disposable guest

Use the guest procedure above with `--logd-outage` after
`--disposable-qemu`. This mode stops the OpenWrt log service and discards
the guest log buffer. Use only a throwaway VM. The exit trap attempts to
start the service again if the check is interrupted.

After a successful sample the harness stops the service, confirms the
ubus log object is absent and repeats the same HTTP request three times.
Each response must contain only `poll_unavailable`. A leak of either
admission slot on every failure would make the third request busy. The
harness confirms the object is still absent, starts the service, waits
for reads to succeed, emits a mixed pair and compares the same session's
next response with the shell filter. rpcd must retain its original PID.

This passed on the 25.12.5 guest with the 0.1.61-r2 candidate, including
all five roles and the cleanup checks. It covers service absence at
dispatch. The separate replay injects a failure after dispatch.

### Delayed log reads on the disposable guest (#1503)

Run `sh roles.sh --disposable-qemu --deadline` in the extracted guest
bundle. Use a fresh isolated guest. This test pauses the guest's single
logd process for several seconds. The ubus object stays registered.
The exit trap attempts to resume the original process before cleanup.
A background guard ignores HUP, INT and TERM and attempts a resume after
15 seconds if still armed. Both paths check the PID, process name and
start time. Discard the guest if the run is interrupted.

After an authorized HTTP sample, the helper seeds a hot 25-row cap in
the private shared state. Three consecutive requests must return only
`poll_read_failed` while logd is paused. Each HTTP fetch must take
900–3,000 ms around the one-second deferred read timeout, below the
five-second client timeout. An immediate failure, a busy reply, partial
data or a client timeout fails the check. The harness checks the saved
state after each failure and again after resuming logd and draining
queued reads. The next sample on the same login must use the hot cap,
match the installed shell filter and publish measured feedback without
a daemon restart.

An initial run on Q35 KVM (2 vCPUs, 512 MiB, OpenWrt 25.12.5
r33051-f5dae5ece4, fwlive 0.1.61-r1) measured 1,010, 1,010 and 1,020 ms.
The recovery read and render completed in the same 10 ms clock tick.
This checks a stalled read with responsive session checks. It does not
establish a deadline across all RPC stages or prove cancellation on
HTTP disconnect. Host tests separately inject a late success callback
after each timeout and check the error shape and timing boundaries.

### Deadline across deferred poll stages

The live disposable probe uses the ucode `uloop` module to arm one
two-second timer before the first grant check. The request shares that
timer across both grant checks and the log read. The one-second deadline
for each ubus call still applies. A timeout returns only
`{ "error": "poll_timeout" }` and keeps the admission slot occupied until
the outstanding local ubus callback completes or times out. A late
callback releases that slot once. It cannot launch the next stage, render
rows or record successful feedback. The synthetic recovery replay still
uses its own injected timing.

The dispatcher also checks the remaining budget before launching a stage,
on callback entry and after rendering before publishing feedback. The
timer cannot interrupt synchronous work in the event loop. This change
bounds the asynchronous request path in the lab. Cancellation on HTTP
disconnect, pre-decode ingress limits, synchronous filesystem work and
the packaged handler are separate checks.

The host dispatch fixtures simulate expiry at each transport stage,
failed timer setup, a callback arriving at the deadline, and rendering
that runs past it. They verify that a timed-out reply leaves the slot
occupied until the deferred call drains and that neither a late grant
nor a duplicate callback can advance the request.

On the disposable 25.12.5 guest, the existing delayed-log HTTP fixture
returned three `poll_read_failed` replies in 1,010, 1,000 and 1,010 ms
with the new timer present. It preserved the hot feedback and recovered
on the same session. The rpcd, firewall and packaged ACL hashes matched
after cleanup. A separate native uloop probe with synthetic delayed
callbacks recorded two timeout replies at 2,002 ms and verified slot
retention and reuse, with no late render or duplicate response. The
synthetic probe exercises the timer and dispatcher together. The HTTP
fixture exercises the existing one-second ubus read deadline.

### Native filter behind the installed poll method (#1502)

On a disposable OpenWrt 25.12.5 Q35 guest with fwlive installed and fresh
adaptive state, run
`sh roles.sh --disposable-qemu --installed-filter` from the extracted
`/tmp/fw1502` bundle. This mode uses the existing `fwlive.poll` method
and five stock-role combinations. Both authorized calls ask for 500 rows
and start from the same hot state, which plans a 250-row read. The harness
captures that logd window, verifies it stays stable across the shell call,
and checks that the native filter receives those exact bytes.

The comparison checks the compact filter reply against the installed
shell filter on the captured input. A separate check compares the full
HTTP replies, including the hot-plan metadata. Each authorized call
publishes a validated adaptive feedback record. The four denied roles leave the state and
native invocation count unchanged. After unmounting the fixture filter,
the harness removes its adaptive files and verifies the six method
signatures and the installed filter, firewall, rpcd and ACL hashes.
Discard the guest after the run.

The native worker reads the serialized logd body. It validates all rows
before classification, preserves order, and returns a compact reply in
the shape consumed by the existing adaptive merger. It honors
`FWLIVE_SUMMARY` and applies the prototype's 4 MiB limit to each of its
input stream and compact reply. The adaptive fields appended by the shell
are outside that worker limit. Invalid or oversized batches return the
existing `filter_failed` shape without partial rows. The installer
supplies the root-owned classifier spec.

On a fresh official 25.12.5 x86/64 Q35 overlay with the v0.1.61-r1 APK,
all five roles passed. The response with both grants matched the shell
reply, and the invocation count stayed at one through all four denials.
After rpcd restarted, the six method signatures matched independently
of the object ID. The cleanup verified the installed filter and config
hashes, and the guest shut down. The fixture bundle SHA-256 was
`66966cb3d37f7d88727c1b72019afb6ba9293c1c8aa8b52799504514383ea43e`.

The executable poll owner still performs authorization, selects the
source, and retains adaptive feedback. The shell still receives the logd
body before the worker reads it. These checks do not bound ubus decoding
or show a native replacement for the legacy file and CGI paths.

The matched-state repeat used a network-disabled overlay of the same
25.12.5 Q35 guest with the v0.1.61-r1 APK. Two selected rows in the
250-row window produced matching compact and full HTTP replies. All
five roles, the single native invocation, cleanup and poweroff passed.
A preflight run also rejected and preserved an existing adaptive state
file. The fixture bundle SHA-256 was
`0798957fdcdc6140ee092b0c50cec8afbe86210c538c3b2dc313d055305dbfc4`.

### Bound the log reply before shell buffering (#1502)

The disposable overlay replaces the direct logd read in the installed
executable with a ucode collector. Run
`sh reply-overlay.sh --disposable-qemu` from the extracted guest bundle
on an isolated, idle 25.12.5 Q35 guest with fwlive installed. The
harness temporarily configures a 1 MiB log ring, compares paired reads on
the same captured window, and runs the five stock HTTP roles through the
installed owner.

The collector gives its immediate child an inherited, unlinked
temporary file and a BusyBox ash file-size limit of 4 MiB plus one
512-byte block. The extra block distinguishes overflow from a valid
4 MiB reply. `system()` supervises the fixed source command with a
configured 5.5-second timeout and returns its exit status. The collector only publishes a
size-checked successful reply. The installed modern caller accepts
status 0. The host contract also exercises status 3 when explicitly
permitted for the legacy file worker. A separately supervised BusyBox
`cat` publishes the spool with a configured one-second timeout. A caller discards
its capture if publication fails, including after a partial pipe write.

Host tests check exact-cap and one-byte-over replies, ignored file-write
errors, signal exits, status 3, stdout closure before exit, stalled direct sources,
and a blocked output consumer. The 25.12.5 overlay matched the stock
JSON byte for byte on these windows.

| Rows | Serialized bytes |
| ---: | ---: |
| 50 | 6,666 |
| 500 | 66,516 |
| 2,000 | 264,217 |

The authorized poll matched both the compact filter result and the full
HTTP reply from the same adaptive seed. When logd stopped, the same
authorized session received `log_read_failed`, feedback stayed intact,
and the filter invocation count did not change. The other four roles,
cleanup and guest poweroff passed. The bundle SHA-256 was
`e69301e589c66368134ca375cef91c2cb5387702441d1eb9beca7fde700081c2`.

Separate disposable 23.05.5 and 24.10.8 guests ran the same collector
on the installed legacy handler. The source overlay replaced each
direct `system()` capture with `captureReply()`, kept the original
timeouts and source revalidation, and called `publishReply()` after
revalidation. Only the configured-file worker admitted status 3.
Both guests passed the stock app and System Log role checks and live
fallback. On 24.10.8 a 645,042-byte regular file produced a
555,575-byte status-3 reply. The original and collector results matched
byte for byte, including the HTTP file identity, size, truncation and
649 received rows. Both guests restored the original executable and
configuration hashes and six signatures before poweroff.

The spool bounds the serialized bytes after the stock CLI formats the
reply. The kernel file-size limit is per local producer, and the
unlinked file is released with its descriptors. Upstream frame
allocation, concurrent memory cost, whole-request deadline and
cancellation across owner loss remain separate package checks.
An inert host producer survived forced exit of its collector. The
fixture terminated that owned process afterward. Package activation
needs a supervisor that handles owner loss, along with target-specific
timeout and resource checks.

A native libubus callback could check the data blob before JSON
formatting. The receive path already materializes the transport frame,
and logd builds the non-streaming reply on the server. A later native
reader would still need both a serialized-output limit and an outer
worker deadline. [Pinned libubus receive path](https://github.com/openwrt/ubus/blob/24864e7840b3a02a9ef76284a373f6b2f00b8a9b/libubus-io.c#L224-L307) ·
[Pinned logd reply path](https://github.com/openwrt/ubox/blob/6f78fa496bf36c55864a41e353df7d13f04b1077/log/logd.c#L85-L162)

### Installed poll owner-loss check (#1502)

The lab launcher binds over the installed executable and delegates the
existing RPC interface to a copy of the packaged owner. For poll, that
owner uses an explicit exec inside the reply capture, so the collector
is its direct child. The launcher attaches a parent-death signal at
each edge from rpcd to the poll owner, collector and fixed log source.
It also guards the direct publisher. The installed session and source
authorization checks still precede the collector. [Linux parent-death
signal semantics](https://man7.org/linux/man-pages/man2/PR_SET_PDEATHSIG.2const.html)

Build both launchers with the pinned 25.12.5 x86/64 SDK and mount the
`owner/` directory at `/src` and an output directory at `/out`.

```sh
docker run --rm --network=none --entrypoint /bin/sh \
  -v "$PWD/experiments/ucode-rpcd-poll/owner:/src:ro" -v "$out:/out" \
  ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2 \
  /src/build.sh
```

Stage the lab bundle and both launchers on an isolated, disposable 25.12.5
x86/64 Q35 guest with the v0.1.61-r2 APK. From the extracted
`/tmp/fw1502` bundle run the matched comparison.

```sh
sh owner-pair.sh --disposable-qemu /path/to/guard /path/to/guard-control
```

The paired runner uses the same lifecycle fixture for both builds and
requires the original package, configuration and six signatures to be
restored after each run. Each run checks logging status, the five stock
roles and recovery over loopback HTTP. The control build skips parent-signal
arming and retains the expected-parent checks. Its lifecycle assertion
requires all three tracked poll processes to survive for two seconds after
the old rpcd is gone while the original logd is still paused. The guarded
build requires all three to be gone within that window.

To run the guarded check alone, use
`sh owner-overlay.sh --disposable-qemu /path/to/guard`.

The fixture paused the guest's logd and observed the old rpcd, poll
owner, collector and ubus client in the same request's parent chain.
That chain was gone at the first check after stopping rpcd, while the
original logd was still paused. A new rpcd and fresh authorized
session recovered after logd continued. The control built from the
same launcher with parent-signal setup omitted left the owner,
collector and source alive after the two-second check even though
rpcd had exited. Both runs used the same packaged interface and
checked for restoration of the original executable, role configuration
and method signatures. The lifecycle fixture removes the adaptive state
and lock it created after its tracked workers exit.

The host test checks the argument and parent guards, fixed byte
publication, and termination of a blocked publisher when its parent
exits. The stripped launcher was 14,368 bytes on x86/64. Arm64 and
PowerPC SDK builds also succeeded. The installed lifecycle proof covers
the direct modern poll chain on the exercised x86/64 guest. Legacy
source supervision, arbitrary descendant trees, remote logd
cancellation and device resource measurements remain separate checks.

### Installed poll admission comparison (#1502)

The modern poll owner checks both stock session grants before trying
either of two nonblocking file locks. A full pool returns `poll_busy`
before poll planning, log reads or adaptive feedback. The inherited
descriptor holds the slot for the owner and its worker processes. The
guest fixtures keep both slot inodes stable until tracked work finishes.

Run `python3 experiments/ucode-rpcd-poll/guest/test-admission.py` on a
Linux host with `flock` to check fallback to the second slot, release on
completion, the busy reply and rejection of a symlink slot.

For the installed comparison, stage the guarded poll bundle and APK as
above. Stage the existing [rules and resolver workers](../ucode-rpcd-pidns/shared-admission/README.md#run-the-checks)
under the private `/tmp/fw1504` directory with root ownership and mode
`0700`. Give the peers read and execute permissions as appropriate and
keep group and other write permissions clear. Leave the temporary peer
object and its slot files for the comparison runner to create. With the
resolver installed from the verified offline feed, run this from
`/tmp/fw1502` on the disposable guest.

```sh
sh admission-compare.sh --disposable-qemu /path/to/guard
```

Both runs hold two authorized polls while logd is paused. With dedicated
slots, the rules reader and the loopback PTR resolver retain access to
their own pool. With shared slots, both peer methods return their existing
busy replies. Both layouts require a third poll to return `poll_busy`,
an app-only request to remain denied, and the adaptive state to stay
unchanged. The reverse check holds both peer slots using real rules
workers blocked on the firewall UCI lock. An authorized poll still
works with dedicated slots and returns busy with shared slots. After
stock rpcd stop, the fixture checks both poll chains
and both slots before resuming the same logd. Fresh authorization and
peer recovery follow. This compares the resource policies in the lab.
The production response and pool size still need a package decision.

### Measure memory during installed poll replies (#1502)

Use a disposable 25.12.5 x86/64 Q35 guest with 128 MiB, one vCPU and no
external network. Install the same v0.1.61-r2 APK and stage the same
fixture in `/tmp/fw1502` in both lanes. Build the lab sampler with the
pinned SDK used for the guard.

```sh
docker run --rm --network=none --entrypoint /bin/sh \
  -v "$PWD/experiments/ucode-rpcd-poll/guest:/src:ro" -v "$out:/out" \
  ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2 \
  /src/build-reply-memory.sh
```

Run both lanes from the extracted fixture directory in the guest.

```sh
sh reply-memory.sh --disposable-qemu stock /path/to/reply-memory-sampler
sh owner-overlay.sh --disposable-qemu /path/to/guard --measure-reply-memory /path/to/reply-memory-sampler
```

Rebuild the sampler and stage it with the matching driver. Each client
opens a shared FIFO before reporting ready. One write releases both
lanes with a byte each. Waiters time out after six seconds. Cleanup
cancels outstanding waits. A missing worker peak fails the first attempt.
The gate synchronizes release but cannot guarantee worker overlap.
Use a separate kernel trace when investigating a miss. Keep historical
pins and results separate from measurements using the new driver.

The sampler walks the live rpcd process tree and includes logd in the
same sample. It records idle resident totals and separate peaks for
the whole batch and for samples that sustained the maximum number of
live rpcd children. It checks each child's identity again before
counting it as concurrent. Keep using raw `partial_samples` for the repeat
rule. The `exit_only_samples` and `unexplained_samples` counts partition
those partial scans. A scan with both kinds counts as unexplained.
The `direct_exit_samples` and `helper_exit_samples` counts can overlap.
Even a confirmed exit can leave the peak underestimated. The stock
guest exposes neither a cgroup memory controller nor `smaps_rollup`.
Summed RSS can count shared pages more than once. Anonymous RSS is a
sampled process total and can miss short-lived allocations. The sampler
also records guest-wide `Shmem`, which includes tmpfs activity from the
fixture and spool. The process totals exclude unmapped page cache.
Treat the results as measurements of these matched guest workloads. A
package memory budget still needs target hardware and combined poll,
rules and resolver measurements. [Linux procfs accounting](https://docs.kernel.org/6.13/filesystems/proc.html)

### Exercise poll, rules and resolver together (#1500, #1502)

Stage the [shared admission peers](../ucode-rpcd-pidns/shared-admission/README.md#run-the-checks)
in the root-owned `/tmp/fw1504` directory, including the `fixture` executable
produced by their SDK build. Install the resolver from the verified offline
feed. Use the same guarded poll APK fixture and sampler as above. Run from
`/tmp/fw1502` with the guest disconnected from the network.

```sh
sh admission-compare.sh --disposable-qemu /path/to/guard --measure-mixed /path/to/reply-memory-sampler
```

This mode uses the dedicated poll pool. A rules worker waits on the stock
firewall UCI lock. The native resolver sends PTR queries to the fixed silent
listener on guest loopback. The runner rechecks both peers and their slots
at the start gate before sending two authorized 2,000-row polls. It releases
the rules lock about one second after the gate so rules can finish within
its five-second deadline. The resolver has its own three-second deadline.
The sampler must observe a sample with all four revalidated rpcd workers.
Use `overlap_*` for the maximum sampled value at four workers and `peak_*`
for the whole batch, including the poll tail. The daemon `*_hwm_kb` fields are
lifetime values and can include earlier batches.

The resolver must reach its own deadline and leave no worker namespace.
Both poll replies retain all rows and the rules reply matches after lock
release. The resolver's normal loopback reply recovers through the same
rpcd. Cleanup restores the original configuration and interface, removes
the temporary peer and verifies that both pools release their slots. This
isolated sample includes real waits through the installed guest worker
paths. Device headroom and production pool sizing remain separate.

### Routed forwarding smoke

Use the disposable setup above with the two TAPs from
`scripts/qemu-forwarding-slo-net.sh qemu-args`. Configure the guest with
`scripts/qemu-forwarding-slo-guest.sh configure` and console level 4.
Keep the default 25 log entries per second per direction.

1. Run `scripts/qemu-forwarding-slo-traffic.sh --label no-viewer --duration 10 --bitrate 100M`
   as root on the host for the control.
2. Run `sh roles.sh --disposable-qemu --forwarding` in the guest bundle.
   Wait for `READY forwarding` after the idle shell comparison.
3. Repeat the host traffic command with `--label active-viewer` during the
   20 sample calls. Here the viewer is an authenticated guest HTTP client
   with a one-second pause between calls. No browser runs.
4. Require a valid traffic result, matching direction from the guest
   helper's `check-logs`, observed forwarding rows and successful cleanup.
   After all pairs, clean up the guest helper and shut down the VM before
   tearing down the host topology.

The moving window check validates counts, adaptive metadata and summary
presence. The printed forwarding count includes rows with the lab prefix.
Rows can repeat across windows. Exact shell comparisons run before traffic
because adjacent reads under load may see different records.

Three pairs on the 25.12.5 Q35 guest above gave the following results.
All six traffic samples had zero ping loss. All 60 HTTP calls across the
three observation periods returned 50 rows before selection, with no hot
flag. Each period included setup time and idle time around the transfer.

| Pair | Control Mbps | Polling Mbps | Control retransmits | Polling retransmits |
| --- | ---: | ---: | ---: | ---: |
| 1 | 99.937 | 100.019 | 57 | 66 |
| 2 | 99.912 | 100.027 | 56 | 53 |
| 3 | 100.023 | 99.983 | 56 | 55 |

This is a paced smoke test. It cannot establish maximum throughput,
long-run stability or adaptive recovery under saturation.

### Native and shipped HTTP timing under load

Repeat the routed smoke with `--bitrate 10G`, then omit the bitrate for a
single unpaced TCP stream. Use separate guest runs of `--forwarding` for
the native sample and `--forwarding-shell` for the installed fwlive poll
method. Both seed 25 message pairs, use the same role and 50-row window,
and verify each reply. The idle comparison still runs before forwarding.

Each row below represents one 10-second transfer on the 2-vCPU 512 MiB
guest. The rows follow execution order. Fetch times include starting the
guest HTTP client and reading its output, measured at 10 ms resolution
using /proc/uptime. Median and maximum cover all 20 calls in each run,
including calls before and after the transfer.

| Pacing | Polling | Gbps | TCP retransmits | Ping stddev ms | Median / max fetch ms |
| --- | --- | ---: | ---: | ---: | ---: |
| 10 Gbps | None | 9.998 | 95 | 0.960 | — |
| 10 Gbps | Native | 9.996 | 248 | 2.206 | 20 / 30 |
| 10 Gbps | Shell | 10.000 | 161 | 1.158 | 100 / 140 |
| Unpaced | None | 15.293 | 102 | 0.928 | — |
| Unpaced | Shell | 15.257 | 220 | 0.522 | 100 / 130 |
| Unpaced | Native | 15.108 | 48 | 1.197 | 20 / 30 |

All 80 calls passed without shedding. All six transfers had zero ping loss.
The native unpaced result was 1.2% below the control. Repeat with alternating
order before attributing throughput, retransmit or jitter differences to
polling. The fixed window cannot demonstrate recovery from a larger cap.

### Repeated unpaced transfers

The first row repeats the unpaced measurements above. Four more runs
used the same image and topology after a reboot. Each started with the
control. Odd runs measured shell then native, even runs native then shell.
The host was shared, including a second disposable guest for some runs.

| Run | Control Gbps | Shell Gbps | Native Gbps | Shell median fetch ms | Native median fetch ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 15.293 | 15.257 | 15.108 | 100 | 20 |
| 2 | 9.157 | 8.572 | 9.928 | 135 | 20 |
| 3 | 8.263 | 9.771 | 14.416 | 110 | 20 |
| 4 | 14.534 | 14.552 | 14.817 | 100 | 20 |
| 5 | 14.729 | 14.324 | 14.498 | 100 | 20 |

All 200 unpaced HTTP samples passed without shedding and all 15 transfers
had zero ping loss. The native client had lower median fetch time in
each run. The controls varied from 8.263 to 15.293 Gbps, and the native
throughput difference changed sign. These runs cannot establish a small
forwarding regression or gain. Use an isolated host and repeated controls
for a throughput decision.

### Selection cost without summaries

On a disposable 25.12.5 x86/64 Q35 guest with two vCPUs and 512 MiB RAM,
ten paired CLI runs of logread-2000.json selected 1,250 of 2,000 rows.
The final parsed replies matched after sorting object keys. Each pair ran
the installed filter first and then the native test driver. Both read the
same file and wrote JSON to separate files on tmpfs.

| Path | Median / max wall ms | Median user + system ms | Max reported RSS KiB |
| --- | ---: | ---: | ---: |
| Installed filter, summaries off | 940 / 950 | 925 | 3452 |
| Native selection, summaries off | 110 / 110 | 110 | 5600 |

To repeat, copy the fixture, test-native.uc, poll-contract.uc, poll-rows.uc and classifier.uc
with their repository paths intact. Use the spec.json from the guest bundle.
From the copied tree root in the guest, repeat the following pair ten times.

```sh
export LC_ALL=C FWLIVE_SUMMARY=0
input=tests/fixtures/logread-2000.json
time -f '%e %U %S %M' /usr/libexec/fwlive-log-filter.sh <"$input" >shell.json
time -f '%e %U %S %M' ucode -S experiments/ucode-rpcd-poll/test-native.uc /tmp/fw1502/spec.json <"$input" >native.json
```

The native driver includes classifier setup and assertion checks. BusyBox
time reports to 10 ms and its RSS figure does not sum parallel processes.
This is a different comparison from the earlier summary-enabled pipeline.
It excludes logd IPC, HTTP, adaptive state and concurrent load.

### Native summary parity and cost

The host driver uses the classifier's optional observer to collect the first
action, normalized source (or destination) and rule label only for accepted
rows. It builds the top three of each category with the same tie order,
label collision rules and compact 1,024-byte summary limit as the generated
AWK filter. The observer is scoped to one sample. The count method continues to return only counts. The sample method
builds a fresh summary for each request.

Run `test-contract.sh` with the prerequisites above and Node.js. It checks
the five ordered fixture replies with summaries enabled and disabled.
`test-summaries.js` adds 13 differential cases including labels that still
collide after shortening, UTF-8 boundaries and the exact 1,024 / 1,025-byte
transition. The limit is measured in the compact shell encoding. The ucode
test driver's pretty-printed JSON can use more whitespace.

On a fresh guest of the same configuration, repeat the selection timing
procedure above with `FWLIVE_SUMMARY=1` and the native command below.
Copy `summary.uc` alongside `test-native.uc`. Alternate which lane runs
first in each pair.

```sh
time -f '%e %U %S %M' ucode -S -- experiments/ucode-rpcd-poll/test-native.uc /tmp/fw1502/spec.json --summary <"$input" >native.json
```

| 2,000 rows, ten runs each | Median / max wall ms | Median user + system ms | Max reported RSS KiB |
| --- | ---: | ---: | ---: |
| Installed shell with summaries | 1140 / 1160 | 1130 | 3452 |
| Native selection and summaries | 140 / 140 | 135 | 5548 |

Both produced identical parsed replies with 1,250 selected rows. In a
separate diagnostic run, reading the fixture alone peaked at 1,532 KiB,
and decoding the whole JSON object already reached 5,472 KiB. Reusing
validated objects instead of copying rows did not lower peak RSS in three
trials, so the explicit field projection remains. These numbers characterize
file-based CLI decoding. The installed probe receives a decoded ubus reply
and requires its own memory measurement.

### Installed count probe memory

On the disposable guest, add `--measure` after `--disposable-qemu` to
emit 25 pairs of sample messages and repeat the authorized count request
100 times. The harness verifies every reply, checks that rpcd kept the same
PID, and samples its VmRSS and VmHWM before the first authorized call and
after calls 1, 10, 50 and 100. Other roles still exercise one denial each.

In the earlier count-only experiment at 11541fcb62, three runs per lane
on the 25.12.5 guest compared two versions. The control used the original
`count.uc` and `verify.uc` from 67b5cc1619 in the same bundle. The native
lane used the classifier-enabled versions. Each run restarted rpcd, verified
the five roles and checked cleanup. Run order was control, native, native,
control, control, native.

| rpcd memory in KiB | Median RSS before | Median RSS at call 100 | Highest VmHWM |
| --- | ---: | ---: | ---: |
| Count only | 2004 | 2012 | 2012 |
| Count and classify | 2244 | 2280 | 2292 |

RSS was unchanged at calls 10, 50 and 100 within each run. The 268 KiB
difference between final medians includes loading the classifier. This is
a short serial test of a 50-row window. Neither lane returns messages or
summaries. It does not characterize sustained growth or peak memory under
concurrency.

### Installed sample memory

Use `--measure-full` instead of `--measure` to repeat the classified
sample 100 times, or `--soak` for 500 calls. Each mode seeds the 50-row
window with 25 message pairs on an idle guest. The script verifies a
count response before measuring the full replies, compares every sample
with the same shell reference, and checks the rpcd PID when reading memory.

Across three 100-call trials the median rpcd RSS rose from 2,304 KiB
before the first sample to 2,400 KiB after 100. The highest observed
VmHWM was 2,508 KiB. In the 500-call repeat, RSS was 2,400 KiB at each
100-call checkpoint from 100 through 500. All five roles and cleanup checks
passed. This measures serial, fixed-window calls on x86/64. It does not
establish memory use under sustained concurrency or on a low-memory router.

A second configuration used one vCPU and 128 MiB of RAM. The EFI stub
could not decompress the kernel at this size. QEMU booted the same image's
`/boot/vmlinuz` directly with its existing root partition. All five roles
and cleanup checks passed in both modes. Four of eight parallel clients
matched and four received busy replies, followed by a successful serial
call. In the 100-sample run rpcd RSS went from 2,300 to 2,396 KiB and
VmHWM reached 2,432 KiB. This is a constrained x86 VM, not router evidence.
