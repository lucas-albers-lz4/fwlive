# Reproduce the worker lifetime tests

Use a fresh disposable Q35 x86/64 VM on the [25.12.5 image used for the
experiment](../ucode-lifetime.md). The harness restarts rpcd several times.
It installs a temporary local ubus object, takes two admission locks, briefly locks the real firewall config for the
rules tests and binds a
silent UDP listener to 127.0.0.2 port 53. Use an isolated guest with no
other users. Do not run it on a router serving traffic.

## Build with the OpenWrt SDK

Start at the repository root on Linux. The example assumes the SDK container
can write to the temporary directory (UID 1000 on the test host).

```sh
cd experiments/ucode-rpcd-pidns
out=$(mktemp -d)
docker run --rm --network=none --entrypoint /bin/sh \
  -v "$PWD:/src:ro" -v "$out:/out" \
  ghcr.io/openwrt/sdk:x86-64-25.12.5 /src/guest/build.sh
cp guest/*.uc guest/fw1500 guest/check.sh guest/run.sh guest/measure.sh "$out/"
cp ../ucode-rpcd/rules.uc "$out/"
chmod 755 "$out/rules.uc"
```

Each method uses a separate build of the same reader with fixed paths and
a 3.5 s deadline for the short probes. The rules method runs the existing
ucode rules worker with a 64 KiB reply cap and a five-second deadline.
The long probe allows 45 s to test the stock rpcd timeout. The `limit` fixture runs only as a direct child of the test shell.
It has no corresponding RPC method.

## Run on the guest

Set `guest` to the SSH alias of the disposable VM with root access. Use
the stock firewall and rpcd settings. The JSON ruleset must exceed 4,096
bytes to fill the stalled pipe. Run on a new guest so the harness directory
does not already exist.

```sh
tar -C "$out" -cf - . | ssh "$guest" \
  'mkdir -m 700 /tmp/fw1500 && cd /tmp/fw1500 && tar xf -'
ssh "$guest" 'cd /tmp/fw1500 && ./measure.sh'
timeout 110 ssh "$guest" 'cd /tmp/fw1500 && ./run.sh --disposable-qemu'
```

The measurement script checks the 4 MiB cap and runs five batches of 100
calls for each path. It measures the byte-count probe and the actual rules worker
separately. The lifecycle script reports time in centiseconds from
the start of each case. It checks two concurrent stalled workers, rejection
of a third call, restart cleanup, early client timeout and the rpcd deadline.
It expects the current client-timeout behavior so a future change to prompt
cancellation will require updating that assertion.

The stock firewall must contain named rules and targets. The harness
compares the raw direct and supervised replies, then parses the ubus
reply and compares the full object in its original key order. Keep the
firewall stable during the run.

The first two lifecycle cases hold an exclusive flock on a read-only
descriptor for /etc/config/firewall. They check the unmodified rules worker
waiting on its UCI child, then check that the original tree disappears
while a separate lock attempt still fails. The harness explicitly unlocks
before comparing a fresh rules call with the direct baseline. This requires
a disposable, idle guest with no other configuration users.

Look for rules parity, six lifecycle PASS lines and the cleanup confirmation. The exit trap stops
the receiver, removes its plugin link and checks that the system and session
objects return without the probe. Discard the VM after testing, including
after an interrupted run.
