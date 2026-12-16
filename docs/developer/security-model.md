# Security model

What fwlive trusts, what it must never trust, and the invariants that keep the
two apart. Read this before changing renderers, the rpcd plugin, or the release
pipeline.

Reporting a vulnerability: [`SECURITY.md`](../../SECURITY.md) — private
disclosure, never a public issue.

Whether a control below is actually *proven*, and what is currently open against
it: [security-review.md](security-review.md). This document says what must be
true; that one says what has been checked and how hard.

## Threat model in one line

fwlive renders attacker-influenced text inside a **root-equivalent** browser
session. A LuCI admin session can invoke arbitrary ubus methods, so script
execution on the fwlive page is equivalent to root on the router.

## Untrusted input inventory

Every value below reaches the browser. None of it is trustworthy.

| Input | Who controls it | Notes |
|-------|-----------------|-------|
| Firewall log message and every field parsed from it | **Any local process, any UID** | `logd` chmods its socket `0666` (ubox `log/syslog.c`), so any process can write arbitrary syslog lines. A line containing `SRC=`/`DST=` passes the firewall classifier |
| `IN` / `OUT` / `SPT` / `DPT` / `PROTO` / `TCPFLAGS` | Same as above | Captured as `[^\s]+`, so any whitespace-free content survives parsing intact |
| Reverse-DNS hostnames (`fwlive.resolve`) | Remote party owning the PTR record | libc restricts the character set in practice; do not rely on it |
| URL hash filter values | Anyone who can get an admin to open a link | `applyHash()` copies `#src=…` into the filter inputs, which feed the chip renderer |
| UCI values (`log_limit`, rule names, nft log prefixes) | Router admin, or any package writing UCI | Lower privilege distance, still not literals |

The log **prefix** is admin-configured, but the rest of a log line is not — do
not treat "the admin wrote the rule" as making a log line trustworthy.

## Invariants

Each one is testable. Breaking one is a security regression, not a style nit.

### 1. Every `E()` string child is wrapped in an array

Upstream LuCI `dom.append` branches on child type — array children become text
nodes, bare string children are assigned to `innerHTML`:

```js
if (Array.isArray(children)) {
    ...node.appendChild(document.createTextNode(`${children[i]}`));   // text
}
...
else if (children !== null && children !== undefined) {
    node.innerHTML = `${children}`;                                   // HTML
}
```

So `E('td', attrs, value)` renders HTML and `E('td', attrs, [ value ])` renders
text. **Always use the array form**, including for values that look constrained
today — the uniform rule survives future parser changes, per-field reasoning
does not.

Source: `modules/luci-base/htdocs/luci-static/resources/luci.js` in
[openwrt/luci](https://github.com/openwrt/luci) (`dom.append` / `dom.create`).

The shipped renderers are in full compliance. Every `E()` string child is
the array form. The sweep found 60 array-form calls and no bare-string
sinks. The rendering regression harness
([#138](https://github.com/lucas-albers-lz4/fwlive/issues/138), merged as
`tests/` coverage) keeps it that way. The compliance sweep landed with
[#137](https://github.com/lucas-albers-lz4/fwlive/issues/137).

Statically gated for provable string shapes by
`scripts/ast-grep-rules/fwlive-e-children-array.yml`: a string literal,
template literal, concatenation, or `_()` call as an `E()` child (2-arg or
3-arg) fails `./scripts/fwlive-ast-grep.sh` in CI and is reported on the PR by
CodeRabbit, which reads the same rule directory. Identifier, call, and other
dynamic children are not decidable from AST patterns and stay with the
rendering regression harness above.

### 2. Log data is never interpolated into a shell command string

The shell classifier passes log messages through `jsonfilter` and AWK
stdin. The 25.12 native filter reads a bounded JSON spool. Workers treat
message contents as data.

### 3. Addresses are validated before lookup

The shell path validates addresses before invoking `nslookup`. The 25.12
native resolver validates the request and derives reverse DNS names from
parsed addresses before calling the resolver module.

### 4. Caller-supplied numbers are validated and clamped

The shell `poll_lines_from_input` and native `poll-window.uc` normalize the
requested window and enforce the line cap. The native owner and guard
check their inputs before collecting logs. The legacy file worker also
validates the limit before reading.

### 5. JSON string values are escaped before serialization

The shell uses `json_escape` or its JSON tooling. Ucode workers use the
ucode JSON encoder for dynamic JSON string values.

### 6. The fwlive ACL never grants `ubus log.read`

The app ACL grants `fwlive.*` only. Before polling, rpcd requires the same
authenticated session to have `fwlive.poll` and a separate authorization for
the log source. The normal path, including OpenWrt 25.12 and the LuCI cut,
requires `ubus log.read`. The filter classifies messages heuristically.

Only the fwlive 23.05 and 24.10 feed artifacts add stock System Log command
authorization after a confirmed denial of the raw log grant. An unavailable
authorization service ends the poll. The legacy path checks the same session's
CGI exec and exact command permissions. The 23.05 check includes the view's
stat-based selection. The 24.10 check binds the approved stock wrapper to the
active source and recognizes the packaged ubox logread provider. A custom
wrapper or unrecognized provider leaves delegated polling denied. Failed
verification commands cause a retryable error. The legacy check verifies
package ownership, the known ubox release, and the selected executable.
Where the same package version is present in the firmware's immutable
`/rom` tree, it also compares the two executables. On a writable installation
without that reference, the system executable and package records are trusted
as root-managed inputs. The package records establish ownership. Verifying
the executable bytes requires an immutable or signed reference.

For a configured 24.10 log file, the reader uses UCI and verifies the selected
regular file's identity again on the opened descriptor. It reads a bounded
suffix and parses only the requested complete records. A supervised child
bounds an open or read that stalls. Source changes and read failures discard
the sample. File offsets distinguish identical rows during append and
rename-based rotation. The text source has the precision of the recorded
timestamps, and indistinguishable in-place truncation and regrowth can reuse
an identity.

### 7. Read and write methods stay in separate ACL scopes

`rules` / `poll` / `resolve` / `logging_status` are read. Only
`enable_wan_logging` / `disable_wan_logging` are write.

## Privileged surface

The rpcd plugin runs as **root**. Its entire input surface is:

| Method | Input | Scope |
|--------|-------|-------|
| `rules` | none | read |
| `poll` | line count in `addresses[0]` | read |
| `resolve` | address array; at most `RESOLVE_MAX` lookup starts | read |
| `logging_status` | none | read |
| `enable_wan_logging` / `disable_wan_logging` | none | write |

`__selftest`, `__poll_clamp`, `__tmp_dir_ok`, `__resolve_one`, and
`__parse_nslookup` are CLI-only and must never become ubus methods.

`rules` dumps nftables only. If `nft` is missing or the dump fails, the
reply is `backend: "unknown"` with `error: "no_backend"`. There is no
`iptables-save` fallback.

The `uci set` touches only bit 0 of the WAN zone `log` value. After a failed
firewall reload, the helper rolls UCI back only when it can revalidate the
selected zone identity, committed mask, and fwlive generation; otherwise it
preserves any existing recovery marker and reports the failure. Before writing
UCI, the toggle refuses when `uci changes firewall` is non-empty
(`firewall_changes_pending`) so a package-wide commit cannot publish unrelated
staged deltas
([#168](https://github.com/lucas-albers-lz4/fwlive/issues/168)).
`uci commit firewall` remains package-wide. Two privileged writers can still
publish each other's already-staged changes in a race ([#191](https://github.com/lucas-albers-lz4/fwlive/issues/191)
residual — accepted). Zone lookup accepts both anonymous `@zone[N]` and named
sections.

Serialization of the toggle uses a lock file created/tightened to `0600` so
unprivileged UIDs cannot take `LOCK_EX` ([#167](https://github.com/lucas-albers-lz4/fwlive/issues/167)).
BusyBox still has no `flock -w`; the helper polls with `flock -n` across five
one-second intervals, then returns `lock_failed` (plus scheduling overhead).
Firewall reload stays outside the lock. Reload-failure rollback also checks a
root-only volatile generation advanced by fwlive writers under the lock, so a
later off→on toggle cannot be mistaken for an unchanged value. This revision
marker coordinates fwlive writers; direct privileged UCI edits do not advance it.

## Supply-chain surface

Release artifacts are signed and served from a binary feed, so build inputs are
part of the security boundary.

| Surface | Control |
|---------|---------|
| Feed signing keys | CI secrets, written under `umask 077` then `chmod 600` **after** normalize/decode; only public keys are staged for publish. Host-asserted by `tests/feed-keys-mode.test.sh` |
| Package contents | `verify-reproducible-build.sh` — determinism of our inputs within a run |
| OpenWrt feeds | Pinned in `scripts/feeds.lock/` |
| SDK base images | Digest-pinned at first **secret-touching** pull (`sdk_matrix_pull_and_pin` before the usign container); later staging prefers the pin cache. Per-cell digests recorded in the release manifest |
| GitHub Actions | SHA-pinned, including the step receiving `FEED_DEPLOY_KEY` |
| Fetched build helpers and lab images | sha256-verified or commit-pinned before execution; `/tmp` trust removed (fresh `mktemp` per invocation). `usign` is commit-pinned via `USIGN_PIN_SHA` ([#166](https://github.com/lucas-albers-lz4/fwlive/issues/166)); `get-sdk.sh` verifies upstream `sha256sums` |

Never stage a secret key into `feed-staging/` — `feed_publish_copy_keys` copies
public keys only, and all four key filenames plus `*.tmp` are gitignored.

Signing-secret mode (previously #165) and usign pinning (#166) are in force:

`feed_publish_ensure_usign` previously cloned unpinned `master` ([#166](https://github.com/lucas-albers-lz4/fwlive/issues/166)); it now fetches `USIGN_PIN_SHA`.

Signing-secret mode (previously #165) is restored: normalize/decode use
`mktemp` under `umask 077`, and `chmod 600` runs again after those rewrites.
## Running an audit

Repeatable procedure, verified upstream facts, and the rendering-harness recipe:
`.cursor/skills/security-audit/SKILL.md`. Start there rather than re-deriving
the trust boundaries.
