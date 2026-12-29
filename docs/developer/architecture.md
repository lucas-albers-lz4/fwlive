# Architecture

The LuCI view uses JavaScript in the browser. On the router, one `fwlive`
rpcd object receives read requests and WAN logging requests.

## Submitted LuCI pair

The [LuCI proposal](upstream-openwrt.md#prep-in-this-repo) requires `luci-lib-fwlive`.
The standalone feed has [different paths](#openwrt-2512-rpc-implementations).
See the [source map](../../MAINTAINERS.md#find-the-source) before changing shared files.

The browser calls one of six methods. The app supplies the ACL and
the [C1 launcher and loader](../../experiments/ucode-rpcd/c1/README.md).
The [native dispatcher](../../native/luci-app-fwlive/root/usr/libexec/fwlive-poll/dispatcher.uc)
selects the method. The library supplies the compiled guard and readers.
The earlier C1 dispatcher remains available for comparison.

When a request arrives, rpcd starts the launcher, which execs the guard. The guard verifies
the rpcd parent and execs a ucode entry point. It loads the dispatcher in
the same PID. The loader handles the discovery error path so a broken
import cannot leave rpcd waiting for a method signature. A Poll owner
runs inside it and starts guarded source, filter and publication children
in sequence. Rules and PTR each start a bounded reader whose worker is
PID 1 in a private PID namespace. Poll has two slots. Both peers share
two other slots. Each child inherits its owner's open slot descriptor.

The guard couples the three read chains to rpcd lifetime. Status runs in
process without that death signal. Enable and Disable use the
[native WAN owner](../../native/README.md). The package retains a separate
shell recovery path for removal. A disconnected client cannot
tell from its reply alone whether the change committed. The
[offline lifetime tests](ucode-rpc-validation.md#c1-worker-lifetime)
check cancellation and post-commit reload separately.

## Data path

This diagram shows the shell Poll path. The
[native RPC diagram](#openwrt-2512-rpc-implementations) shows the paths for
OpenWrt 25.12 with the matching runtime.

```mermaid
flowchart LR
  subgraph Browser["Browser · LuCI session"]
    UI["View + JS helpers<br/>poll · parse/filter · render<br/>Auto: RTT → 1 / 2 / 5 s"]
  end
  subgraph ACL["rpcd ACL"]
    METHODS["Read: poll · rules · resolve · logging_status<br/>Write: WAN logging enable / disable"]
  end
  subgraph Router["Router"]
    RPC["Root rpcd/fwlive + helpers<br/>Auto: processing time → line cap"]
    LOGS["fw4/nft → kernel → logd<br/>UCI · nf_log · nslookup"]
    FILTER["fwlive-log-filter.sh<br/>shell classifier"]
  end
  UI -->|separate read / write calls| METHODS --> RPC
  RPC -->|root-only ubus log.read| LOGS
  LOGS -->|raw log entries| RPC
  RPC -->|stdin| FILTER
  FILTER -->|filtered JSON| RPC
  RPC -->|WAN config / reload| LOGS
```

The app reads log entries from `logd`.

The primary copy of `CLASSIFY_SPEC` is in `core/fwlive-log.js`.
`./scripts/gen-all.sh` generates the shell and AWK classifier.
`gen-luci-wrapper.js` makes sure that the LuCI copy has the same classifier
rules. The rpcd object uses the package's classifier during operation.

## Poll request and adaptive Auto

The two Auto controls use separate measurements. The browser uses the
round-trip time (RTT) to select the next Poll interval. The router uses the
processing time to select the next line limit. This sequence shows the shell
Poll path.

```mermaid
sequenceDiagram
  participant UI as LuCI view + poll coordinator
  participant RPC as root rpcd/fwlive
  participant CAP as fwlive-adaptive-cap.sh
  participant LOGD as ubus log.read / logd
  participant FILTER as log filter + classifier
  UI->>RPC: fwlive.poll(requested lines)
  RPC->>CAP: plan using prior processing duration
  CAP-->>RPC: selected line cap
  RPC->>LOGD: ubus -t 5 log.read(lines)
  LOGD-->>RPC: raw log entries
  RPC->>FILTER: raw JSON via stdin
  FILTER-->>RPC: firewall-only JSON
  RPC->>CAP: record read + filter duration and served lines
  RPC-->>UI: filtered reply + adaptive metadata
  Note over UI: The view measures RTT, classifies the entries again,<br/>applies the filters and shows the rows.
  Note over UI: Three consecutive samples in one range set the interval.<br/>Under 300 ms → 1 s, 300–1500 ms → 2 s.<br/>Over 1500 ms or an error → 5 s.
  Note over CAP: The router uses its processing time.<br/>The new line limit applies to the next Poll request.
```

## OpenWrt 25.12 RPC implementations

The 25.12 feed contains a `noarch` app and runtime APKs for `x86_64` and
`aarch64_generic`. On those targets, `apk` uses the runtime's `install-if`
rule. The rule requires the matching app version and `libc`. The runtime
needs `ucode-mod-resolv` for reverse DNS (PTR).

The diagram shows the native RPC paths with the matching runtime and all
necessary modules.

```mermaid
flowchart TB
  UI(["LuCI session"]) --> RPC["rpcd · fwlive<br/>Read and write ACLs"]
  RPC --> ENTRY["C entry guard<br/>Confirms the rpcd parent"]

  subgraph RUNTIME["Reads with worker guards"]
    POLL["Poll gate<br/>Same-session log grant<br/>and Poll slot"]
    OWNER["ucode Poll owner<br/>Plans window and reply"]
    STAGES["C guard stages<br/>Log read → ucode filter<br/>Private reply spool"]
    PEERS["Peer admission<br/>Shared reader slots"]
    RULES["C reader → ucode Rules<br/>UCI and nftables"]
    PTR["C reader → ucode PTR<br/>Reverse DNS"]
    POLL --> OWNER --> STAGES
    PEERS --> RULES
    PEERS --> PTR
  end

  subgraph APP["App-owned ucode workers"]
    STATUS["Logging Status<br/>UCI and logger state"]
    WAN["Enable / Disable WAN logging<br/>Preflight and logging lock"]
  end

  ENTRY -->|poll| POLL
  ENTRY -->|rules / resolve| PEERS
  ENTRY -->|logging_status| STATUS
  ENTRY -->|WAN writes| WAN
```

The access control list (ACL) specifies which methods a session can call.
The C entry guard makes sure that rpcd is the parent process. The guard then
starts the guarded companion. A Poll request also needs the System Log
grant for the same session.

The Poll owner supervises the source and filter processes. It sets deadlines
and limits the size of the private spools. It sends the reply only after the
filter completes it successfully.

Rules and PTR use C supervisors. Each supervisor sets a deadline and a
reply size limit. The supervisor starts its worker in a private PID
namespace. When the supervisor stops a worker, its child processes also stop.
Logging Status reads local state. WAN changes use zone selection, locking,
and recovery procedures.

If the runtime is absent, the 25.12 app entry point selects the stock
companion. Poll, Rules, and PTR use shell helpers. Logging Status and
ordinary WAN logging changes use the app's ucode workers. The 23.05 and
24.10 packages use the legacy shell entry point. The
[RPC path table](ucode-rpc-validation.md#shipped-routes)
shows the compatibility paths for each method.

## WAN logging and baseline lifecycle

Both 25.12 feed companion scripts start the same WAN worker for Enable and
Disable. Logging Status and this worker use the same zone selection and
logger checks. The transaction reads UCI again to make sure that it has
the same zone identity.

During capture, the worker compares two copies of the base configuration
and operator changes. Each comparison must be byte for byte. The combined
size limit is 256 KiB. For an ordinary staged edit, the worker makes sure
that the effective zone is correct. It then gets the shared logging lock.
If the changes are still pending, the worker reports them before it opens
the private writer or reads the reload intent.

If the pending changes clear while the worker waits, the same zone identity
must still apply. The identity check excludes the log option. Under the lock,
the transaction reads the current mask. Overrides, unsupported layouts, and
incompatible markers can select shell capture before a transaction. A
worker failure ends the operation after a possible write. The package
removal hook handles restoration.

A legacy marker records a value without a zone identity. With this marker,
Enable can report that the bit is already set. Enable refuses a new write.
Explicit Disable can clear bit zero. It keeps the unbound marker and a
conflicting V2 record, if present. The worker compares the marker bytes and
file identity before and after the reload.

With a legacy marker, Disable writes the reload intent without an owned
baseline. If a reload intent already exists with the legacy marker, the
worker selects the compatibility path. The intent cannot identify the
legacy files from the previous operation. Package removal keeps unbound
state for manual recovery.

The browser uses separate ACL write methods for WAN logging. The helper
makes sure that the zone is correct and that no UCI changes are pending.
It uses the logging lock before it changes the log bit. Enable also makes
sure that `nf_log` is ready.

Enable records the previous mask and increases the generation before it
commits the change. It reads back the result. The state becomes Active after
a successful check and firewall reload. If the commit fails, the worker
keeps the marker. If a concurrent change causes a commit mismatch, the
worker reloads the firewall and reports an error. The active log bit can
then differ from the requested value.

Disable clears only the fwlive WAN log bit. After a successful reload, the
worker gets the logging lock again before it removes the marker. The zone
must be readable and the generation must be the same. These conditions
also apply after a concurrent change.

If the reload fails, rollback can restore the previous UCI configuration.
The rollback uses the generation to detect a concurrent change. A failed
reload leaves the active firewall state uncertain and the operation returns
an error. The rollback does not reload or check the active firewall.

Package removal tries to restore and verify the baseline. It keeps the
marker if the lock, pending changes, commit, reload, or final check prevent
restoration.

```mermaid
stateDiagram-v2
  direction TB
  [*] --> Off
  Off --> Enabling: enable
  Enabling --> Off: refused before snapshot
  Enabling --> Active: verified + reload ok
  Enabling --> Recovery: commit failure / race / reload failure
  Active --> Active: lock / pending changes block
  Recovery --> Recovery: lock / pending changes block retry
  Active --> Disabling: disable
  Recovery --> Disabling: retry disable
  Disabling --> Off: reload ok
  Disabling --> Raced: commit mismatch + reload ok
  Disabling --> Recovery: reload failed, runtime unconfirmed
  Disabling --> Recovery: rollback skipped (lock / pending / generation / read)
  Raced --> Recovery: cleanup skipped (lock / generation / read)
  Raced --> [*]: retire marker after lock + read + same generation
  Off --> Restore: package removal (marker present)
  Active --> Restore: package removal
  Recovery --> Restore: package removal
  Restore --> Off: restore verified
  Restore --> Recovery: restore incomplete
```

## Module split

| Module | Location | Responsibility |
|--------|----------|----------------|
| **View shell** | `htdocs/.../view/status/fwlive.js` | Layout, fetch/render handlers, pause/limit, DOM, click-to-filter |
| **Poll coordinator** | `htdocs/.../fwlive/poll-coordinator.js` | Request serialization, epochs, visibility subscription, cadence registration, and terminal disposal |
| **Render policy** | `htdocs/.../fwlive/render-policy.js` | Pure weak-device display-cap and render-cost decisions |
| **Render scheduler** | `htdocs/.../fwlive/render-scheduler.js` | Epoch-safe frame coalescing and render token-bucket state; invokes the view's paint callback |
| **Log parser** | `htdocs/.../fwlive/log.js` | `isFirewallEvent`, `normalizeEntry`, filters, display helpers (classify from `CLASSIFY_SPEC`) |
| **Protocol filter** | `htdocs/.../fwlive/proto.js` | Reads view-created `#fwlive-proto` / `#fwlive-proto-custom`; typed custom wins when non-empty |
| **Table renderer** | `htdocs/.../fwlive/table.js` | Rebuilds thead; paints tbody rows with keyed reuse (does not own scroll or empty-state) |
| **Filter chips** | `htdocs/.../fwlive/chips.js` | Clears and rebuilds include/exclude filter chips plus invert/clear controls |
| **Row buffer** | `htdocs/.../fwlive/buffer.js` | Poll ingest merge/cap: paused grows to `fetchLinesMax`, live caps at `rowLimit`, resume merges |
| **Link builders** | `htdocs/.../fwlive/links.js` | Returns filter, address, rule, and firewall-zone DOM links (no host element) |
| **Logging controls** | `htdocs/.../fwlive/logging.js` | WAN logging toolbar, empty-state/consent panel, and nft manual-test instruction nodes |
| **Hostname cache** | `htdocs/.../fwlive/hostname.js` | LRU hostname Map plus failure-TTL helpers for reverse-DNS display |
| **Row tint** | `htdocs/.../fwlive/tint.js` | Classic/accessible/off palettes and paint-delta fallback for row background tint |
| **View constants** | `htdocs/.../fwlive/constants.js` | Shared limits, poll cadence, column sets, tint options, and `APP_VERSION` |
| **Inline CSS** | `htdocs/.../fwlive/css.js` | **Generated** `styleText` from `fwlive.css` for `E('style')` injection (do not edit) |
| **Test twin / SoT** | `core/fwlive-log.js` | Editable source of truth + CLI; `CLASSIFY_SPEC` drives classify |
| **Shell classifier** | `root/usr/libexec/fwlive-is-firewall-event.sh` | **Generated** from `CLASSIFY_SPEC` via `gen-shell-classifier.js` (committed; SDK does not run Node) |
| **Classifier awk** | `root/usr/libexec/fwlive-is-firewall-event.awk` | **Generated** standalone awk from `CLASSIFY_SPEC`; loaded by `fwlive-is-firewall-event.sh` |
| **Rule map** | `root/usr/libexec/rpcd/fwlive` | `rules`, `poll` (filtered log), `resolve` (reverse DNS), `logging_status`, `enable_wan_logging`, `disable_wan_logging` |
| **Adaptive poll cap** | `root/usr/libexec/fwlive-adaptive-cap.sh` | Layer 1 server-side poll line cap from processing duration (sourced by `rpcd/fwlive`) |
| **WAN logging** | `root/usr/libexec/fwlive-logging.sh` | WAN zone `log=1` helpers (sourced by rpcd) |
| **Shell logging status** | `root/usr/libexec/fwlive-logging-compat.sh` | Loaded only for shell status and self-test in the feed and ordinary export. The native C1 cut omits this module. |
| **Log filter** | `root/usr/libexec/fwlive-log-filter.sh` | Shell `isFirewallEvent` parity before JSON leaves router |
| **Menu / ACL** | `root/usr/share/luci/menu.d`, `rpcd/acl.d` | `admin/status/fwlive`, read `fwlive.*` only (no session `log.read`) + write enable/disable |

### Poll lifecycle ownership

The view creates one poll coordinator. It gives the coordinator the request
function, the poll and visibility interfaces, and the initial interval from
`constants.js`. `startPolling()` registers the timer and the visibility
listener once.

On LuCI 24.10 and later, an idle `poll.add` runs a new entry immediately.
The first request starts in `startPolling()`. The view reads the RPC
preferences before it starts the coordinator. `load()` joins the first
request with `catchUp()`. `addFooter()` restores the filter controls.

`requestPoll()` returns a promise for the requested batch. Requests during
an active batch share one pending batch. That batch reads the current
preferences when it starts. The coordinator ignores requests while the
page is hidden. A pending batch waits for the catch-up when the page becomes
visible. The coordinator keeps the active batch until the request function
finishes, even if the epoch changes.

The coordinator controls all scheduling state. `getState()` returns a copy
of that state. The copy excludes promises, resolvers, and timer callbacks.
The view reads `currentPollEpoch()` before it applies a reply or a queued
frame. The view classifies RTT and calls `setCadence()` to change the timer
registration. Repeated startup and equal intervals have no further effect.

The view sets the `pagehide` listener. If the browser saves the page in the
back/forward cache, the listener keeps the coordinator attached. The browser
suspends the page. The existing visibility listener resumes normal polling
when the page returns.

For other `pagehide` events, the listener calls `disposeView()`. This function
removes the listener and clears the filter timer. It invalidates hostname
requests and disposes the poll coordinator and the render scheduler.

Disposal invalidates the epoch and removes both timer and visibility
registrations. It settles both batches while an existing RPC can finish.
Subsequent replies and callbacks cannot start the coordinator again.

The `viewDisposed` flag prevents the first Poll request after a late startup.
It also prevents later calls to `render()` and `addFooter()` from making
changes. Keep the disposed instance attached to the departing view. This
prevents old epochs from becoming current again.

The render scheduler controls the render queue, its token bucket, and the
count and first row of the previous render. `schedule(force)` combines
requests in one poll epoch. A new request behind an old frame gets a new
frame. A request keeps its force flag when the scheduler adds it to the
queue again. The flag expires when the view renders or discards the
request.

The scheduler uses the render policy in `shouldRender()` to
reserve budget. The view calls `markRendered()` after it renders.

The row buffer calculates `lastBatchNewIdCount`. The view supplies this
count to the scheduler as the budget input. The view fetches and owns the
rows. A change to Limit resets the budget and sets the force flag for the
next frame. The view can then show new rows before hostname lookup ends.

`forceNextRender()` returns a function that cancels only its own reservation.
A completed refresh cannot clear a queued force flag or a newer
reservation.

Disposal cancels queued frames and refuses later render
requests. The view builds the DOM and controls the scroll position and
banner text.

## Design choices

| Choice | Rationale |
|--------|-----------|
| Poll `fwlive.poll` (adaptive 1s / 2s / 5s by client RTT; server adaptive cap may further bound lines) | Wraps `log.read` + server firewall filter; line count in `addresses[0]` |
| ACL omits `log.read` | Session callers use `fwlive.poll` only; the rpcd plugin invokes `ubus -t 5 call log read` as root |
| Client-side normalize/filter | Normalization stays in JS; `isFirewallEvent` retained as safety net |
| Enable / Disable concurrency | `fwlive-logging.sh` uses `acquire_wan_log_lock` to hold an exclusive lock during each configuration change. The operation reads the current state under that lock. BusyBox `flock -n` retries across five 1-second intervals before the helper returns `lock_failed`. Scheduling can add time. The UI uses `loggingBusy` and begins the operation when the user selects the control. |
| rpcd helper execution | The native runtime supervises Poll, Rules, and PTR as shown above. The shell `log.read` call uses the ubus 5-second reply timeout after object lookup. The remote call can continue after that timeout. The shell PTR time budget limits the start of new lookups. Other shell helpers can continue after rpcd ends a request. |
| Parser disagreement | After poll, the client re-applies `isFirewallEvent`; **client wins** (drops lines the shell kept if heuristics disagree) |
| MAC redaction | Client display only (`formatMessageDisplay` strips `MAC=…`, including message `title`); poll JSON may still contain MACs on the wire |
| Output encoding | Renderers must emit untrusted values as text nodes; server map keys are additionally gated by `is_uci_style_name` — [Security model § Invariants](security-model.md#invariants) |
| Log filter injection | `fwlive-log-filter.sh` feeds messages as data through jsonfilter/awk stdin — not a shell-injection surface |
| Log content is untrusted | Every parsed field is attacker-influenced regardless of who wrote the firewall rule — [Security model § Untrusted input inventory](security-model.md#untrusted-input-inventory) |
| Opt-in hostnames | `fwlive.resolve` via BusyBox `nslookup`; checkbox default off; server checks the IPv4/IPv6 shape before lookup |
| `core/` + LuCI mirror | Parser tested without browser or router |
| LuCI gate (not generator) | `gen-luci-wrapper.js` checks full `CLASSIFY_SPEC` equality + preserve markers; shared classify in `log.js` stays hand-maintained (no text-transform codegen). Core has no `@fwlive-codegen:luci-begin/end` markers — only LuCI has a preserve region for presentation helpers. |
| nft/fw4 primary | Rules map is nft-only. Tested on **23.05.5**, **24.10.8**, **25.12.5**; historical 21.02/22.03 lab notes stay in [supported-releases.md](../supported-releases.md) |
| iptables LOG | Log lines tagged `iptables` still classify. There is no `iptables-save` rules-map fallback. |
| OPNsense as reference | Interaction and layout patterns, not PHP/Volt port |
| Keep monorepo + `src-link` | See [Feed layout decision](#feed-layout-decision) |

## Feed layout decision

**Do not** split `openwrt-feed/` into a submodule or feed-only source repo unless external builders demand `src-git` and that friction is real.

| Question | Answer |
|----------|--------|
| Premature? | **Yes.** The package source is in `openwrt-feed/`. Most other files are documentation, tests, and build tools. |
| Helps build/ship? | **No** — Releases + binary feed + `src-link` already cover it |
| Helps OpenWrt/LuCI upstream? | **No** — upstream wants a PR into `luci/applications/`, not a third-party feed repo |
| When to revisit | Many external image builders need `src-git`, or we grow multiple packages needing a stable feed root |

Keep `$(TOPDIR)/feeds/luci/luci.mk` in the Makefile for this feed. In the
upstream copy under `luci/applications/`, use `include ../../luci.mk`.
Refer to [the upstream instructions](upstream-openwrt.md).

Related: [`../github-publish-checklist.md`](../github-publish-checklist.md) (distribution), [`../../feeds.conf.example`](../../feeds.conf.example).

## Normalized event schema

Each log entry becomes a row with fields such as `timestamp`, `action`,
`src`, and `dst`. The [event schema](../openwrt-fwlive-schema.md) gives the
full field list.

## UI parity scope

What we match vs defer vs OPNsense Live View: [`../opnsense-liveview-parity.md`](../opnsense-liveview-parity.md).

Visual target: [`../fwlive-ui-design-target.md`](../fwlive-ui-design-target.md).

## Package layout

See [`../../openwrt-feed/luci-app-fwlive/README.md`](../../openwrt-feed/luci-app-fwlive/README.md).
