# Native PTR worker behind a disposable RPC method

This experiment for #1504 and #1500 uses a private OpenWrt 25.12.5 Q35
x86/64 VM with no external network. It restarts rpcd, installs a temporary
local object, binds 127.0.0.2 port 53 and removes the object on exit.
Use the stock firewall and dnsmasq with fwlive already installed. Discard
the VM after the run. Do not use a shared guest or a live router.

The exec plugin accepts an addresses array and shares two nonblocking
file locks across requests. A successful admission replaces the shell
with the [PID namespace reader](../../ucode-rpcd-pidns/README.md). The
reader runs the native ucode resolver as PID 1. It inherits the RPC input
stream and has a seven-second outer deadline and a 16 KiB output limit.
The resolver retains its own 16 KiB input check, token limits and five
second lookup budget. The worker uses the guest's normal resolver unless
the test harness selects the fixed loopback listener. Only the local
fixture can select hot state or the silent listener. No HTTP ACL is added.

## Reproduce

Start at the repository root. The SDK user must be able to write to the
temporary output directory. Set `guest` to the disposable guest SSH alias.

```sh
out=$(mktemp -d)
docker run --rm --network=none --entrypoint /bin/sh \
  -v "$PWD/experiments:/src:ro" -v "$out:/out" \
  ghcr.io/openwrt/sdk:x86-64-25.12.5 /src/ucode-rpcd/guest-resolve/build.sh
cd experiments/ucode-rpcd
cp guest-resolve/fw1504 guest-resolve/worker guest-resolve/run.sh \
  guest-resolve/verify.uc resolve.uc resolve-stdin.uc "$out/"
tar -C "$out" -cf - . | ssh "$guest" \
  'mkdir -m 700 /tmp/fw1504 && cd /tmp/fw1504 && tar xf -'
ssh "$guest" 'cd /tmp/fw1504 && ./run.sh --disposable-qemu'
```

With no resolver module installed the first call must return an empty map
and `no_resolver`. To run the full suite, install `ucode-mod-resolv` from
the matching signed OpenWrt feed and repeat the final command. The test
expects loopback PTR records for both address families. It also checks
that a restarted daemon recovers before the interrupted client times out.

## Observations and limits

The stock guest passed the missing-module case. With module
`2026.07.09~b885dd0f-r5`, both loopback addresses returned
`localhost.lan` and the duplicate IPv4 address appeared once. A direct query
also verified that the module supplies an array with a string first
element. The worker treats unexpected PTR shapes as a failed lookup. The SDK
reader was 14,512 bytes and the installed module was 20,482 bytes before
filesystem compression. The fixture receiver is test-only.

Hot state and oversized tokens generated no queries. Two requests with
six unique addresses each returned five empty names and a truncation flag
in about five seconds. The third request returned busy. After a restart
during a silent query, the original reader and worker disappeared and
a fresh lookup succeeded in about one second. The interrupted client
still waited for its own timeout. A direct reader with a blocked input
stream exited at seven seconds with no output. Both modes verified
temporary object removal and the return of session and fwlive.

A [separate deadline run](../../ucode-rpcd-pidns/native-resolver-deadline.md)
kept the native worker unchanged and shortened the reader budget to three
seconds. An early client timeout left the worker and its slot active until
the reader deadline. Both cases recovered with the same rpcd process.

The input limit applies after rpcd serialization. The hot flag is a fixture,
and the two slots belong to this object only. Production work still needs
the real adaptive state, a shared admission decision, a public failure
contract, supported-kernel checks and a package cost comparison. No
production transport or cancellation guarantee follows from this test.
