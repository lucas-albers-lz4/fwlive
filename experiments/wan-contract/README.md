# WAN transaction contract

This lab contract exercises the shipped shell writer with a real native UCI
CLI and private config, override, delta and marker directories. It refuses to
run if the host's default firewall delta exists, because libuci may also read
that location. It never intentionally writes the host firewall. Run:

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci experiments/wan-contract/native.sh
```

The cases verify that pre-existing staged changes prevent enable, disable and
uninstall restoration without modifying the committed config, staged delta or
saved marker. They also check that Disable retains an operator's later mask
bits and unrelated committed edits, and that an unrelated change staged just
after Enable stages its own bit survives while the owned staged bit is removed.
The latter injection is deterministic, not a concurrency stress test. A held
lock with a zero-wait test setting refuses Enable without changes. Stubbed
reload failures after Enable and Disable exercise real-UCI rollback and marker
retention. Reloads are stubbed; uninstall invokes the restore helper rather
than package removal.

`FWLIVE_WAN_CONTRACT_ADAPTER` may name a shell adapter implementing the same
`enable_wan_logging`, `disable_wan_logging` and `restore_wan_log_baseline`
interfaces and respecting the isolated `uci` function and path overrides. This
allows future candidate comparison; it is not a production integration. The
existing native identity and restore-mask suites cover additional cases. This
contract does not yet cover timed lock waits, concurrent rollback races, package
lifecycle, or the known pre-capture Disable reorder issue #1490; do not interpret a pass
as proof those paths are safe. Guest and installed-package validation remain
necessary before migrating writes (#1505).
