# Maintainability plan

Use [#1753](https://github.com/lucas-albers-lz4/fwlive/issues/1753) for progress and the child issues for acceptance evidence.
The goal is a second maintainer who can trace a request, test a change and preserve work accepted in LuCI.
Keep [upstream feedback](https://github.com/lucas-albers-lz4/fwlive/issues/209) separate.
Leave the submitted proposal stable while waiting for review.

Complete the first three milestones in order. Keep application behavior, export logic, CI and release controls unchanged.
Record the revision, checks, omissions and follow-up work on each child.
Apply the [review procedure](pr-cycle.md) before merge.

## 1. Onboarding [#1754](https://github.com/lucas-albers-lz4/fwlive/issues/1754)

- M01. Provide a short maintainer entry point.
- M02. Trace a request through the submitted package pair.
- M03. Reconcile export, commit and Weblate instructions.
- M04. Separate current designs from historical experiments.
- M05. Map common changes to source files and their tests.
- M06. Link this information from the developer and project landing pages.

Check the paths against the submitted release. A newcomer should identify the right source without reading historical PR discussions.

## 2. Upstream edits [#1755](https://github.com/lucas-albers-lz4/fwlive/issues/1755)

- M07. Pin the source revision, LuCI submission and both package trees.
- M08. Compare a candidate export and current LuCI with that submission.
- M09. Flag independent changes and conflicts. Preserve Weblate catalogs.
- M10. Test additions, removals, modes and concurrent edits without modifying the inputs.
- M11. Assign responsibility for incorporating changes after merge.
- M12. Point generated edits back to their source and regeneration checks.

Demonstrate that a LuCI correction blocks a clean comparison until the candidate incorporates it.

## 3. Local development [#1756](https://github.com/lucas-albers-lz4/fwlive/issues/1756)

- M13. Document minimal frontend setup.
- M14. Time a quick local check.
- M15. Expose focused checks using existing tests.
- M16. Diagnose missing prerequisites.
- M17. Map change types to checks and state coverage limits.
- M18. Link contributors to the existing review procedure.

Measure warm checks against one minute. Measure frontend setup against 15 minutes on a clean host during onboarding.
These are targets. Record actual results and environment details.

## 4. Inventory [#1757](https://github.com/lucas-albers-lz4/fwlive/issues/1757)

- M19. Classify experiment directories as active research, production inputs, fixtures or historical evidence.
- M20. Trace consumers of production inputs.
- M21. Propose permanent locations for those inputs.
- M22. Separate completed studies from active research in the index.
- M23. Index current security guidance and retained review evidence.
- M24. Identify obsolete or duplicate tools and check their callers.
- M25. Consolidate references to older plans.

Produce an inventory first. Review moves separately. Compare both exported packages before and after any relocation.

## 5. Architecture [#1758](https://github.com/lucas-albers-lz4/fwlive/issues/1758)

- M26. Record module size, state ownership, test coverage and performance before each proposal.
- M27. Map remaining view responsibilities.
- M28. Evaluate extracting preferences.
- M29. Evaluate isolating URL filters and navigation.
- M30. Evaluate a separate logging controller.
- M31. Identify where independent shell recovery requires duplication.
- M32. Review classifier ownership and generated outputs.
- M33. Evaluate replacing text transformations with complete source files.
- M34. Consider separate WAN controls if maintainers request a smaller scope.

At v0.1.75 the submitted view had 3,361 lines. Together, `upstream-cut.sh` and `upstream-logd.py` had 1,504 lines.
Use these counts for context. Require a concrete maintenance benefit and preserve behavior.
Obtain separate scope review for each implementation. Compare recovery, browser behavior and performance where applicable.

## 6. Independent handoff [#1759](https://github.com/lucas-albers-lz4/fwlive/issues/1759)

- M35. Ask a new contributor to trace a request, change the UI, test it and reproduce an export.
- M36. Obtain an independent architecture assessment.
- M37. Track constrained and higher-memory devices in [#1700](https://github.com/lucas-albers-lz4/fwlive/issues/1700).
- M38. Record repeatable device workloads, measurements and missing coverage there.
- M39. Document backup maintenance and release responsibilities without credentials.

Run the onboarding exercise after milestone 3. Record elapsed time, points of confusion and assistance needed.
Hardware testing can proceed independently. Use handoff findings to prioritize later changes.
