# Security model

This document shows which data fwlive can trust. It also gives the security
requirements for the renderer, rpcd object, and release workflow.

For vulnerability reports, use the private procedure in
[SECURITY.md](../../SECURITY.md). The [security review](security-review.md)
records the available evidence for each requirement.

## Threat model in one line

fwlive shows untrusted text in a LuCI administrator session. The session can
call any ubus method. A script that runs on the fwlive page can get root
access to the router.

## Untrusted input inventory

The browser receives all the values in this table. Treat each value as
untrusted data.

| Input | Who controls it | Notes |
|-------|-----------------|-------|
| Firewall log message and every field parsed from it | **Any local process, any UID** | `logd` chmods its socket `0666` (ubox `log/syslog.c`), so any process can write arbitrary syslog lines. A line containing `SRC=`/`DST=` passes the firewall classifier |
| `IN` / `OUT` / `SPT` / `DPT` / `PROTO` / `TCPFLAGS` | Same as above | Captured as `[^\s]+`, so any whitespace-free content survives parsing intact |
| Reverse-DNS hostnames (`fwlive.resolve`) | Remote party owning the PTR record | libc restricts the character set in practice; do not rely on it |
| URL hash filter values | Anyone who can get an admin to open a link | `applyHash()` copies `#src=…` into the filter inputs, which feed the chip renderer |
| UCI values (`log_limit`, rule names, nft log prefixes) | Router admin, or any package writing UCI | Lower privilege distance, still not literals |

An administrator sets the log prefix. Other processes can influence the
remaining text of a log entry. Treat the complete entry as untrusted data.

## Invariants

Each requirement has a test. A failure to meet a requirement is a security
regression.

### 1. Every `E()` string child is wrapped in an array

LuCI `dom.append` uses the type of the child value. It makes text nodes
from array children. It puts a string child in `innerHTML`.

```js
if (Array.isArray(children)) {
    ...node.appendChild(document.createTextNode(`${children[i]}`));   // text
}
...
else if (children !== null && children !== undefined) {
    node.innerHTML = `${children}`;                                   // HTML
}
```

`E('td', attrs, value)` produces HTML. `E('td', attrs, [ value ])` produces
text. Always use the array form for a string child. This rule also applies
to values with restricted formats.

The source is `modules/luci-base/htdocs/luci-static/resources/luci.js` in
[openwrt/luci](https://github.com/openwrt/luci). Refer to `dom.append` and
`dom.create`.

The shipped renderers use the array form. The
[review](https://github.com/lucas-albers-lz4/fwlive/issues/137) found 60 array-form
calls and zero bare-string calls. The [renderer test](https://github.com/lucas-albers-lz4/fwlive/issues/138)
uses a model of LuCI `E()` that records `innerHTML` writes in selected
renderer paths.

The ast-grep rule in `scripts/ast-grep-rules/fwlive-e-children-array.yml`
checks the two-argument and three-argument forms of `E()`. The CI job and
CodeRabbit use this rule. It detects a string literal, template literal,
concatenation, or `_()` call as a string child. Identifier children and
other function calls fall outside this rule.

The general renderer tests use `fakeE`. This substitute returns objects
without rendering HTML. Refer to
[Renderer tests](build-and-test.md#renderer-tests-do-not-render) for the test limits.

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

The app ACL grants only `fwlive.*` methods. To poll, the same session needs
`fwlive.poll` and permission to read the selected log source. The normal
path in OpenWrt 25.12 and in the LuCI cut needs `ubus log.read`. The filter
uses patterns to classify the messages.

The 23.05 and 24.10 feed packages can use stock System Log command
authorization when the raw log grant returns a denial. If the authorization
service is unavailable, Poll ends. The legacy path checks that the same
session has CGI exec permission and permission for the exact command.

On 23.05, the path uses the selection from the view's `stat` check. On
24.10, it checks the stock wrapper for the active source. It also checks
that the package supplies a recognized ubox logread executable. The path
refuses delegated Poll for a custom wrapper or unrecognized executable.
If a check command fails, the caller gets a retryable error.

The legacy path checks package ownership, the ubox release, and the selected
executable. If the same package version is in the firmware's `/rom` tree,
it compares the two executables. If a writable installation has no such
reference, the path trusts the root-managed executable and package records.
The package records show ownership. A check of the executable bytes needs a
reference that is immutable or signed.

If OpenWrt 24.10 uses a log file, the reader gets its path from UCI. It checks the
identity of the regular file again on the open file descriptor. It reads a
limited section at the end of the file and parses only complete records
within the requested limit. A supervised child sets a time limit for opening
and reading the file. If the source changes or the read fails, the worker
discards the sample.

File offsets distinguish identical rows after append and rename-based
rotation. The text source keeps the precision of the recorded timestamps.
A truncation and regrowth that the reader cannot identify can reuse the
same identity.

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

The `uci set` command changes only bit zero of the WAN zone `log` value.
Before a write, the toggle uses `uci changes firewall` to look for staged
changes. If it finds changes, it returns `firewall_changes_pending`.
This prevents the toggle from committing those changes. Refer to
[issue #168](https://github.com/lucas-albers-lz4/fwlive/issues/168).

`uci commit firewall` applies to the full package. Two privileged writers
can still commit each other's staged changes if they operate at the same
time. Refer to the accepted risk in
[issue #191](https://github.com/lucas-albers-lz4/fwlive/issues/191).
Zone selection accepts `@zone[N]` and named sections.

The toggle uses a lock file with mode `0600`. This mode prevents users
without root permission from getting `LOCK_EX`. Refer to
[issue #167](https://github.com/lucas-albers-lz4/fwlive/issues/167).

The hook uses BusyBox `flock -n` for up to five 1-second intervals. If it
cannot get the lock, it returns `lock_failed`. Scheduling can add time.
The helper releases the lock before it reloads the firewall.

If the reload fails, the helper can restore the prior UCI configuration.
Before a rollback, it checks the selected zone identity, the committed
mask, and the fwlive generation. If a check fails, the helper keeps any
recovery marker and reports the error.

fwlive writers increase the root-only generation under the lock. This
lets the rollback detect later fwlive changes, even if the value is the
same again. Direct UCI edits by a privileged process do not increase
this generation.

## Supply-chain surface

CI signs the indexes for the binary feed. The indexes authenticate the
release artifacts in the feed. The build inputs are part of the security
boundary.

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

Use the procedure in `.cursor/skills/security-audit/SKILL.md`. It gives
the upstream evidence and the steps to run the rendering test.
