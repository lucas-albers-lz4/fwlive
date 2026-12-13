# Resolve worker prototype

`resolve.uc` accepts the declared fwlive `resolve` request object. The caller
supplies resolver availability, the adaptive hot state, and a callback for
each eligible address. The callback receives the original request token and
returns captured resolver stdout on success or null on failure. The worker
preserves that token as the reply key and coalesces repeated spellings before
admitting work. It uses a monotonic clock by default and accepts a
centisecond clock callback for tests.

## Lab transport and limits

Run `ucode experiments/ucode-rpcd/resolve-stdin.uc` with one JSON request
terminated by EOF. The optional `--hot` switch supplies the lab load state.
The CLI has no registration of its own. The [guest experiment](guest-resolve/README.md) runs it behind a temporary local method. The input reader requests at most 16 KiB plus
one overflow byte. The worker rejects arrays over 128 entries or string
tokens over 128 bytes before starting any lookup, including duplicates.
These are proposed lab limits. Missing resolver and hot state keep precedence
over invalid input. A non-array addresses field still yields an empty map.

The worker admits at most 32 unique address spellings in five seconds. It
gives each query the smaller of one second and the remaining admission
window, in milliseconds at centisecond resolution. Output reserves space for
the truncation flag and newline within 16 KiB of serialized JSON, including
escaping. An overflowing entry is omitted. PTR values over 253 bytes, failed
lookups and callback outputs over 64 KiB or containing NUL yield empty names.

The optional `ucode-mod-resolv` module queries only PTR owners, with one
attempt and no child process. Decimal IPv4 tails are normalized before
numeric conversion. IPv4-mapped IPv6 uses the IPv4 reverse owner. The reply
keeps the original token. Missing module returns `no_resolver`. The callback
fixtures still use nslookup text for shell comparisons.

On a disposable OpenWrt 25.12.5 x86/64 guest the stock image lacked the
module and returned `no_resolver`. With the signed feed's
`2026.07.09~b885dd0f-r5` module, local dnsmasq returned `localhost.lan` for
127.0.0.1, padded and mapped spellings and ::1. Requests at 16,384 bytes,
128 entries and a 128-byte padded address passed. Each limit plus one
returned `invalid_input`. A silent UDP listener on 127.0.0.2 port 53 counted
zero queries for hot state and five for six distinct addresses in 5.01 s
of guest uptime. The latter returned five empty names and `truncated`.

These timings characterize the standalone CLI. The separate guest fixture
checks blocked input and rpcd restart under supervision. Installed adaptive
state, dependency cost and production package tests remain open. The lab CLI waits for EOF on short requests.

Run the paired worker and shell checks on Linux with Node.js, BusyBox, and the
matched host jshn binary and shell library for 25.12. The repository helper
`scripts/install-host-jshn.sh --release 25.12` installs that pair under
`~/.cache/fwlive-jshn/25.12` by default. Set `FWLIVE_JSHN_PREFIX` if the
pair lives elsewhere.

```sh
node tests/fwlive-ucode-resolve.test.js /path/to/ucode -L '/path/to/modules/*.so'
```

With a system ucode and its `fs` module installed, omit the interpreter
arguments. The tests compare the replies and ordered lookup tokens under
the same nslookup fixture output and deterministic clock. They exercise
the worker function and shell executable; installed rpcd transport needs separate checks.
