# Native WAN toggles and independent recovery (#1716)

**Continue investigation on the prototype branch. Keep the current package.**
The shell reduction is substantial. The remaining compatibility decisions
and recovery risks need separate evaluation before a production proposal.

Run `python3 -B experiments/wan-contract/dispatcher/test-native-only.py` with
the same Linux user namespaces, Bubblewrap, strace, BusyBox, dash, native
UCI and ucode prerequisites as `dispatcher/test-dispatch.py`. Set UCODE_BIN,
UCODE_MODULE_DIR and FWLIVE_TEST_UCI_NATIVE to the matching host builds.
The test prepares two private trees, using C1 as the control. It modifies
only the temporary copy of the dispatcher experiment. No build or export
step uses these text substitutions.

## Shell retained

| Private layout | Logging helper | WAN adapters | Total |
| --- | ---: | ---: | ---: |
| Simplified C1 | 2,308 | 65 | 2,373 |
| Previous dispatcher | 2,308 | 81 | 2,389 |
| Native toggles | 1,615 | 13 | 1,628 |

This saves 745 lines (31%) against simplified C1. These are source counts,
not installed bytes. See [earlier package measurements](package-evaluation.md)
for the controls. The experiment keeps global setup and 53 of 74 whole
functions referenced transitively from restore_wan_log_baseline, including
references in comments and dormant branches. This conservative estimate
retains shared commit machinery and the independent recovery writer. It
removes both shell toggle entry points and their compatibility adapter.
Text scanning cannot prove reachability. Any shipped version would require
a manually maintained recovery module and review of every retained branch.

## Host evidence

- Both actions across 17 fixtures each. In 26 comparisons the replies and
  file contents matched, including the v2 marker when present. Ignore only
  empty writer delta files. Eight empty-element cases that C1 accepted were
  refused before mutation, allowing the lock file. Execution traces show
  only ucode and the expected firewall reload on the candidate.
- Four failed reload races retained staged edits and recovery evidence.
  The candidate reports uncertainty while the older control reports false.
- Fourteen independent restore checks use the smaller shell helper alone
  with volatile state removed, across both writers. They cover valid v2,
  legacy, conflicting markers, changed identity or mask, pending changes
  and retry after a failed reload.
- Nine additional recovery checks cover named and anonymous quoted networks
  and a quoted device. Unchanged bindings restore the old mask. Renaming
  or splitting the quoted item preserves the marker and refuses the write.
- A runtime firewall override or input over the combined 256 KiB limit
  returns wan_logging_unavailable without mutation or shell retry. This
  loses the previous fallback route. There is no downgrade or v3 writer.

The candidate shares the status reader's CLI list formatting across capture
and locked verification. The v2 text cannot distinguish all scalar and
list representations with identical CLI output. The split tests only cover
edits whose serialized values differ. Next investigate collisions and
selection parity for unusual names and lists, then decide which preflight
refusals are acceptable. Require installed guest and package-removal tests
before considering promotion. The earlier guest results apply only to the
earlier builds.
