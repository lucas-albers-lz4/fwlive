# Changelog

All notable changes to **fwlive** / **luci-app-fwlive** are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Added

- Maintainers can check for independent LuCI edits before a package update,
  diagnose frontend prerequisites and run focused tests for each component (#1760).

## [v0.1.75] — 2026-12-26

### Fixed

- Resolved hostnames now appear when you return to the tab, even if no new
  firewall events arrive (#1746, #1751).
- Live View distinguishes the saved WAN logging setting from what the
  firewall may still be logging after a failed reload (#1750, #1752).
- In the native LuCI package pair, an interrupted Disable keeps its retry
  option when recovery is possible. If a backup needs administrator review,
  Live View explains why instead of offering a retry that would fail
  (#1747, #1748, #1749, #1752).

## [v0.1.74] — 2026-12-26

### Fixed

- Read-only accounts can see WAN logging status without controls for changing it. The installation guide explains which LuCI grants prevent a false session expiry and which grant permits live polling (#209, #1744).

## [v0.1.73] — 2026-12-26

### Fixed

- Filter links keep their text color when tapped or hovered on a tinted row.
  A solid underline marks hover and keyboard focus (#1728, #1739).
- Live View offers a status refresh if it cannot confirm a WAN logging
  change. A later status takes precedence over an earlier success notice
  (#1720, #1739).
- After a WAN binding change, the native package can disable filter logging
  on the verified current WAN. It preserves the old backup and explains
  why that backup prevents enabling logging on the replacement zone (#1716, #1739).

## [v0.1.72] — 2026-12-22

### Changed

- The native LuCI package now uses a restore-only entry point during uninstall.
  The public feed retains its existing WAN logging controls. Both packages
  read firewall configuration snapshots directly for logging status
  (#1737, #1738).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.71] — 2026-12-22

### Changed

- The native package README explains why the compiled guards manage worker
  lifetimes and output limits. Source comments now describe the production
  WAN transaction and classifier (#1733, #1735).
- The native host tests exercise both uninstall libraries, including recovery
  when the commit generation counter is exhausted (#1734, #1736).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.70] — 2026-12-21

### Changed

- LuCI explains when a WAN logging change is still waiting for confirmation.
  If a worker reply is lost or rollback cannot be verified, the result stays
  unconfirmed. LuCI never automatically repeats the write (#1713, #1714, #1715, #1717).
- The private LuCI package pair selects the native WAN owner by default and
  offers Retry Disable when a saved change still needs a reload. It retains
  independent shell recovery. The public feed keeps its existing launchers
  (#1707, #1709, #1716, #1729, #1730, #1731).

### Fixed

- On OpenWrt 25.12, Live View distinguishes an unreadable WAN logging status
  from a missing zone and links to the firewall settings (#1719, #1725).
- WAN logging changes stop when a runtime firewall override is present.
  Recovery keeps the saved baseline for a later attempt (#1718, #1724).
- The selected view and message layout stay highlighted when a LuCI theme
  omits colors or the browser lacks `color-mix()` support (#1654, #1723).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.69] — 2026-12-20

### Changed

- Launch the rules and reverse DNS workers without obsolete nft arguments. The optional OpenWrt 25.12 runtime now reports errors for both workers using neutral names (`fwlive-poll-runtime` 1-r7, #1703, #1705).
- For maintainers using `--local-native`, install the ucode dispatcher as `fwlive.uc` and require `luci-lib-fwlive` 1-r9 or later. The standalone feed keeps its shell entry point (#1704, #1706).

### Fixed

- Keep rpcd discovery responsive if the dispatcher becomes unavailable between the launcher check and execution (#1706).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.68] — 2026-12-19

### Changed

- Reduce repeated validation and JSON encoding work when polling firewall logs with the optional OpenWrt 25.12 runtime (`fwlive-poll-runtime` 1-r6, #1689).
- For maintainers using `--local-native`, export complete RPC sources and a required `luci-lib-fwlive` package. The public feed keeps its optional runtime and existing fallback paths (#1661, #1670, #1675).

### Fixed

- Explain how to repair missing or incompatible runtime packages in the native LuCI build (#1671). Keep rpcd responsive during discovery when that build is incomplete (#1685).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.67] — 2026-12-18

### Fixed

- Explain when the fallback scan reaches its eight-zone limit instead of reporting that the WAN zone is missing. Refuse logging changes when the scan is incomplete (#1656, #1657).
- Remove unused file polling from both upstream LuCI exports and correct Makefile spacing. The binary feed retains its existing polling options (#1655, #1658).
- Recognize clean CodeRabbit walkthroughs that cover the current commit so the review queue can advance (#1659, #1660).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.66] — 2026-12-17

### Changed

- Put Help beside the Firewall Live View title. Show the version there on desktop and inside Help on phones (#1646, #1651).
- Keep filters from overlapping on narrow screens and make the desktop Detail filters more compact. Display options start collapsed, Simple view uses cards on phones, and horizontal scrolling stays inside the Detail table (#1645, #1651).

### Added

- Show when filters hide all events and let users clear the filters directly from that message (#1647, #1651).
- Run axe-core accessibility checks with Playwright and cover five everyday workflows, including keyboard pause, touch navigation, and saved display options (#1650, #1652, #1651, #1653).

### Fixed

- Increase text contrast in the expanded Message field so log details are easier to read (#1652, #1653).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.65] — 2026-12-16

### Changed

- Update the installation, troubleshooting, and validation guides for OpenWrt 23.05, 24.10, and 25.12. Document the six native RPC paths on 25.12 and when the signed feed selects the optional runtime (#1634, #1641, #1642).
- Extend the ucode CodeQL checks for Poll stages, reverse DNS request handling, and Logging Status UCI reads. Add a prototype that inventories the arguments at the Poll guard and worker boundary (#1635, #1638, #1639).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.64] — 2026-12-15

### Changed
- Add CodeQL checks for the shipped ucode modules, including Rules commands, private state-file opens, WAN reloads, and WAN UCI calls (#1622, #1626, #1630, #1631, #1632).
- Verify which implementations serve all six RPC methods on OpenWrt 25.12, using signed packages on x86-64 and ARM64 guests. Check the ucode payloads for each supported package and architecture (#1624, #1627).
- Require the native ucode and UCI host contracts to run without skips in CI. Build the host tools on Ubuntu 26.04 with the OpenWrt 25.12 stable ucode fix (#1625, #1633).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.63] — 2026-12-14

### Changed
- Install the resolver module with the OpenWrt 25.12 runtime so reverse DNS uses the native reader by default (#1616).
- Use ucode for live Poll classification, summaries, adaptive planning and reply assembly on OpenWrt 25.12 with the matching runtime (#1617, #1618).
- Check WAN zone selection, logger readiness and pending firewall changes in ucode for ordinary OpenWrt 25.12 configurations (#1619).
- Preserve unbound legacy WAN logging backups during supported native Enable and Disable calls on OpenWrt 25.12 (#1621).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.62] — 2026-12-14

### Fixed
- Reject oversized polling requests before decoding them.
- WAN Enable now checks that the selected zone still has the same identity after waiting for the logging lock. A replacement zone with the same name can no longer inherit the request during that wait (#1530).
- WAN Disable now stops if it cannot verify the selected zone or if the firewall configuration changes while it records the zone identity. This prevents a zone reorder from turning off logging on the wrong zone (#1490, #1527).

### Changed
- On OpenWrt 25.12, install the optional native runtime automatically on x86/64 and supported ARM64 targets. It limits concurrent live Poll requests and bounds replies.
- Use native UCI for logging status on the 25.12 feed. Oversized firewall input reports no WAN while retaining independent diagnostics. The 23.05 and 24.10 feeds retain the shell reader (#1499).
- Use native UCI for WAN logging changes and uninstall restore on OpenWrt 25.12 with supported configuration layouts.
- On OpenWrt 25.12, use bounded native Rules and PTR readers when the optional runtime supports them. Keep the current Rules snapshot when a read is busy or expires.

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.61] — 2026-12-09

### Changed
- Extract log buffer display ordering and the already-off WAN Disable completion into their own functions. Both refactors preserve the existing behavior (#1488, #1489).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.60] — 2026-12-08

### Security
- Update the host Quint toolchain's tar dependency to address the open Dependabot alerts (#1486, #1487).

### Changed
- Restore delegated live polling on OpenWrt 23.05 and 24.10 with the stock System Log role (#1424).
- Show when the configured System Log file reaches the byte limit for polling (#1428).
- Reduce CPU time spent scanning packet fields during live polling (#1434).
- Reduce configuration reads and skip unused diagnostic formatting when restoring a WAN logging baseline (#1417, #1426).
- Document when to archive a saved WAN logging baseline before replacing a zone or uninstalling (#1479, #1485).
- Run host tests, browser smoke, and package publishing on Ubuntu 26.04 (#1386, #1459).
- Require Node.js 22.9.0 or newer for the locked host tooling (#1486, #1487).
- Require a successful snapshot cut before copying files into the LuCI checkout (#1382, #1415).

### Fixed
- Keep paused rows stable when changing filters and other display controls (#1439).
- Keep cleared rows hidden and new arrivals visible across source switches, older file slices, observed truncation, and repeated Clear operations (#1430, #1438, #1463).
- Keep new logd events when a wider reply includes old history before a retained event (#1468).
- Keep the most recently received events when lowering Limit, even when their timestamps run backward (#1469).
- Keep same-second file and logd groups in the same display order across eviction and repeated polls (#1474).
- Keep exact rule targets when names differ in case, and omit ambiguous suffixes for duplicates and folded aliases (#1432, #1445, #1473).
- Distinguish colliding shortened rule names in the sample summary (#1418).
- Keep verdict words that are part of a native multiword rule name in its label (#1431).
- Keep uninstall best effort if the saved WAN backup cannot be opened, and preserve later operator changes to other log-mask bits (#1416, #1482).
- Explain WAN baseline identity and value mismatches, and report when the saved backup cannot be removed (#1419, #1433).
- Detect changes to the selected WAN and its mask before writing. Avoid rolling back a failed reload into a changed zone, and report when a concurrent change re-enables logging during a Disable retry (#1444, #1464, #1465, #1471, #1472, #1481).
- Bound time under the WAN logging lock when unrelated UCI options contain apostrophes (#1470).
- Stabilize adaptive poll recovery under overlapping requests and varied request sizes (#1440, #1460, #1461).
- Stop the forwarding SLO traffic helper cleanly on HUP, INT, or TERM (#1446).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.59] — 2026-12-03

### Fixed
- Explain how to recover when an older WAN logging backup blocks Enable (#1414).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.58] — 2026-12-03

### Changed
- Require a trusted OpenWrt SDK digest before mounting signing keys (#1398).
- Verify published release package names and SHA-256 digests before deploying the signed feed (#1399).

### Fixed
- Keep summary categories available when firewall rule names are long (#1412).
- Restore a saved WAN logging baseline only to its original zone (#1402).
- Clarify that summary counts use the fetched sample before table filters and display limits (#1400).
- Show the summary immediately when the first poll is slow (#1403).
- Keep stock fw4 zone verdicts out of named-rule displays and summaries (#1401).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.57] — 2026-12-02

### Fixed
- Preserve distinct firewall events when logd reuses an ID during Pause/Resume (#1389).
- Show rule names for supported multiword nftables log prefixes (#1390).
- Interpret live firewall log timestamps as milliseconds, including entries recorded early in boot (#1391).
- Report an unavailable polling authorization service separately from an access denial (#1392).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)
Manual install: [installation.md](docs/user/installation.md)

## [v0.1.56] — 2026-12-01

### Changed
- Require system-log read permission in addition to fwlive read access for live polling (#1384).

- Keep the OpenWrt host tests, browser smoke, and release preflight on Ubuntu 24.04 while Ubuntu 26.04 support is developed (#1387).

### Fixed
- Cap the adaptive poll limit at the hot floor when a warm sample is followed by sustained hot samples (#1371).
- Do not report rules-map truncation when only display-only target suffixes overflow (#1372).
- Keep keyboard focus on a surviving row filter link when a hostname reply rebuilds that row (#1353).
- Keep keyboard focus on the Detail-view OUT interface link when IN and OUT show the same iface (#1375).
- Translate each complete filter-chip expression so locales can choose the field and value order (#1383).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)
Feed install: [binary-feed.md](docs/binary-feed.md)
Menu: **Status → Firewall Live View**
Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

## [v0.1.55] — 2026-10-18

### Fixed
- Show “buffer full” only while the table is paused, and count paused stored events against the ingest cap instead of the display Limit (#1333).
- Paint cached hostnames immediately when Show hostnames is toggled on a paused table (#1336).
- Keep the logging toolbar visible after a failed first status fetch so “Could not load logging status.” remains on screen when rows hide the empty-state copy (#1335).
- Select LuCI translation packages by locale when their generated version differs from the app version, while rejecting missing or ambiguous build outputs (#1325).

### Changed
- Normalize Docker-created SDK output directory ownership before reproducibility rebuilds so the runner can clear prior package artifacts (#1320).
- Restore caller ownership on output directories after each Docker copy-out; temporarily overlay the current helper during reproducibility checks for older release tags (#1321).
- Name the Compose v2 apt package separately for Debian (`docker-compose`) and Ubuntu or Mint (`docker-compose-v2`) on the development host (#1338).
- Expect the published app version for each OpenWrt line in feed smoke (23.05 unsuffixed; 24.10 and 25.12 with `-r1`) and require locale packages to be present rather than version-equal (#1344).
- Run formal TLC and Quint checks on pull requests and master pushes (#1322).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.54] — 2026-10-17

### Added
- Rule column can show the UCI target as a display-only suffix; named rule logging without a verdict word stays unknown Action (#1264).
- Binary feed and GitHub Releases now ship `luci-i18n-fwlive-{de,ru,zh-cn}` alongside `luci-app-fwlive` on every OpenWrt line (#1243).

### Fixed
- Refresh the visible event when logd reuses an ID after restart, including after Clear, so an ordinary poll does not leave the previous timestamp or message on screen (#1305).
- Strip the parsed rule-hint prefix before scanning for verdict words, so UCI rule names such as Allow-Ping or Drop-Guest no longer set Action from embedded ALLOW/DROP tokens, including after an `fw4:` tag; keep a colon-tagged `DROP:`/`PASS:` prefix as the verdict, and leave the first `IN=`/`OUT=`/`SRC=`/`DST=`/`PROTO=` key intact so interface values like `br-DROP` are not counted as verdicts (#1299).
- Fail the reproducibility gate when docker-sdk build, package clean, make, or copy-out fails, so a leftover artifact is not hashed twice and reported as OK (#1281).
- Index host Packages with a host-executable `mkhash` instead of the SDK container path `/builder/staging_dir/host/bin/mkhash` (#1282).
- Make the adaptive poll line cap a function of the sample sequence so a 5 s cadence no longer flaps the truncation banner (#1241).
- Reuse the classifier's normalized line and action in the poll summary instead of recomputing them (#1254).
- Keep the first `SRC`/`DST`/`PROTO`/`LEN` when the kernel repeats those keys on ICMP errors and UDP, so the table matches the outer packet (#1237).
- Glue a log prefix only onto the first netfilter key, so `PHYSIN=`/`PHYSOUT=`/`HTYPE`/`MACSRC` no longer overwrite the interface fields (#1251).
- Leave the action unknown unless the log line contains a verdict word; UCI rule logging and `nft log` prefixes without ACCEPT/DROP no longer display as pass (#1238).
- Ignore verdict words and TCP flag tokens inside KEY=value fields, and keep SYN when nf_log appends an OPT trailer (#1280, #1283, #1284).
- Drop a truncated WAN log baseline after a failed save so a later Enable can snapshot again; uninstall no longer treats that empty marker as "logging was unset" (#1240).
- Keep a valid WAN log baseline when restore cannot read the marker, instead of treating a failed read as originally-unset (#1278).
- Reverse DNS for classless (RFC 2317) delegations shows the PTR hostname instead of the CNAME `in-addr.arpa` target (#1244).
- Keep the logging toolbar on its pre-toggle busy label until status refresh returns, restore focus in the logging bar and consent panel across rebuilds, and announce the result from a persistent status region. Logging-toggle failures use a neutral reachability message unless the RPC reports ubus code 6 or -32002 (#1250, #1249, #1247).
- Enabling logging from the empty-state consent panel moves keyboard focus to the toolbar control that replaces that button (#1249).
- Resolve hostnames after each poll without holding the poll coordinator in-flight, so Auto cadence is not blocked by reverse DNS (#1239).
- Re-probe row tint with the solid fallback disabled after a palette change, then re-apply it if paint is still broken (#1252).
- Hold the paused table through queued live-poll frames, hostname paints, scheduler rAF callbacks, and Resume-then-Pause before the RPC returns (#1279).
- Simple view no longer paints long flows over Proto and Rule (#1248).
- Match nft ping-helper add/removal checks to the exact `fwlive-ping ` / `fwlive-ping6 ` prefixes, so a v6-only chain cannot suppress IPv4 insertion; keep the iptables ping LOG rule ahead of ACCEPT (#1286, #1287, #1315).

### Changed
- Clarify that Quick Search matches the displayed rule name and UCI target, and that the Rule suffix is not a clickable Action filter (#1310).
- Drop every locale directory except `po/templates` from the first luci upstream cut so an unlisted translation cannot leak into the `.pot`-only PR (#1313).
- Document optional GitHub Release locale packages (`luci-i18n-fwlive-de`, `luci-i18n-fwlive-ru`, `luci-i18n-fwlive-zh-cn`) and that v0.1.53 is app-only (#1314).
- Hide Fetch budget in Simple view; add a Clear button next to Pause; keep poll-cap diagnostics behind `#diag=1` (#1302).
- Rules map builds UCI name keys without per-rule `json_escape`/`tr` forks (#1253).
- Correct user-guide wording for apk upgrades, WAN logging bit behavior, Rule labels, and client filter substring matching (#1256, #1258, #1259, #1260).
- Document the Simple-view **Show full message** button in the user guide (#1229).
- Mention `npm run test:view` in the contributor change workflow (#1230).
- Install the signed feed on OpenWrt 23.05, 24.10, and 25.12 from one copy-paste snippet (#1235).
- Insert the TCP logging quick test at the top of `input`; an appended `input` rule sees no zone traffic (#1257).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.53] — 2026-10-12

### Fixed
- Revert only a uniquely matching staged WAN firewall `log` delta after abort or commit failure; preserve ambiguous scalar/list edits and verify cleanup. Real-UCI smoke passed on OpenWrt 24.10.8 and 25.12.5 (#1199).
- Preserve startup poll errors when LuCI initializes the footer after `load()` (#1196).

### Changed
- Document nullable timestamps and inferred `action_raw` values in the normalized event schema (#1202).
- Show whether a WAN zone rate limit is configured without implying an overall volume cap; kernel/logd may still constrain total log volume (#1203).
- Clarify uninstall restores the WAN log mask without fwlive's owned bit, preserving unrelated bits (#1204).
- Split the payload README backend bullet into a 23.05+ support floor and separate `nft` detection (no release-version probe) (#1212).
- Validate the package artifact built for each OpenWrt matrix cell before guest install, so stale SDK outputs cannot satisfy the check (#1197).
- Reject malformed README fences in the upstream cut and narrow the css.js color exemption to real palette carriers (#1206, #1207).
- Record the remaining same-option UCI revert race as an accepted residual: libuci's lock protects the rewrite, not fwlive's preceding comparison (#1224).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.52] — 2026-10-06

### Fixed
- Preserve unrelated WAN log-mask bits when reconstructing a missing baseline for already-enabled logging, and retire the saved baseline after successful disable/reload so uninstall preserves later operator changes. If logging is already off but the marker remains, Disable retries `/etc/init.d/firewall reload`; pending changes abort the retry, and reload failure returns `firewall_reload_failed` while keeping the marker. A raced disable retires the marker only for its reported WAN zone (#1166, #1168; #1177).

### Changed
- Clarify baseline retirement after a raced disable commit and make upstream-cut README/artifact checks fail closed for malformed tables and internal references (#1178, #1180).
- Document independent review fallbacks when preferred reviewers are unavailable (#1164).
- Validate release-tag syntax and the checked-out tag commit before installing or running repository code in package-publish and feed-smoke jobs (#1167).
- Reject orphan and malformed README path rows, scope embedded CSS color exceptions to their real carriers, rewrite generated headers case-insensitively, and exercise the symlink guard in production rewrite order (#1182, #1185–#1187, #1191; PR #1192).
- Correct the shipped baseline note for raced Enable commits and align the security-review evidence with the README and existing host test (#1188).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.51] — 2026-10-03

### Fixed
- Preserve the forwarding lab log-prefix separator and add reversible console controls, configurable x86 guest sizing, and explicit vhost/multiqueue experiments (#1134).
- Unlink rules-map dump/TSV files before blocking helpers, preventing pathname residue after plugin-only SIGKILL during that work; surviving helpers can still retain anonymous tmpfs storage (#1133).
- Prepare nft rule prefixes, aliases and JSON string content in one bounded awk stage, removing per-prefix utility forks while retaining precedence, first-wins and reply caps (#1128).
- Preserve representable C0 control bytes and DEL in generated poll summaries using JSON escapes, matching the shell escaper (#1124).
- Preserve adaptive hot/shed state when either poll duration clock sample is unavailable, and accept case-insensitive adaptive-off overrides (#1125, #1127).
- Add a translated, keyboard-operable full-message button to Simple-view rows, preserve expansion focus across keyed repaints, and clarify the Help instructions (#1130).
- Keep Simple-view Action labels and the message button within their cells at larger fonts and in German/Russian, and mention button activation in the Time tooltip and hint (#1147, #1154).
- Give filter-chip invert buttons translated Include/Exclude accessible names while retaining the existing tooltip and filter controls (#1129).
- Give chip removal links and the Action filter select translated, persistent accessible names while preserving keyboard filtering and removal behavior (#1148, #1150).
- Preserve focused chip controls across unchanged live table paints, refresh changed filter strips, and move focus to a deliberate fallback when a chip disappears (#1149).
- Keep upstream-cut translation paths and references aligned with the exported LuCI tree, remove dangling source-only references, and use checked temporary storage for the CLI selftest (#1120; PR #1122).

### Changed
- Record seven controlled 10 Gb/s larger-guest qualification cohorts, real-log adaptive pressure/recovery, and unqualified 80 Gb/s-cap boundary evidence with durable raw artifacts (#1134).
- Check formal rollback decision completion and conditional idealized restore effectiveness, retaining an unfair counterexample and rejecting ambiguous temporal-property attribution (PR #1123).
- Extend formal WAN rollback checks to failure-aware outcomes and add a bounded, test-only observation replay pilot with explicit model/code conformance limits (#1121; PRs #1146, #1163).
- Clarify raw/prepared rules-map fields and the visibility-resume coordinator hook without changing runtime behavior (#1155, #1156; PR #1162).
- Reuse validated firewall KV patterns during classification, removing per-message RegExp construction from the poll path (#1131).
- Extend forwarding-SLO lab reports with aggregate-rate stream control, retained raw traffic, per-sample host/guest telemetry, and response-side viewer poll evidence; preserve private partial evidence on failed runs and report unknown source identity explicitly (#1134).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.50] — 2026-10-02

### Fixed
- Reject non-regular WAN logging lock files before opening them, while preserving first-use creation and the existing lock inode (#1066; PR #1106).
- Validate the static classifier once before processing logs, restore short-circuit evaluation, and reject invalid KV names before generating awk (#1060, #1067; PR #1107).
- Join the initial poll before startup metadata settles, avoiding a second startup read while preserving later refresh and resume requests (#1073; PR #1109).
- Match Source/Destination IP substrings case-insensitively, including uppercase IPv6 hex, while preserving exclusion filters (#1071; PR #1116).
- Canonicalize repeated leading separators before feed staging deletion guards compare protected paths (#1090; PR #1111).
- Prepare lab images at private mountpoints and clean up only acquired mounts with verified sources and owned loop devices (#1095; PR #1112).
- Route corrupt QEMU pidfiles through the explicit force-stop backstop and explain invalid pidfile removal on start (#1084, #1089; PR #1113).
- Preserve installed helpers through artifact reinstall, then verify package status, payload and RPC registration before reporting success (#1097; PR #1114).
- Match native ubus timeout arguments in the budget fixture, reject accidental real-log fallback, and require the pinned 2000-line poll input (#1062; PR #1115).
- Accept util-linux flock denied-open status 66 in the security-gap smoke only after verifying the provider, retaining setup, success and timeout failures (#1098; PR #1119).
- Check Java before TLC downloads and bound each curl transfer (#1087; PR #1108).

### Changed
- Remove the weekly scheduled 25.12 APK feed smoke while keeping release-tag and manual feed validation; strengthen exact resolver-argument and host feed-index failure coverage (PR #1059).
- Publish dated security/code-quality audit reports and refresh the security ledger with scoped proof and accepted residuals (PRs #1100, #1101, #1102).
- Bound identified host-test subprocesses, improve direct-filter and label/count regression oracles, test adaptive lock-create failures under root and non-root users, and check timeout absence across packaging inputs (#1061, #1065, #1075, #1077, #1079, #1081, #1083; PRs #1105, #1110, #1109, #1114).
- Clarify current helper lifetime, nft backend discovery, retained-row age and stylesheet-source guidance; correct the v0.1.48 changelog and require notable per-PR entries (#1082, #1091, #1092, #1093, #1103, #1063; PRs #1117, #1118).

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.49] — 2026-10-01

### Fixed
- Refresh Summary data on successful polls, back off resolver errors, clear expired load-shed status, and avoid duplicate polling during load, visibility, and cadence changes (#1057)

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.48] — 2026-09-30

### Fixed
- Report rules-map truncation independently of lookup failures, with concise rule-name warnings and expandable diagnostics that preserve retained-map state (#1038; PR #1039)
- Bound the Live View rules-map retry budget and skip retries while paused or after a failed poll (#993)
- Size hostname caches for the maximum visible row set and clear the visible refresh paint latch (#982, #995)
- Drop empty negated filters from shared URL hashes (#1019)
- Show the correct opkg and apk install commands for missing kernel log modules (#1017)
- Bound WAN logging lock waits to five one-second intervals, report persistent contention, and skip rollback if a later fwlive toggle intervenes (#1030)
- Refresh buffered rule labels once after a successful rules-map recovery (#1031)
- Keep received rows through empty successful polls and show their age; clarify the stale-row hint (#1033, #1041)

### Changed
- Remove the `coreutils-timeout` runtime dependency and invoke read helpers directly; the log.read invocation uses ubus's native five-second reply timeout after object lookup, while the resolver budget only stops new lookups (#980)
- Live View names each load condition the same way in the status line and banner, tells transport, router-read, and installation poll errors apart, labels both enable buttons **Enable logging**, and explains Summary mode in Help (#1042)
- Live View no longer rewrites the URL hash on every poll-driven repaint; frontend helpers for scoped-IPv6 hostname lookup, substring filter fields, and retry/cooldown constants are shared instead of duplicated (#1043)
- Share WAN logging toggle error replies and the enable/disable preamble (#1044)
- Reuse filtered-row results across status and render consumers when the buffer, filters, and display cap are unchanged (#1032)
- Reject malformed or sparse `CLASSIFY_SPEC` structures in code generation and JS classification; the runtime guard validates on each classification call (#1026)
- Explain already-on WAN-log baseline snapshots and uninstall restore skip conditions in the install guide (#1015, #1016; PR #1027)
- Simplify adaptive limit and reply assembly, skip state writes on an unusable lock path, and reject non-regular poll locks that could block on a FIFO (#1046, #1051)
- Share rpcd jshn loading and JSON append so resolve reports a missing library on its own and bounds each hostname at 253 octets (#1045)

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.47] — 2026-09-28

### Fixed
- Bound rpcd rules-map traversal and peer-drain work, and reject malformed classifier specifications and rules (#969, #977, #978)
- Harden feed point-release pin coverage, SDK build-all argument handling, and QEMU guest readiness deadlines (#968, #970, #976)
- Strengthen view regression contracts and refresh BusyBox classifier/rpcd coverage (#941, #979)
- Clarify Summary-mode recovery, QEMU release guidance, and required lab tooling (#959, #926, #975)
- Name the published `kmod-nf-log` / `kmod-nf-log6` packages in the empty-state install command (#929)
- Color logging failure notices with `--fwlive-deny-color` instead of success green (#938)
- Skip a bare `!` filter chip so an empty negate does not look like a filter (#939)
- Check same-file markdown anchors in linkcheck, and document the fail-closed test opt-out (#942, #908)
- Run the classifier and rpcd selftest under BusyBox awk 1.37, and regenerate the 2000-line log fixture to 1250/750 (#880, #941)
- Keep a verified upstream-cut branch when --replace cannot move a checked-out canonical ref, and reject a second outdir (#890, #922)
- Require a Linux host for the x86 QEMU runner, tell port conflicts to use --stop --force, and accept only an IPv4 hostfwd bind (#918, #919, #920)
- Refuse publish-packages clears outside feed-staging* and out/, and reject unknown ipkg index labels and extra positionals (#917, #921, #922)
- Name the uninstall cases that skip WAN log restore, including a post-reload baseline mismatch, and say a Simple-view Time click expands the row (#936, #927)
- Size the hostname cache to the 2000-row limit so a stable table stops re-resolving (#933)
- Keep a successful poll's status when timeout recovery throws (#904)
- List `coreutils-timeout` next to the other runtime packages in install docs (#931)
- Describe the off-state watch strip as the Enable logging button (#940)
- Drop leftover checkout credentials from dependency-review and pin every workflow (#916)
- Accept QEMU runner `--stop`/`--force` in either order and reject extra args (#924)
- Clear a live non-QEMU pidfile on `--stop`, and verify `--force` until the guest is gone (#888)
- Label src/dst/q include chips as contains so they match substring filters (#928)
- Keep a hostname paint pending across a hidden-tab epoch bump so return still forces the frame (#934)
- Retry a thrown rules RPC without wiping a good map, and refresh buffered labels on a successful load (#905)
- Map UCI set/delete/commit failures and post-commit races to distinct logging notices (#937)
- Keep `/etc/fwlive` across sysupgrade and snapshot the WAN log baseline on already-on enable (#935)
- Encode nft dump TSV with an index/substr walk so BusyBox awk 1.37 keeps tab and backslash prefixes (#879)
- Treat jsonfilter empty-array extract as a healthy empty poll (#932)
- Raise the adaptive summary byte cap from 256 to the documented 1 KiB (#930)
- Document MODE=json as a comma-joined record fragment and pin a two-entry assertion (#780)
- Document the `npm test` vs CI delta and add `npm run test:ci` (#796)
- Pin `logread-2000.json` row and classify counts (#795)
- Fail `fwlive-logging.test.sh` on skips when `CI=true` or `FWLIVE_TEST_REQUIRE_ZERO_SKIPS=1` (#794)
- Await poll-call counts with `waitFor` instead of a fixed sleep (#792)
- Queue default harness `requestAnimationFrame` and flush it in tests (#790)
- Pin timestamp-strip and `fw4:` rule-hint vectors in the shell summary parity gate (#781)
- Give the view harness `classList`, `style`, and `querySelector` so tint-fallback runs (#770)
- Pin parser-sync filter outcomes for all 20 samples (#765)
- Run `fwlive-logging.test.sh` as its own labelled host-suite step (#764)
- Document skipped release numbers, owner test-policy links, and pin-site checklists (#845, #844, #843, #823, #820, #819, #818)
- Fail closed on missing lint tools, ruff, and busybox instead of implicit `npm ci` or a silent macOS skip (`FWLIVE_ALLOW_SKIP=1` is the loud opt-out) (#802)
- Pin shell-filter metachar classify results and the filtered JSON shape (#801)
- Render chips smoke through the real `E` harness (#800)
- Use unique symlink temp dirs and attribute `/tmp/fwlive-*` leak scans to this test's nft prefix (#799)
- Log whether shell-filter and corpus gates use host `jsonfilter` or the node stub (#798)
- Capture `uci show firewall` once per `rules` call (#774)
- Stop `map_prefix_with_label` after 512 lines so first-wins duplicates cannot walk an unbounded dump (#767)
- Refuse a symlinked or group/other-writable WAN-log baseline directory before `printf >` (#777)
- Refuse a group/other-writable adaptive state directory before the PID-predictable tmp+mv write (#776)
- Keep uninstall stdout free of rpcd JSON when baseline restore fails (#779)
- Dedup `map_add` keys before `json_escape` so repeated prefixes skip a fork (#825)
- Skip already-validated resolve repeats before they consume a lookup slot (#772, #828)
- Remove rules-map dump temps on normal exit and catchable EXIT/HUP/INT/TERM paths (#775); SIGKILL cannot run traps. The later #1133 mitigation removes pathnames before blocking work, while preserving the accepted helper/storage lifetime limit.
- Key row reuse on resolved hostnames so expand and resolve paints rebuild only changed rows (#784)
- Refresh the status line on scroll only when `followLive` flips (#782)
- Reset `lastBatchNewIdCount` on a failed poll so the next paint is not costed from the previous batch (#789)
- Accept IPv6 zone suffixes in `isLikelyIp` and resolve the bare address (#788)
- Keep a `forceNextRender` reservation when the queued frame is dropped for an epoch mismatch (#787)
- Keep existing live-mode rows when a poll batch normalizes to zero rows (#785)
- Declare `coreutils-timeout` as a runtime dependency so stock OpenWrt installs retain bounded rpcd operations; report an incomplete installation when the provider is unexpectedly absent (#761)
- Keep poll JSON valid when a killed classifier leaves a truncated filter body (#768)
- Keep unlabeled log-prefix hints whose names look like `echo` flags (`-n`, `-E`) (#771)
- Bound `fwlive.resolve` with `/proc/uptime` so a backward NTP step cannot stretch the lookup loop (#827)
- Restore unlisted `#action=` hash values by injecting the missing SELECT option (#831)
- Keep `constructor:` / `__proto__` log prefixes from painting Object builtins into the Rule cell (#783)
- Refuse `publish-packages.sh` staging clears of `/`, `$HOME`, the repo root, or paths outside the tree (#766)
- Reject off-pin SDK `--version` values instead of silently flooring them to the pinned patch (#804)
- Keep feed publish layout on the major.minor line so a point-release bump still writes `/24.10/` (#806)
- Fail classifier codegen on an unrecognised `CLASSIFY_SPEC` predicate instead of emitting a dead `if (0)` branch (#826)
- Restore only documented filter keys from the URL hash; `#fetch-mode` / `#row-tint` stay persisted (#830)
- Keep the status line and adaptive banner aligned when `adaptive: 0` still reports truncated or load-shed (#829)
- Refuse a bare `qemu-wait-guest.sh --cmd` and poll SSH in BatchMode so a password prompt cannot hang past `MAX_WAIT` (#839)
- Stop the QEMU guest if `validate-feed-smoke.sh` fails after start (#838)
- Pin Node 22 on `publish-packages` `build-publish` so the release lint gate matches `fwlive-test` (#842)
- Do not persist `GITHUB_TOKEN` on the remaining `fwlive-test.yml` checkouts (#817)
- Abort Packages index filtering on write/I/O errors instead of signing a partial file (#821)
- Refuse to stage a feed when either public key is missing (#803)
- Keep every `poll.add` callback in the Node view harness, matching the browser fixture (#837)
- Exercise extracted LuCI modules under `'use strict'` in the Node and browser harnesses (#836)
- Pin `id` / `log_id` in the parser corpus, including the id-less composite fallback (#835)
- Assert fetch-budget helpers by method body, not unbounded token-presence regexes (#834)
- Drive leading-zero WAN `log` values through the UCI stub so the status JSON path is actually exercised (#832)
- Name every 8080/2222 owner in QEMU host-port conflict errors (#816)
- Validate QEMU hostfwd ports and fail closed when `ss` cannot probe them (#809)
- Reject non-numeric or out-of-range `MAX_WAIT` / `INTERVAL` / SSH port in `qemu-wait-guest.sh` (#810)
- Pass feed URLs into the guest as `env` assignments instead of interpolating them into the remote shell (#815)
- Capture the QEMU child PID and fail fast if it dies or the SSH port is not listening before the long wait (#805)
- Stop QEMU from a pidfile; pattern `pkill` only with `--force` (#808)
- Probe mkhash in a subshell so `feed_publish_stage_opkg_host` cannot leave `SDK_MATRIX_*` on the last cell (#814)
- Honor `docker-sdk.sh build-all --target/--version` even when the value matches the default (#813)
- Save and restore caller RETURN/EXIT traps in feed-publish, feed-keys, and validate-matrix (#812)
- Bound `wait-feed-pages.sh` curls and report every pending URL each round (#811)
- Find `luci-app-fwlive_*.apk` in the reproducibility gate, matching copy-out and feed staging (#807)
- Rewrite the guest fwlive feed source instead of appending a second URL, and refuse unsafe feed URLs before they reach ssh (#840)
- Refuse an upstream cut on a dirty package tree, split onto a temporary branch unless `--replace`, and skip non-UTF-8 assets instead of crashing (#841)
- Expand a log row from the Time cell, not Action — Action is a filter link (#822)
- Enter Summary mode on the first slow poll; three fast samples still leave it (#786)

### Changed
- Record that a version-changing 25.12 APK upgrade keeps the WAN zone `log` bit (`post-upgrade` only) (#848)

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.46] — 2026-09-26

### Changed
- Linux x86_64 is the only supported development host; macOS is editing-only (#736)
- Filter URL hashes use `history.replaceState` so a shared view does not stack Back entries (#708)
- Shareable-hash docs include Manual-mode `poll=manual` and `maxraw=` (#759)

### Fixed
- Keep nft log prefixes that contain a tab as one rules-map key (#757)
- Live View: treat initial `logging_status` rejection as unknown; map WAN-toggle errors and persist notices; keep Disable when logging is on with a blocker; keep Pause during hostname resolve; show the full expand-panel message; repaint summary Show-rows (#756, #706, #654, #656, #660, #661, #694, #679, #682)
- Parser: share CLASSIFY_SPEC trim including NBSP; keep ECE/CWR in the TCP flag tail; treat non-string log messages as noise; share rule-hint extraction with `top_rules` (#718, #697, #692, #723)
- rpcd/logging: read UCI zone sections without globbing; enforce `is_uci_style_name` on the whole string; fail closed when the adaptive lock cannot be opened; require `messages_received` for healthy samples; keep a structured rules reply on TSV failure; preserve WAN log baseline through reload and fail restore when staging never applied (#746, #739, #712, #655)

### Added
- Translate filter-chip field labels (#704)

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.45] — 2026-09-20

### Security
- Pin the OpenWrt 23.05 `base` feed to peeled `v23.05.5` and require 40-hex `src-git` pins; refuse host-sign when materialized feed HEADs do not match (#411, #412)

### Changed
- Document the current support floor as OpenWrt **23.05+**; **21.02** and **22.03** remain historical lab notes only. The v0.1.44 footer below records that release's former matrix.
- Package `LUCI_DESCRIPTION` and remaining user-facing docs now match the ACL-only menu and firewall4/nft rules-map contract; iptables-tagged log lines still classify.

Supported OpenWrt: **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.44] — 2026-09-17

### Changed
- Luci-cut generated headers are labels only (no out-of-tree repo, no do-not-edit); wrap the sticky-dir lock comment
- Luci FormalityCheck / PR body: “This commit ships po/templates only” (not “First commit”)
- Reflow comments left ragged after tracker-id parentheticals were dropped
- Record the OpenWrt 25.12 process and memory load profile, including x86_64 and armsr results (#363, #364)

Supported at the v0.1.44 release: **21.02**, **22.03**, **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.43] — 2026-09-17

### Changed
- Isolate render scheduling ownership in a dedicated module while preserving epoch-safe frame coalescing, token-bucket throttling, forced paints, and disposal (#359, refs #340)

### Added
- Regression coverage for stale frames, force reservations, scheduler lifecycle, and browser animation-frame adapter binding (#359)

Supported OpenWrt: **21.02**, **22.03**, **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.42] — 2026-09-16

### Changed
- Add always-on adaptive poll shedding, client visibility pause/RTT backoff, and a weak-device display cap so the live view degrades predictably under sustained load (#306, #331, #339, #341, #343)
- Add Auto/Manual fetch-budget controls and restore preferences before the first poll; extract polling lifecycle and render-policy decisions into focused modules (#347, #348, #352, #353, #356, #357)
- Extract parser/filter responsibilities while preserving the core/LuCI mirror and generated-classifier contracts; add fail-closed source-to-POT drift checks (#323, #333, #334)

### Added
- Reusable QEMU routed-forwarding SLO, adaptive-flood, memory-census, and fetch-budget qualification harnesses with recorded x86 and armsr evidence (#306, #308, #319, #339, #344, #345, #349)
- Coverage for weak-device rendering, native visibility behavior, coordinator disposal, fetch budgets, and pure render-policy decisions (#339, #350, #351, #352, #356)

### Fixed
- Keep adaptive state updates fail-safe under lock, filesystem, and concurrent-update failures, with expanded shell and rpcd regression coverage (#306)

Supported OpenWrt: **21.02**, **22.03**, **23.05**, **24.10** (opkg) · **25.12** (apk)

Feed install: [binary-feed.md](docs/binary-feed.md) · Menu: **Status → Firewall Live View**

Requires firewall rules with **`log`** — [enabling firewall logs](docs/user/enabling-firewall-logs.md)

Manual install: [installation.md](docs/user/installation.md)

## [v0.1.41] — 2026-09-11

### Fixed
- Contain OpenWrt jshn parsing inside a `set +u` subshell so strict-mode callers no longer abort poll/resolve on 24.10.8; real-jshn host coverage across five pinned releases + dual-arch QEMU smoke matrix (#317, #315, #316)

### Changed
- GitHub Release bodies are generated from the matching CHANGELOG section instead of `--generate-notes` (which shipped near-empty bodies for direct-commit tag ranges); missing fold falls back loudly (#324)

### Performance
- Extract the generated firewall-event classifier to a standalone `.awk` asset (`awk -f`) and stream filter stdin directly into jsonfilter — filter hot path 5 → 3 execs per poll, document capture removed, missing asset fails closed with `classifier_missing` (#322, refs #321/#308)

### Added
- Fork/exec census harness and armsr device budget-split table as the #308 profiling baseline (#311, #320); measured z3 full-verification timings (#318)

## [v0.1.40] — 2026-09-09

### Fixed
- Prepare the SDK cache before validating its path and install release validation tooling (#44)

## [v0.1.39] — 2026-09-09

### Fixed
- Restore shell strict mode while isolating OpenWrt jshn parsing from nounset state variables (#312, #313)

## [v0.1.38] — 2026-09-05

### Fixed
- B-1 canonical WAN zone identity for `uci changes` — `@zone[N]` and `cfg…` ids for the same WAN stay distinct from duplicate `name=wan` sections (#267, #239)
- Keep feed signing keys out of workspace-mounted build containers (#270)
- Require opt-in for insecure SSH in `agent-build-and-deploy` (no default host-key bypass)
- luci#8992 review follow-ups after v0.1.37: `timeout_missing` as warning, non-sticky rules-error UI, warn-tint degraded backend span (#253, #255, round-2/5 hygiene)

### Added
- Test coverage wave: timeout / `run_with_timeout` pins, upstream-cut / `.pot` parity, `rules_truncated` smoke, F5 Z3 idempotency + colon-drop/P3, C1 parser corpus, C2 lab Playwright bundle (#277–#284, #272–#276)
- Multi-model VVAH security audit playbook and honest-gap QEMU smoke (#268)

### Changed
- Validation matrix: measured Tier-2 times, warm lab Playwright bundle notes, flake history (#281, #284)
- Docs: upstream-merge lessons from luci#8992 waves; AGENTS.md upstream link anchors

## [v0.1.37] — 2026-08-31

### Security
- Rules map temp files use mktemp-only on sticky `/tmp` with POSIX `[ -k ]` (no `stat -c` on BusyBox) (#227, #204 class)
- Poll line count clamp rejects over-long digit strings before numeric compare (#221, #227)
- Declare `+jsonfilter` in `LUCI_DEPENDS`; missing filter exits non-zero with `error` (#220, #228)
- `json_escape` lives in `fwlive-logging.sh` so prerm does not fail standalone (#222, #228)

### Fixed
- Rules map reaches the client (no pipeline-subshell discard); global first-wins dedup (#217, #227)
- `fwlive.resolve` uses BusyBox `nslookup` instead of absent `getent` (#218, #228)
- Classifier is one awk pass per poll (not O(entries) forks); JSON filter decodes libubox escapes (#219, #228)
- UCI rule names with whitespace are not word-split into junk keys (#226, #228)
- Empty poll success returns `{"log":[]}`; `json_escape` preserves blank lines (#228)

### Changed
- Poll fetch depth scales with row limit (`rowLimit*4`, full ring when paused) (#228)
- Upstream cut strips `SOURCE_DATE_EPOCH` block; `PKG_VERSION`/`APP_VERSION` gate in baseline (#224, #228)
- Dual-maintenance policy and dependency prose in README (#225, #228)

## [v0.1.36] — 2026-08-25

### Security
- WAN logging lock moved to root-only `/etc/fwlive/logging.lock` (created with umask 077); production path rejects non-root-owned or group/other-writable lock dirs (#204)
- Symlink guard on the WAN logging lock path before truncate/chmod (#204)
- Removed unpinned `@playwright/mcp` from repo MCP config (#205)
- Security-review ledger refreshed with the 2026-08-23 pass (#206)

### Fixed
- Uninstall restores WAN zone `log` to the value before the first **Enable logging** via Live View (`prerm` + `/etc/fwlive/wan-log-baseline`) (#195)

### Changed
- Removed **Chip style** from Display options; filter chips always use the labels presentation (#195)

### Added
- `scripts/qemu-reset-wan-logging.sh` and `scripts/qemu-logging-uninstall-smoke.sh` for lab verification (#195)

## [v0.1.35] — 2026-08-21

### Security
- Strict IPv4/IPv6 validation in `is_resolvable_address` — hostname-shaped tokens (dotted-hex) no longer reach getent; multi-line input rejected wholesale (#192)
- WAN log toggle: staging+commit moved behind a last-moment foreign-staging gate with post-commit verification — no sweeping unrelated staged deltas, no reverting foreign data (#193)

## [v0.1.34] — 2026-08-18

### Security
- Pin SDK digest before signing-secret mounts (R7 / #179, #181)

### Changed
- `AGENTS.md` compressed to a brownfield hazard list; rules stay in owner docs (#180)

## [v0.1.33] — 2026-08-12

### Security
- Feed signing keys stay mode 0600 through decode/normalize (S1 / #165, #170)
- Pin `usign` fetch and verify SDK tarball sha256 before extract (S2 / #166, #171)
- Create WAN-logging lock at mode 0600 (S3 / #167, #172)
- WAN-logging enable/disable: named/anonymous WAN zone lookup; refuse when firewall UCI changes are pending (S4 / #168, #173)

### Changed
- Simple view: hint line and Time tooltip mention row click to expand the full message (#118, #175)
- Watch strip G Hybrid: left-aligned clusters, merged WAN logging control, segmented Detail/Message toggles (#176)
- Flow column arrow uses bold weight for clearer src → dst scanning (#176)
- Protocol filter is a grouped select (Common / Also seen / Exclude) with an always-on custom field (typing wins) (#176)
- Lab/SDK pins: OpenWrt **24.10.8** and **25.12.5** (#130, #174)

### Added
- Security review ledger documenting control proof status (#169)
- Tests: Node coverage for proto menu/custom precedence; Playwright smoke for proto pair + segments (`scripts/qemu-proto-ui-smoke.sh`) (#176)

## [v0.1.32] — 2026-08-11

### Security
- Route all `E()` string children through text nodes (uniform array form); bump `PKG_VERSION` to 0.1.32 (#148, #158)
- LuCI-accurate `E()` harness with DOM-render discrimination so renderer regressions fail CI (#149, #155)
- Remove `/tmp` trust from feed signing paths (#142, #157)
- SHA-pin GitHub Actions and route workflow-dispatch inputs via env (#143, #146, #156)

### Fixed
- Capture log prefix/comment with escaped quotes (#124, #125)
- Bound `ubus fwlive.resolve` to a wall-clock budget (#147, #161)
- Serialize WAN logging toggles with `flock` (#151, #163)
- Verify sha256 of downloaded lab images + u-boot; record resolved SDK image digests in the release manifest (#144, #145, #159, #162)
- Resilient feed fetch and link-check retry on curl code 000 (#122, #127, #152, #160)

### Added
- `SECURITY.md` disclosure policy (#123)
- Security model doc: trust boundaries, untrusted-input inventory, and testable security invariants ([`docs/developer/security-model.md`](docs/developer/security-model.md)) (#139)
- `AGENTS.md` — router for coding agents; each rule links to its canonical document (#139)
- Repeatable `security-audit` skill under `.cursor/skills/` (#139)
- Automated git subtree re-cut script for upstream PRs (#116, #117)

### Documentation
- Architecture doc output-encoding rule corrected; security model is the single source (#137, #139)
- Binary-feed install fold; README Tests/License badges; renderer-test and link-checker notes (#113, #119, #139)

## [v0.1.31] — 2026-07-31

### Added
- First-run empty state, one-time logging consent panel, and WAN logging readiness text on the watch strip (#112)
- Single-source classification: `CLASSIFY_SPEC` in `core/fwlive-log.js`, generated shell classifier; LuCI classify parity via gate + preserve region (#84, #95, #97)
- CI shell↔JS parity under BusyBox ash (`SH=busybox sh`) (#103)
- Markdown link checker (internal + external) in the host test gate (#107, #110)

### Fixed
- First-run empty state showed Enable WAN logging twice (consent panel and empty-state CTA) (#112)
- LuCI wrapper gate deep-equals full `CLASSIFY_SPEC` (not only `actionWords`) (#99)
- Shell non-firewall prefixes use word-boundary globs matching JS (`dnsmasqfoo` class) (#100)
- More filters / Help disclosure arrows under custom themes (#105)

### Changed
- User guide First visit path with empty → after-Enable → daily-use screenshots (#112)
- Log table grows with the browser window (was capped at 800px) (#112)
- **Show Detail** widens the page past LuCI’s 940px column; Simple view keeps the normal width (#112)
- Parser sync gate uses classify goldens + shell codegen freshness / LuCI wrapper gate (drops `PARSER_SYNC_VERSION` counter) (#84)
- `normalizeAction` derives pass/deny-class words from `CLASSIFY_SPEC.actionWords` (#101)
- Behavior-preserving cleanup: parser, rpcd shell, logging.js, view extracts (#90, #91, #92)
- Extract fwlive CSS from escaped `css.js` into `fwlive.css` (#87, #96)
- Stream `@.log[*]` once in `fwlive-log-filter.sh` (#93)
- Shellcheck libexec/rpcd scripts in the host test gate (#94)
- Remove `archive/`; add `npm test` alias (#98)

### Documentation
- Document LuCI gate-not-generator design (banner, `gen-all.sh`, contributing) (#102)
- Fix broken links (`blob/main`→`master`, archive refs, iptables relative path); align Stage 6/7 status (#107, #108, #109)

---

## [v0.1.30] — 2026-07-31

### Changed
- Live View A2 chrome: watch strip (Pause/Resume, logging CTA, Show Detail) + grouped Display options drawer; remove Auto-refresh checkbox (#77)

### Fixed
- Accessible row-tint palette pinned to teal/orange (no Bootstrap `--warn-color-high` yellow) (#75, #76)

---

## [v0.1.29] — 2026-07-28

### Added
- Selectable filter chip styles (Labels / Symbols / Tone) with localStorage persistence (#18, #38)
- Row tint toggle (on/off) with Classic (green/red, default) and Accessible (teal/orange) palettes (#40, #47, #49)
- Theme tint fallback when LuCI theme CSS variables do not paint pass/deny row backgrounds
- Security-only Dependabot config for npm, Docker, and GitHub Actions (#42)
- gitleaks pre-commit hook for local secret scanning (#41)

### Fixed
- Pause → resume no longer drops live events; pause buffer is merged on resume (#43, #44)
- Parser version sync (v3), overlapping poll guard / `pagehide` cleanup, and filter input debounce (#43, #45)

### Changed
- CI workflows set explicit `GITHUB_TOKEN` permissions (#39)

---

## [v0.1.28] — 2026-07-27

### Documentation
- Consolidated planning/spec docs into ROADMAP.md
- Restructured over-long user docs (Quick Start first)
- Added CHANGELOG.md, FAQ.md, and upgrade guide
- Fixed cross-reference accuracy and review findings throughout

---

## [v0.1.27] — 2026-07-24

### Changed
- Refactored `fwlive.js` into modular files: `constants.js`, `css.js`, `tint.js`, `links.js`, `chips.js`, `logging.js`, `table.js`
- All modules now use `baseclass.extend` for proper LuCI lifecycle

### Fixed
- Firefox console errors from baseclass usage
- `qemu-install-fwlive.sh` syncs all module files

---

## [v0.1.26] — 2026-07-23

### Security
- Removed session ACL grant for direct `ubus log.read` — poll now reads logd inside the rpcd plugin only
- Hardened `resolve` reverse DNS: IPv4/IPv6 shape validation before lookup
- JSON escaping for rpcd responses
- MAC address redaction in UI display

### Fixed
- WAN zone logging disable: clear only filter-log bit 0, preserving other zone bits

### Added
- Po/i18n template (`luci-app-fwlive.pot`)
- SPDX headers on shell scripts
- Upstream publish checklist

---

## [v0.1.25] — 2026-07-21

### Changed
- Minor packaging fixes

---

## [v0.1.24] — 2026-07-18

### Added
- WAN zone enable/disable logging toolbar buttons on Live View page
- `ubus fwlive.logging_status`, `enable_wan_logging`, `disable_wan_logging`
- `fwlive-logging.sh` helper script
- ACL grants for write operations

---

## [v0.1.23] — 2026-07-11

### Changed
- Backend and matrix improvements

---

## [v0.1.22] — 2026-07-03

### Changed
- CI and build improvements

---

## [v0.1.21] — 2026-07-03

### Changed
- Backend improvements

<!-- v0.1.20 was never tagged or folded; compare v0.1.21 → v0.1.19. -->

---

## [v0.1.19] — 2026-06-27

### Added
- 22.03.7 lab sign-off

### Changed
- Build and smoke infrastructure

---

## [v0.1.18] — 2026-06-27

### Added
- fw4 rule name resolve via `ubus fwlive rules`
- **Show hostnames** checkbox (default off) with `ubus fwlive resolve`
- Server-side firewall-only read via `ubus fwlive poll`

---

## [v0.1.17] — 2026-06-20

### Added
- 21.02.7 (fw3/iptables) lab sign-off
- `fwlive-iptables-ping-log.sh`

### Fixed
- 21.02 LuCI compatibility (lua prefix dispatcher)
- Release asset publish and wrap bug from 21.02 support

---

## [v0.1.16] — 2026-06-20

### Added
- OpenWrt 21.02 fw3/iptables support in the SDK matrix and binary feed
- `docs/openwrt-21.02-compat.md` and related install/requirements notes

---

## [v0.1.15] — 2026-06-20

### Added
- 21.02.7 SDK build and x86 QEMU smoke sign-off

---

## [v0.1.14] — 2026-06-19

### Added
- Parameterized validation matrix (`validate-openwrt.sh`)
- Baseline validation gate (`validate-baseline.sh`)
- Full matrix validation (`validate-openwrt-all.sh`)

---

## [v0.1.13] — 2026-06-14

### Added
- Filter operators: `!` prefix for is-not / not-contains
- Action dropdown includes **not pass**, **not drop**, etc.
- Flood banner, token bucket render cap
- **Simple / Detailed** view toggle with `localStorage` persistence
- URL hash `view=detailed`
- Click-to-filter on action, protocol, interface, address cells
- Filter chip bar (show + clear active filters)
- `matchesFilter()` AND logic for multi-field filtering
- Row expand/collapse for raw message in Simple view
- `qemu-smoke-fwlive.sh` headless checks

---

## [v0.1.12] — 2026-06-14

### Changed
- Package version bump for feed republish

---

## [v0.1.11] — 2026-06-14

### Fixed
- GitHub Actions publish workflow write permissions

---

## [v0.1.10] — 2026-06-14

### Fixed
- Wrong CI sign path for package feed

---

## [v0.1.9] — 2026-06-14

### Added
- **Auto-refresh** checkbox (maps to `paused`)
- **Limit** dropdown (25…2000, default 100)
- `localStorage` persistence for view preferences
- Status line: `shown/limit` while paused/live

---

## [v0.1.8] — 2026-06-14

### Added
- Pause/resume toolbar button
- Buffer status line
- Row message wrap/one-line toggle

---

## [v0.1.7] — 2026-06-14

### Added
- **Rule** column with `rule_hint` from nft log prefix
- Deep link to firewall admin from Rule column
- `ubus fwlive poll` server-side filter

---

## [v0.1.6] — 2026-06-14

### Added
- Stage 2 schema hardening: `interface_in`/`out` split, normalized `action` enum, `flags`/`length` parsing
- Schema test fixtures and assertions

---

## [v0.1.5] — 2026-06-13

### Added
- Firewall-only feed (`isFirewallEvent` heuristic)
- Normalized table columns and client-side filters
- Live polling (~1s), URL hash filter persistence

---

## [v0.1.4] — 2026-06-13

### Added
- Initial working LuCI view (`view.extend`)
- Basic JSON-RPC to `ubus log.read`
- Quick search and field filters

---

## [v0.1.3] — 2026-06-13

### Fixed
- GitHub Actions artifact copy-out (uid mismatch)

---

## [v0.1.2] — 2026-06-13

### Added
- Reproducible build verification
- SDK build matrix

---

## [v0.1.1] — 2026-06-13

### Added
- Signed opkg/apk feed at GitHub Pages
- Initial GitHub Releases publishing
- Basic CI pipeline

---

[v0.1.46]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.45...v0.1.46
[v0.1.45]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.44...v0.1.45
[v0.1.44]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.43...v0.1.44
[v0.1.43]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.42...v0.1.43
[v0.1.42]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.41...v0.1.42
[v0.1.41]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.40...v0.1.41
[v0.1.40]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.39...v0.1.40
[v0.1.39]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.38...v0.1.39
[v0.1.38]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.37...v0.1.38
[v0.1.37]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.36...v0.1.37
[v0.1.36]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.35...v0.1.36
[v0.1.35]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.34...v0.1.35
[v0.1.34]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.33...v0.1.34
[v0.1.33]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.32...v0.1.33
[v0.1.32]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.31...v0.1.32
[v0.1.31]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.30...v0.1.31
[v0.1.30]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.29...v0.1.30
[v0.1.29]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.28...v0.1.29
[v0.1.28]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.27...v0.1.28
[v0.1.27]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.26...v0.1.27
[v0.1.26]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.25...v0.1.26
[v0.1.25]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.24...v0.1.25
[v0.1.24]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.23...v0.1.24
[v0.1.23]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.22...v0.1.23
[v0.1.22]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.21...v0.1.22
[v0.1.21]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.19...v0.1.21
[v0.1.19]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.18...v0.1.19
[v0.1.18]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.17...v0.1.18
[v0.1.17]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.16...v0.1.17
[v0.1.16]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.15...v0.1.16
[v0.1.15]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.14...v0.1.15
[v0.1.14]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.13...v0.1.14
[v0.1.13]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.12...v0.1.13
[v0.1.12]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.11...v0.1.12
[v0.1.11]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.10...v0.1.11
[v0.1.10]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.9...v0.1.10
[v0.1.9]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.8...v0.1.9
[v0.1.8]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.7...v0.1.8
[v0.1.7]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.6...v0.1.7
[v0.1.6]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.5...v0.1.6
[v0.1.5]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.4...v0.1.5
[v0.1.4]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.3...v0.1.4
[v0.1.3]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.2...v0.1.3
[v0.1.2]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.1...v0.1.2
[v0.1.1]: https://github.com/lucas-albers-lz4/fwlive/releases/tag/v0.1.1
[v0.1.49]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.48...v0.1.49
[v0.1.48]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.47...v0.1.48
[v0.1.47]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.46...v0.1.47
[v0.1.50]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.49...v0.1.50
[v0.1.51]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.50...v0.1.51
[v0.1.52]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.51...v0.1.52
[v0.1.53]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.52...v0.1.53
[v0.1.64]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.63...v0.1.64
[v0.1.63]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.62...v0.1.63
[v0.1.62]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.61...v0.1.62
[v0.1.61]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.60...v0.1.61
[v0.1.60]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.59...v0.1.60
[v0.1.59]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.58...v0.1.59
[v0.1.58]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.57...v0.1.58
[v0.1.57]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.56...v0.1.57
[v0.1.56]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.55...v0.1.56
[v0.1.55]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.54...v0.1.55
[v0.1.54]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.53...v0.1.54
[v0.1.65]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.64...v0.1.65
[v0.1.66]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.65...v0.1.66
[v0.1.67]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.66...v0.1.67
[v0.1.75]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.74...v0.1.75
[v0.1.74]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.73...v0.1.74
[v0.1.73]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.72...v0.1.73
[v0.1.72]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.71...v0.1.72
[v0.1.71]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.70...v0.1.71
[v0.1.70]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.69...v0.1.70
[v0.1.69]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.68...v0.1.69
[v0.1.68]: https://github.com/lucas-albers-lz4/fwlive/compare/v0.1.67...v0.1.68
