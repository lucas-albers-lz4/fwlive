# PID namespace nft reader experiment

This lab reader accepts no arguments and runs only `/usr/sbin/nft list
ruleset`. It makes the command PID 1 in a new PID namespace. Killing that
process also kills children in the namespace, including a child that started
a separate session. The supervisor arms a parent death signal and checks the
parent again. The namespace init arms its own death signal and checks a
private pipe for supervisor loss before exec.

The supervisor drops command stderr, buffers at most 4 MiB of stdout, and
applies one five-second deadline through both capture and publication. A
failure before publication emits no reply. If the output pipe stalls during
publication, it can receive a prefix and the supervisor returns nonzero.
The caller must discard output on failure and needs its own admission limit.
The Linux kill and wait operations still depend on the kernel making progress.

## Run the host lifecycle tests

The host needs a C compiler and access to nested PID namespaces. Keep the
shell as PID 1 of the outer test namespace. The reader deliberately refuses
a request whose immediate parent is already PID 1.

```sh
unshare --map-root-user --pid --fork --mount-proc sh -c \
  'python3 experiments/ucode-rpcd-pidns/test-read-nft.py & wait "$!"'
```

The tests cover fixed argv, child failure, oversized output, a stalled output
reader, expiration, owner death, and SIGKILL of the supervisor. They observe
the namespace's leader and a child that called setsid, then check that the
namespace has no remaining processes after cleanup. The test compiles a
separate fixture build with reduced limits and an owned executable path.

## OpenWrt 25.12.5 observation

A host-built static x86/64 lab binary successfully created its namespace on
the existing disposable 25.12.5 x86/64 guest without installing any packages.
The bytes from the real nft dump matched the stock command. The binary size
includes its host libc and is not a router package estimate.

For restart tests, a temporary executable rpcd plugin ran a separate fixture
build with two parked processes, including one in a different session.
Restarting rpcd removed the whole namespace within the one-second check
when the reader was its direct child. With a live ucode intermediary, both
fixture processes remained at that check and were gone by the reader's own
deadline. The lab plugin and processes were removed and the shipped
`fwlive` object verified afterward.

This establishes the observable lifetime of both fixture layouts on that
guest. An actual stalled nft dump, proof of explicit cancellation through a
ucode intermediary, supported kernel configurations, and installed size and
resource use are still needed before advancing this approach.
