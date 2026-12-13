# Cancelling a ucode worker and its children

For #1500, placing ucode inside the PID namespace let rpcd stop the whole
worker tree when it restarted. In the [earlier experiment](README.md), ucode
ran outside the namespace and kept the reader alive until its own deadline.

The temporary rpcd object used this process order.

```text
rpcd → exec plugin → exec reader → namespace PID 1 (ucode) → PID 2 (nft or nslookup)
```

The exec plugin replaced itself with the reader. Ucode started the command
through `fs.popen` with a fixed `exec` command. No caller data went into the
command. This test changed no shipped files or web permissions.

## Results on 2026-12-12

| Test | Observation |
| --- | --- |
| Two stalled requests and a third probe | The third call returned a busy result. Both stalled calls returned no response at the 3.5 s reader deadline. All six PIDs and both namespaces were gone by 3.55 s. The next request succeeded by 3.56 s. |
| Restart rpcd with both requests stalled | Restart began 0.37 s into the run. All six PIDs and both namespaces were gone by 0.83 s. A fresh call succeeded by 0.84 s, well before the reader deadline. The original ubus clients still waited for their own six-second timeouts. |
| Stock rpcd timeout with a stalled nft dump | With a 45 s reader deadline and a 40 s client timeout, rpcd returned no response after 30.03 s. The three PIDs and namespace were gone by 30.27 s. A repeat checked empty stdout, the same error and recovery against a fresh stock byte count by 30.27 s. |
| Client timeout while rpcd stayed alive | After the client timed out at 1.01 s the reader, ucode and nft were still running. By 4.01 s the reader and nft were gone and a healthy request succeeded. The reader limit was 3.5 s. |

These times are observations from guest uptime sampled at 10 ms resolution.
The disappearance checks give upper bounds. The two-worker and stock timeout tests checked for empty client stdout. The success check compared the byte count against a fresh stock
dump (4,785 bytes on the first guest run). It did not compare content or
parse rules. A repeat failed when comparing to a count taken 30 s earlier.
The live dump length varied between calls, so sample again at recovery.

## Original static build

Use a fresh disposable guest. Restarting rpcd interrupts unrelated clients.
The test used the stock OpenWrt 25.12.5 x86/64 ext4 EFI image, revision
r33051-f5dae5ece4, on QEMU/KVM with two vCPUs and 512 MiB of RAM. The image
archive SHA-256 was
`c8ee59ce7b0f635a6b50c1b7307b07ee7785214a6faf2af42280dd4ef4310290`.
The guest had rpcd 2026.06.04~28faf640-r1, ucode and ucode-mod-fs
2026.01.16~85922056-r1, nftables-json 1.1.6-r2 and BusyBox 1.37.0.

1. Compile [read-nft.c](read-nft.c) with the host x86/64 compiler, `-static -O2`,
   `DEADLINE_MS=3500` and a fixed `NFT_PATH` for each executable ucode script.
   The scripts ignore the reader's fixed `list ruleset` arguments. Use a
   private guest directory. Install a temporary exec plugin on this guest
   alone with three argument-free methods and no ACL grants.
2. Have each call try two separate lock files in order with `flock -n 9`.
   Open each candidate on descriptor 9 and retain the acquired descriptor
   across exec. If neither slot is available, return `{"busy":true}`.
   Otherwise exec the corresponding reader directly.
3. For the nft method, use a small launcher that sets stdout pipe capacity
   to 4,096 bytes with `F_SETPIPE_SZ` before exec of `nft -j list ruleset`.
   Verify the JSON dump exceeds that size (13,593 bytes here). The ucode
   parent sleeps 15 s without draining the pipe. For DNS, bind a silent UDP
   receiver on guest loopback 127.0.0.2 port 53. Run
   `nslookup -type=ptr 192.0.2.1 127.0.0.2`, confirm the receiver saw a query
   and let the ucode parent wait for output. The healthy method reads up to
   65,536 bytes from `nft list ruleset`, checks exit status and returns the length.
4. Start both stalled methods concurrently. Wait up to one second for both
   process trees and the DNS query before checking their executable names,
   parent links, namespace IDs and the last NSpid field in procfs. Confirm
   the third call is busy. Run once to deadline and once with rpcd restart.
   Check the recorded PIDs are absent and scan all process namespace links
   for either recorded ID. Check recovery before waiting for the interrupted
   clients. For the stock timeout case use just nft, a 60 s sleep and the
   longer reader and client timeouts in the table. Assert a nonzero client
   exit, empty stdout and `No response` rather than a client timeout. Compare
   the next healthy reply to a fresh local byte count. For early client
   timeout use the 3.5 s reader and a one-second ubus client timeout.
5. Stop the receiver, remove the temporary plugin, restart rpcd and verify
   the probe is absent and the system and session objects remain available.
   Discard the guest.

## Cost of the initial static build

Three batches of 25 successful calls took 40–50 ms for stock nft, 60–80 ms
for the direct ucode script and 100–120 ms through ubus and the reader. These
paths include different amounts of work. The static host reader was 830,224
bytes. This does not predict an OpenWrt package size.

## SDK repeat with the guest harness

The [reproduction steps](guest/README.md) use the OpenWrt 25.12.5 SDK
toolchains and a fresh guest of the same version. Each fixed-path
`reader-ok` was built with `-Os -s`. ELF inspection found only libc.so
and libgcc_s.so.1 as direct shared library dependencies. A deployment also
needs PID namespace support, ucode, its fs module and the target commands.
The harness uses flock for admission. No new packages were installed on
the x86 guest.

| SDK target | Stripped reader bytes | Validation |
| --- | ---: | --- |
| x86-64 | 14,512 | Built and exercised on QEMU |
| armsr-armv8 | 67,704 | Compiled only |
| mpc85xx-p2020 | 66,860 | Compiled only |

These are individual file sizes. They exclude the scripts, fixtures,
other reader variants and package overhead.

The x86 guest accepted exactly 4 MiB of reader output. One additional
byte returned status 126 with empty stdout. This is the direct reader
limit, independent of the RPC reply budget. Both stalled calls returned
no response at 3.51 s, with empty stdout and a busy result for a third
request. The recorded processes and namespaces were gone by 3.59 s.

On restart, the check began at 0.05 s and observed cleanup by 0.15 s.
A healthy request succeeded at 0.16 s. Both interrupted clients timed out
at 6.01 s. With the stock rpcd timeout, the stalled call failed at 30.03 s,
cleanup was verified by 30.07 s and a healthy request succeeded at 30.08 s.
The separate one-second client timeout left the worker alive at 1.01 s.
The tree was gone by 3.56 s. The harness verified removal of the test
object and return of system and session after both a passing run and an
injected test failure.

### Direct and supervised execution

The guest ran five alternating batches of 100 calls to the same successful
ucode script and fixed arguments. These measurements exclude ubus and
admission locks. BusyBox time reports elapsed and CPU time to 0.01 s.

| Path | Median wall time per batch | Wall range | User + system CPU range |
| --- | ---: | ---: | ---: |
| Direct | 260 ms | 250–260 ms | 260–280 ms |
| With reader | 280 ms | 270–350 ms | 270–290 ms |

The median difference was 0.2 ms per call on this VM. During the four
fault cases, individual procfs RSS samples were 668–680 KiB for the
reader, 968–1,000 KiB for ucode and 2,752–2,760 KiB for nft. These include
shared pages and do not measure peak memory with a full output buffer.

### Rules worker integration

On a second fresh x86/64 guest the harness ran the [rules worker](../ucode-rpcd/rules.uc)
unchanged, directly and as PID 1 behind a reader with a 65,536-byte cap.
Both outputs were byte-identical (1,324 bytes). The temporary `fw1500.rules`
method returned the same parsed reply with 18 labels and 18 targets. The
comparison rejected a copy with one label changed. The four lifetime checks
passed again. Those fault cases use dedicated probe methods, so they do not
establish cancellation for an actual rules lookup in every failure mode.

Five batches of 100 direct rules calls took 1.23–1.37 s, with a median
of 1.30 s. Supervised calls took 1.25–1.54 s, with a median of 1.33 s.
That difference is 0.3 ms per call. The ranges overlap. These measurements
exclude ubus and the lock. They do not predict latency on embedded hardware.

The host RPC contract also passed all 11 applicable cases on each path.
The worker mode intentionally skips the separate registration and ACL case.
To repeat on a Linux host with nested namespaces, set `UCODE_BIN` and
`UCODE_MODULE_DIR` as in the [host test](README.md) and run from the
repository root. Only the host interpreter line changes.

```sh
set -eu
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
printf '#!%s -L%s\n' "$UCODE_BIN" "$UCODE_MODULE_DIR" >"$work/rules.uc"
tail -n +2 experiments/ucode-rpcd/rules.uc >>"$work/rules.uc"
chmod 700 "$work/rules.uc"
cc -std=c11 -Os -Wall -Wextra -Werror "-DNFT_PATH=\"$work/rules.uc\"" \
  -DMAX_BYTES=65536 experiments/ucode-rpcd-pidns/read-nft.c -o "$work/reader"
node tests/fwlive-rpc-contract.test.js --rules-worker "$work/rules.uc"
unshare -Ur node tests/fwlive-rpc-contract.test.js --rules-worker "$work/reader"
```

## Installed rules worker under UCI lock contention

On the disposable 25.12.5 guest, the temporary object called the actual
rules worker through the five-second reader. The child blocked on UCI
before reaching nft. The test held the firewall file lock until it observed
that the reader, ucode, UCI and namespace had disappeared.

| Event | Client result | Tree gone by | Recovery |
| --- | --- | ---: | --- |
| Reader deadline | No response at 5.01 s | 5.04 s | All 18 labels and 18 targets matched |
| rpcd restart after 1.03 s | Client timed out at 8.01 s | 1.08 s | All 18 labels and 18 targets matched |

Times are from the start of each case. Both errors had empty stdout.
The firewall checksum stayed unchanged. In an initial restart run, closing
the test descriptor alone left the next rules call blocked. Explicit
unlocking before the recovery probe fixed the fixture. These cases cover
a real blocked UCI read, independently of the synthetic nft and DNS stalls.
An early client timeout still requires the worker deadline.

## Packaging decision

Keep #1500 open. The actual rules worker passed the blocked UCI checks
above, and the [native resolve worker](native-resolver-deadline.md) passed
the reader deadline and early client timeout checks on 25.12.5 x86/64.
The [shared admission experiment](shared-admission/README.md) then ran
both workers under the same two-slot pool on that image.
Before packaging, enforce the handlers' input, reply and shared admission
limits, define failure replies, verify supported target runtimes and
measure resource use on low-memory devices. Retain a deadline and
bounded admission independent of caller lifetime.
