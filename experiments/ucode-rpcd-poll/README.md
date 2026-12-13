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
The installed transport still needs a bounded read and a deadline.

The host contract passes five fixture batches through the typed seam and the
same generated classifier as the shell, then compares complete JSON replies,
including row order, message content and summary verdict counts.

### Adaptive recovery on a host

Run `test-adaptive.sh` with BusyBox ash, OpenWrt `jsonfilter`, `jq`, ucode
with its fs module and a matched host `jshn` installation. Set
`FWLIVE_JSHN_SH` to the installed library and include the corresponding
`jshn` binary and `jsonfilter` on PATH.

The harness uses the shipped adaptive planner and reply merge in both
lanes. It replaces the log source and clock with deterministic fixtures
and swaps only the classifier seam in the ucode lane. Both lanes process
a hot sample, a failed read and twelve healthy samples drawn from the
2,000-row fixture. The test compares complete replies and final state,
including shed flags and the return to the requested cap. A separate
ucode-lane test verifies that rejecting a mixed malformed batch does not
clear hot shedding.

Native adaptive state and timing, real logd fault injection, admission,
device resource measurements and installed authorization remain open
before packaging.

Run with ucode, its fs module, jq and awk:

```sh
experiments/ucode-rpcd-poll/test-contract.sh
```

Use `UCODE_BIN` and `UCODE_MODULE_DIR` if the host interpreter and modules are
outside their default paths. Set `UCODE_BIN` explicitly (even to `ucode` on
PATH) to run both this contract and the reverse DNS suite in the BusyBox
awk lane of `scripts/fwlive-test.sh`. The latter also needs the 25.12 host
jshn installation. For a separate module directory, pass a quoted search
pattern such as `UCODE_MODULE_DIR='/path/to/modules/*.so'` to ucode.

The authorization callback still needs the installed handler and log transport.
The experiment leaves adaptive sampling, timeout supervision and legacy file
and CGI paths for later stages.

## Role contract and installed verification still required

The host test models four distinct session IDs across both combinations of
`fwlive.poll` and the experiment's injected log-read decision. It repeats
the matrix with WAN write permission present and absent, checks that every
lookup uses the same session, and checks the shipped ACL keeps poll in read
scope and WAN changes in write scope. This exercises injected decisions only;
it does not authenticate a session or establish any installed role grant. In
particular, do not grant sessions `ubus log.read` to reproduce this model.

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

## Installed count probe on 25.12.5

Use a disposable, isolated, single-user Q35 x86/64 OpenWrt 25.12.5 guest with
stock LuCI, rpcd-mod-ucode and the 0.1.61-r2 package installed. This test
temporarily changes rpcd logins and restarts rpcd twice. Use a fresh guest
with no active users. Discard the overlay if cleanup is interrupted.

From this directory, with `guest` set to the guest SSH alias, run

```sh
tar cf - poll-contract.uc -C guest count.uc verify.uc roles.sh |
	ssh "$guest" 'mkdir -m 700 /tmp/fw1502 && cd /tmp/fw1502 && tar xf - && sh roles.sh --disposable-qemu'
```

Each login receives only the test endpoint plus its selected existing
roles. The script checks the grants returned by the normal HTTP login.
It verifies both WAN write permissions without invoking a mutation.
Only the account with both fwlive read and stock System Log read received
a count of 1 to 50 typed logd rows before classification. Neither role, either alone and an app writer
without System Log all received an explicit application denial. The test
ACL grants only `fw1502.count`. No package ACL is modified.

The native method derives both checks from the same uhttpd session.
A synchronous call back into rpcd stalled in an initial run. Deferring
the two checks in order let the daemon answer its own session requests.
Only two affirmative answers lead to a fixed-size logd request. The
method validates the typed rows and returns their count, never their contents.
The HTTP client uses a five-second timeout. Cleanup verified the original
rpcd, firewall and app ACL hashes and removal of the temporary object.

This verifies an installed probe, not a packaged poll replacement. It relies
on the guest's local ubus trust boundary. It does not cover legacy file/CGI
sources, classifier output, concurrent requests, cancellation or an encoded
transport byte limit before ubus decodes data.
