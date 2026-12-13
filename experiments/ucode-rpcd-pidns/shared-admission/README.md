# Shared admission for the disposable rules and resolver workers

The earlier [rules probe](../ucode-lifetime.md) and [resolve probe](../native-resolver-deadline.md)
each had two object-local slot files. Running both objects independently
could admit four requests. The temporary `fw1500shared` object exposes the
same two worker paths and acquires either of the same two file locks for
both methods. The third call gets `{"busy":true}` through local ubus. Lock
acquisition is nonblocking and the open descriptor survives exec into
the reader. A caller exit leaves that descriptor and the worker tree
alive until their own deadline or completion.

Method selection chooses one of two fixed reader paths before opening
either file. The rule reader keeps its five-second deadline and 64 KiB
cap. To exercise outer expiry during live DNS, the resolve reader uses
the [three-second lab deadline](../native-resolver-deadline.md) and the
existing 16 KiB cap. The unchanged resolver retains a five-second DNS
budget. A slot file open failure aborts the dispatch. If neither
nonblocking lock succeeds the probe returns busy, including on lock
errors that BusyBox reports the same way as contention. The files stay
on the same inodes for the lifetime of the object. A root-owned private
guest directory contains them and remains in place until all checks
finish. No shipped RPC method, ACL, dependency or package path changes.

## Run the checks

Run `python3 experiments/ucode-rpcd-pidns/shared-admission/test-admission.py`
on a Linux host with `flock`. It uses inert readers to check the method
signatures, shared contention, slot reuse while one reader lives,
complete recovery and a denied slot open.

Use an isolated, disposable 25.12.5 x86/64 Q35 guest for the installed
check. It temporarily locks the real firewall config for reading,
restarts rpcd and sends PTR requests only to stock dnsmasq and a fixed
silent loopback receiver. Start with a fresh guest and install the
optional resolver from the [verified offline feed](../native-resolver-deadline.md#reproduce-in-a-disposable-guest).

```bash
out=$(mktemp -d)
docker run --rm --network=none --entrypoint /bin/sh \
  -v "$PWD/experiments:/src:ro" -v "$out:/out" \
  ghcr.io/openwrt/sdk:x86-64-25.12.5 /src/ucode-rpcd-pidns/shared-admission/build.sh
cd experiments
cp ucode-rpcd-pidns/shared-admission/{fw1500shared,run.sh} \
  ucode-rpcd-pidns/guest/rules-check.uc \
  ucode-rpcd/guest-resolve/{worker,verify.uc} \
  ucode-rpcd/{rules.uc,resolve.uc,resolve-stdin.uc} "$out/"
chmod 755 "$out/rules.uc"
tar -C "$out" -cf - . | ssh "$guest" \
  'mkdir -m 700 /tmp/fw1504 && cd /tmp/fw1504 && tar xf - &&
    chown -R root:root . && chmod 700 .'
ssh "$guest" 'cd /tmp/fw1504 && ./run.sh --disposable-qemu'
```

The probe confirms that the rules request is blocked in its UCI child and
the resolver has sent a DNS query. Both methods return busy while those
two calls hold the slots. After the resolver's one-second client timeout,
another rules call still returns busy. At the resolver deadline its PIDs
and namespace have gone and a healthy resolver call reuses the slot while
the rules worker is still blocked. At the rules deadline its tree and
namespace are gone, and the same daemon serves a matching rules reply
after the fixture unlocks. The run verifies restoration of system and
session objects after removing the temporary plugin.

## Guest results

Two runs on the stock 25.12.5 x86/64 image (`r33051-f5dae5ece4`) passed.
The guest verified the staged bundle checksums before running the harness
and installed the official resolver package from a signed local copy of
the feed. The tested `run.sh` SHA-256 was
`462195663dc5ab81a352f15f514969661d3804c4c53e47260fe787bf9703ffcd`.
Setup checks rejected and preserved pre-existing marker and plugin files,
including dangling symlinks, with the same rpcd PID. Timing came from guest
uptime sampled at 10 ms resolution. Both recovered rules replies matched the
direct baseline with 18 labels and 18 targets. Both resolver replies matched
the known IPv4 and IPv6 PTR reply byte for byte. The firewall checksum stayed
the same and rpcd kept the same PID from admission through both recoveries.

| Observation | First run | Repeat |
| --- | ---: | ---: |
| Both methods returned busy with two active workers | 0.06 s | 0.04 s |
| After the early resolver client timeout, both slots were still occupied and a rules retry returned busy | 1.03 s | 1.01 s |
| Resolver tree and namespace gone, slot available | 3.05 s | 3.05 s |
| Matching PTR reply while rules stayed blocked | 3.06 s | 3.05 s |
| Rules client returned `No response` | 5.01 s | 5.01 s |
| Rules tree and namespace gone, slot available | 5.04 s | 5.04 s |

The resolver cleanup and PTR recovery rows are measured from the start of
the resolver call. The other rows are measured from the start of the
rules call. Cleanup times are sampled upper bounds. The interrupted
resolver returned `Request timed out`. Both client errors had empty stdout.

Production work still needs shared admission across the shipped methods,
an appropriate storage and ownership model, a public failure contract,
embedded resource measurements and older-target installed rpcd checks.
