# WAN helper prototype (#1701)

## Reachability before extraction

Audited feed a5f88fa and the native C1 layout for the 2,620-line helper.
The boundary is the dispatcher and its installed callers.

| Caller | Required paths |
| --- | --- |
| C1 logging_status | ucode status worker only |
| Feed and ordinary export | Shell status on older targets and fallback, plus RPC self-test |
| Enable | Native preflight or explicit fallback, including logger readiness on shell capture, then locked checks |
| Disable | Same transaction checks without the Enable readiness check |
| Removal | Restore through the adapter or source the helper alone for bound v2 recovery. Preserve manual recovery for unbound markers. |

Only the feed status and self-test use weak_device_detected, logging_blockers_append,
logging_warnings_append, collect_logging_blockers, legacy_iptables_active,
collect_logging_warnings, build_logging_status_json and run_logging_selftest.
Only tests need the value-printing find_wan_zone_section wrapper.

Keep find_wan_zone_section_state and diagnostics for preflight fallback.
The whole-firewall scanner serves uniqueness checks for both writes and restore.
The single-section scanner also serves locked snapshot and non-log comparisons.
Keep JSON escaping and nullable strings for errors and operation replies.
A failed worker never authorizes a retry through another writer.
