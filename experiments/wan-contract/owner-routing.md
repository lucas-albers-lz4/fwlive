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
| Preflight failed or incomplete | Report outcome unknown, stop | Yes |
| Complete preflight JSON | Return it, stop | Yes |
| Capture rejects | Return capture error, stop | No |
| Enable cannot capture identity | Enter locked refusal path for lock and pending-edit precedence | No |
| installed-entry.uc --check fails | Enter shell with captured state | No firewall transaction in check mode |
| Check succeeds but firewall reread fails or differs | Return identity error, stop | No |
| Reread agrees | Call installed transaction once with captured identity | Yes, once invoked |
| Final transaction fails or lacks a complete reply | Report outcome unknown, stop | Yes |
| Final transaction succeeds with complete JSON | Return output, stop | Yes |

The identity check can create runtime directories and logging.lock through
installedState and installedUci(true). These filesystem effects can occur
even on fallback. The table concerns firewall transactions.

The two native workers append a literal tab after serializing the reply
object. The adapter consumes that byte. This detects a lost suffix without
an extra process. It assumes trusted JSON emitters and does not validate
arbitrary JSON. An unmarked reply from an older worker is inconclusive.
The check-only identity and preflight fallback token are unchanged.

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
