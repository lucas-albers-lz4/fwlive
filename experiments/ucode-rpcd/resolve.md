# Resolve worker prototype

`resolve.uc` accepts the declared fwlive `resolve` request object. The caller
supplies resolver availability, the adaptive hot state, and a callback for
each eligible address. The callback receives the original request token and
returns captured resolver stdout on success or null on failure. The worker
preserves that token as the reply key and coalesces repeated spellings before
admitting work. It uses a monotonic clock by default and accepts a
centisecond clock callback for tests.

The lookup limit is 32 unique tokens and the admission window is five seconds.
The worker validates the whole array before lookup admission and preserves the
original address spelling as a JSON key. The installed transport needs
independent bounds on input bytes, address count, token length and total
reply bytes, including zero-padded addresses.
A lookup already underway can finish after the window. PTR values over 253
bytes are returned as empty strings. The worker uses the declared array
signature for `addresses`. A numeric-key object submitted to the shell
executable directly sits outside that RPC signature.

The prototype has no native resolver transport or rpcd registration. A
transport must canonicalize the accepted decimal IPv4 octets as needed,
including those in IPv6 tails, or use a reverse-only resolver API that accepts
the parsed numeric address. Raw callback tokens can contain leading zeroes
because those are accepted by the shell baseline. The transport also owns
bounded output capture, process deadlines, descendant cleanup, and reading
adaptive state. The worker rejects callback output over 64 KiB or containing
a NUL before parsing it. The worker makes no queries or state changes itself.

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
the worker function and shell executable; device DNS and installed rpcd
transport need separate checks.
