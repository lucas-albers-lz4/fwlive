# Architecture

The LuCI view runs as client-side JavaScript. On the router, a single
`fwlive` rpcd object serves reads and WAN logging changes.

## Data path

This diagram shows the shell Poll route. See the
[native routes](#openwrt-2512-rpc-implementations) for the 25.12 feed with
the matching runtime.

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

**Fixed constraint:** we read what logd already captured. We do not tap netfilter directly.

**Build-time classifier:** `core/fwlive-log.js` owns `CLASSIFY_SPEC`; `./scripts/gen-all.sh`
generates the shipped shell/awk classifier, while `gen-luci-wrapper.js` gates the LuCI
mirror. At runtime, rpcd calls the shipped filter/classifier; it does not run the generator.

## Poll request and adaptive Auto

The two Auto loops use separate measurements. Browser round-trip time chooses
the next poll interval, while router processing time chooses the next line cap.
This sequence shows the shell implementation.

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
  Note over UI: Measure RTT then reclassify and normalize.<br/>Apply user filters buffer and render.
  Note over UI: 3 consecutive samples in one band set cadence:<br/>under 300 ms → 1 s, 300–1500 ms → 2 s,<br/>over 1500 ms or error → 5 s.
  Note over CAP: Server processing time selects the next line cap.<br/>It is independent of browser RTT. A change takes effect on the next poll.
```

## OpenWrt 25.12 RPC implementations

The 25.12 feed provides an architecture-independent app. The runtime's
`install-if` selects it on `x86_64` and `aarch64_generic` when the matching
app version is installed and the runtime build is available in the feed.
The runtime requires `ucode-mod-resolv` for PTR. The diagram shows the native
routes with the matching runtime and method capabilities.

```mermaid
flowchart TB
  UI(["LuCI session"]) --> RPC["rpcd · fwlive<br/>Read and write ACLs"]
  RPC --> ENTRY["C entry guard<br/>Checks rpcd parent"]

  subgraph RUNTIME["Reads with worker guards"]
    POLL["Poll gate<br/>Same-session log grant<br/>and Poll slot"]
    OWNER["Ucode Poll owner<br/>Plans window and reply"]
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
    WAN["Enable / Disable WAN<br/>Preflight and logging lock"]
  end

  ENTRY -->|poll| POLL
  ENTRY -->|rules / resolve| PEERS
  ENTRY -->|logging_status| STATUS
  ENTRY -->|WAN writes| WAN
```

The ACL controls who can call a method. The C entry guard checks the rpcd
parent and starts the guarded companion. Poll also checks that the same
session has the System Log grant. The source and filter processes are tied
to the Poll owner, which sets deadlines, uses bounded spools, and publishes
only a complete reply.
Rules and PTR use C supervisors with deadlines and reply-size limits.
Each reader starts its worker in a private PID namespace so cancellation
also ends its descendants. Logging Status reads local state. WAN changes
use transaction controls for zone selection, locking and failure recovery.

With just the 25.12 app installed, rpcd selects the stock companion. Poll,
Rules and PTR use shell helpers. Logging Status and ordinary WAN logging
changes still use the app's ucode workers. The 23.05 and 24.10 packages use
the legacy shell entry point. See the [per-method dispatch and
fallbacks](ucode-rpc-validation.md#shipped-routes).

The [private upstream candidate](upstream-openwrt.md#private-native-package-experiment)
uses a required dependency chain. `luci-app-fwlive` requires
`fwlive-poll-runtime`, which requires `ucode-mod-resolv` for PTR. The
proposed upstream package layout still needs maintainer agreement.

## WAN logging and baseline lifecycle

On the 25.12 feed, both Poll companion scripts start the same WAN worker for
Enable and Disable. It shares zone selection and logger checks with logging
status and validates the binding against the transaction's independent UCI
read. The base configuration and operator delta must each match byte for byte
during capture, with a combined limit of 256 KiB. For an ordinary staged
edit the worker checks the effective zone and then takes the shared lock.
If staging remains, it reports pending changes before opening the private
writer or reading reload intent. If staging cleared while waiting, the same
non-log identity must still win selection. The transaction then reads the
latest mask under that lock. Overrides, unsupported layouts and incompatible
markers can defer to shell capture before dispatch. A failed worker never
triggers a second write. Removal still uses the package's restore hook.

A legacy marker records a value without a zone identity. With that marker,
Enable can acknowledge an already-set bit but must refuse a new write.
Explicit Disable can clear bit zero and retains both the unbound marker and
any conflicting V2 record. The worker compares marker bytes and file identity
in memory across reload. It writes the existing Disable intent with no owned
baseline. A pre-existing reload intent cannot establish which legacy files
it observed, so that combination uses the compatibility path. Uninstall
leaves unbound state for manual recovery.

The browser uses separate ACL write methods for WAN logging. rpcd's helper checks the
zone, `nf_log` readiness on enable, the lock, and pending UCI changes before changing
the owned log bit. Enable snapshots the prior mask and advances a generation before
commit and read-back. It reaches Active only after verification and a successful
firewall reload. Failed commits retain the marker. A raced commit still triggers a
reload but reports an error; the reloaded log bit may differ from the requested
value. After a raced disable, the marker is retired only if the logging lock can be
reacquired, the zone is readable, and the generation is unchanged. Disable removes
only fwlive's WAN log bit and normally retires the marker after a successful reload
under those same checks. On reload failure, a generation-guarded rollback attempts
to restore prior UCI config; the firewall is not reloaded or verified afterward, so
runtime state remains unconfirmed and the operation reports an error. Package
removal attempts a verified restore and keeps the marker if pending changes, a lock,
commit, reload, or verification blocks it.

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
| **Log brain** | `htdocs/.../fwlive/log.js` | `isFirewallEvent`, `normalizeEntry`, filters, display helpers (classify from `CLASSIFY_SPEC`) |
| **Protocol filter** | `htdocs/.../fwlive/proto.js` | Reads view-created `#fwlive-proto` / `#fwlive-proto-custom`; typed custom wins when non-empty |
| **Table renderer** | `htdocs/.../fwlive/table.js` | Rebuilds thead; paints tbody rows with keyed reuse (does not own scroll or empty-state) |
| **Filter chips** | `htdocs/.../fwlive/chips.js` | Clears and rebuilds include/exclude filter chips plus invert/clear controls |
| **Row buffer** | `htdocs/.../fwlive/buffer.js` | Poll ingest merge/cap: paused grows to `fetchLinesMax`, live caps at `rowLimit`, resume merges |
| **Link builders** | `htdocs/.../fwlive/links.js` | Returns filter, address, rule, and firewall-zone DOM links (no host element) |
| **Logging chrome** | `htdocs/.../fwlive/logging.js` | WAN logging toolbar, empty-state/consent panel, and nft manual-test instruction nodes |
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
| **Log filter** | `root/usr/libexec/fwlive-log-filter.sh` | Shell `isFirewallEvent` parity before JSON leaves router |
| **Menu / ACL** | `root/usr/share/luci/menu.d`, `rpcd/acl.d` | `admin/status/fwlive`, read `fwlive.*` only (no session `log.read`) + write enable/disable |

### Poll lifecycle ownership

The view creates one coordinator with a request runner, poll and visibility
adapters, a visibility reader, and the initial cadence from `constants.js`.
`startPolling()` subscribes to visibility and registers the timer once. On LuCI
24.10+, an idle `poll.add` runs the new entry synchronously, so the first
request starts inside `startPolling()`. The view resolves RPC preferences before
starting the coordinator; `load()` joins that request via `catchUp()` instead of
issuing a duplicate fetch. Filter widgets still restore in `addFooter`.

`requestPoll()` returns a promise for the requested batch. Calls during an
active batch share one pending batch, which reads current preferences when it
starts. Hidden calls are no-ops; a pending batch survives hidden completion
until the visible catch-up. The active batch remains owned until the runner
settles, even when its epoch has become stale.

The coordinator owns all mutable scheduling state. `getState()` returns a
snapshot without exposing promises, resolvers, or timer callbacks. The view
reads the epoch through `currentPollEpoch()` before applying replies or queued
frames. RTT classification stays with the view's transport health handling;
it requests cadence changes through `setCadence()`, which only updates timer
registration. Repeated startup and unchanged cadence are idempotent.

The view owns the `pagehide` listener. A persisted `pagehide` enters the
browser back/forward cache, so the listener leaves the coordinator attached;
the browser suspends the page and the existing visibility subscription resumes
normal polling when the page returns. A non-persisted `pagehide` calls
`disposeView()` to remove the listener, clear its filter timer, invalidate
hostname work, and dispose the poll coordinator and render scheduler.

Disposal is terminal: it invalidates the epoch, removes polling and visibility
subscriptions, and settles both batches without aborting the RPC. Late replies
and callbacks cannot revive it. The terminal `viewDisposed` flag also makes
late startup completion skip its first poll and makes post-disposal `render()`
and `addFooter()` no-ops. Keep the disposed instance attached to the departing
view so old epochs cannot become current again.

The render scheduler owns queued frame intent, its token bucket, and the last
painted row count/head identity. `schedule(force)` coalesces requests within a
poll epoch; a newer request behind a stale frame gets a fresh frame. Coalesced
force survives requeue so display changes such as resolved names still paint; it
expires when the request paints or is discarded. `shouldRender()` reserves
budget using the pure render-cost policy, and the view calls `markRendered()`
only after painting.

The buffer application produces `lastBatchNewIdCount`; the view passes it to
the scheduler as the budget input. The scheduler neither fetches nor owns rows.
Limit changes reset the budget and reserve force for the next scheduled paint,
so new rows need not wait for hostname resolution. `forceNextRender()` returns
a cancellation function for that reservation alone; refresh completion cannot
clear force already queued or a newer reservation. Disposal cancels queued work
and rejects later paints. DOM construction, scroll position, and banner text stay in the view.

## Design choices

| Choice | Rationale |
|--------|-----------|
| Poll `fwlive.poll` (adaptive 1s / 2s / 5s by client RTT; server adaptive cap may further bound lines) | Wraps `log.read` + server firewall filter; line count in `addresses[0]` |
| ACL omits `log.read` | Session callers use `fwlive.poll` only; the rpcd plugin invokes `ubus -t 5 call log read` as root |
| Client-side normalize/filter | Normalization stays in JS; `isFirewallEvent` retained as safety net |
| Enable/disable concurrency | No confirm dialog; `fwlive-logging.sh` holds an exclusive flock via `acquire_wan_log_lock` across read→compute→commit; BusyBox `flock -n` retries across five one-second intervals, then returns `lock_failed` (plus scheduling overhead); UI uses `loggingBusy`. Each toggle re-reads state under the lock, so concurrent toggles do not become last-writer-wins |
| rpcd helper execution | Read helpers run directly without GNU `timeout`; the `log.read` invocation uses ubus's native five-second reply timeout after object lookup, without cancelling a remote method already running. Existing size/count caps remain, and the resolver elapsed budget only stops starting more lookups. Other helpers have no fwlive deadline and can outlive the plugin process after rpcd times out the request, an accepted maintenance tradeoff to revisit if users report reliability problems |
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
| Premature? | **Yes** — ship surface is 31 tracked files under `openwrt-feed/luci-app-fwlive`; monorepo bulk is docs/tests/tooling |
| Helps build/ship? | **No** — Releases + binary feed + `src-link` already cover it |
| Helps OpenWrt/LuCI upstream? | **No** — upstream wants a PR into `luci/applications/`, not a third-party feed repo |
| When to revisit | Many external image builders need `src-git`, or we grow multiple packages needing a stable feed root |

When cutting an upstream PR, keep the monorepo feed Makefile include as `$(TOPDIR)/feeds/luci/luci.mk`; rewrite to `include ../../luci.mk` only in the copied tree under `luci/applications/`. See [upstream-openwrt.md](upstream-openwrt.md).

Related: [`../github-publish-checklist.md`](../github-publish-checklist.md) (distribution), [`../../feeds.conf.example`](../../feeds.conf.example).

## Normalized event schema

Each log line becomes a row with stable fields (`timestamp`, `action`, `src`, `dst`, `interface_in`, `rule_hint`, …). Full spec: [`../openwrt-fwlive-schema.md`](../openwrt-fwlive-schema.md).

## UI parity scope

What we match vs defer vs OPNsense Live View: [`../opnsense-liveview-parity.md`](../opnsense-liveview-parity.md).

Visual target: [`../fwlive-ui-design-target.md`](../fwlive-ui-design-target.md).

## Package layout

See [`../../openwrt-feed/luci-app-fwlive/README.md`](../../openwrt-feed/luci-app-fwlive/README.md).
