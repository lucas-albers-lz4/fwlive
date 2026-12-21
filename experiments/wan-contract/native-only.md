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

## Binding and input boundaries (#1716)

Run `python3 -B experiments/wan-contract/dispatcher/test-boundaries.py`
with the prerequisites above. The harness compares simplified C1, the
native-only tree and a third temporary copy with extra read capacity.
Observations describe the pinned host UCI build. Tests use a reload recorder.

### Binding aliases

For both network and device the six-line v2 record was identical across
both writers for each of these pairs.

| List entries | Scalar text |
| --- | --- |
| `wan` | `wan` |
| `wan`, `lan` | `wan lan` |
| one entry containing `wan lan` | `'wan lan'` including the quotes |

In 24 cases the fixture swapped representations after Enable and removed
the volatile state. Both the original shell recovery and the smaller
standalone helper accepted the corresponding edit, restored mask 2 and
removed the marker. This records an existing limitation. Neither reader
can recover the original type from identical v2 bytes. Keep typed identity
during the transaction and describe v2 recovery as CLI text equality.
Do not reinterpret old records as typed data.

For an earlier zone named backup ahead of a literal wan zone, both paths
selected backup on wan6, a scalar containing lan and wan, and two separate
list items. They selected the later zone on wan60 and a single quoted
list item containing lan and wan. Status and both actions agreed. These
five cases do not establish equivalence for arbitrary inputs.

### Runtime overrides

Keep the native override refusal. In the control, Enable changed only the
runtime firewall file from mask 6 to 7 and recorded 6. After deleting that
file and volatile state, the original helper left persistent mask 2 alone
and kept the marker. With persistent mask 6 it reloaded and retired the
marker. With persistent mask 7 it changed the persistent file to 6, even
though Enable had never modified that file. All three fixtures use the
same zone binding. The marker does not identify the configuration file.
Both native variants refused both actions with the override present and
left the snapshots unchanged. This test simulates loss of the override,
not a router reboot.

### Room for Disable

A compact firewall with 3,800 synthetic rules and comment padding grew
from 262,144 to 277,552 bytes when UCI committed Enable. Both original
status readers then reported no WAN zone. C1 could still disable through
RPC. Native-only refused Disable and independent recovery restored the
mask. Merely raising one shared ceiling moves this boundary.

The third copy retains a 256 KiB Enable limit and allows 512 KiB for status
and Disable. It identified the enabled zone and successfully disabled on
the expanded file. Both native copies refused Enable at 256 KiB plus one.
The third copy could disable at 512 KiB and refused at one byte more.
With pending edits, the combined size at the limit produced the pending
changes error and one byte over produced the unavailable error. The
staged bytes survived both calls.

**Decision:** keep this split as a lab candidate. It provides headroom
for the tested expansion without guaranteeing every possible output fits.
Do not raise router limits until measuring memory and time on a constrained
guest with dense configurations. A status failure above the limit still
looks like a missing zone. Keep independent removal recovery and v2 writes.
