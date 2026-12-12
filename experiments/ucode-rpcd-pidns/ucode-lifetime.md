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

## Repeating the experiment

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

## Cost and open questions

Three batches of 25 successful calls took 40–50 ms for stock nft, 60–80 ms
for the direct ucode script and 100–120 ms through ubus and the reader. These
paths include different amounts of work. The static host reader was 830,224
bytes. This does not predict an OpenWrt package size.

This establishes feasibility for a temporary plugin on one guest. Before
packaging, test the actual rules and resolve handlers, enforce their input,
reply and admission limits, and measure target-built size, memory, CPU and
latency on supported kernels and low-memory devices. The lab scripts have
no production error mapping. A client timeout alone did not cancel
the worker immediately. Retain a deadline and bounded admission independent
of caller lifetime. Keep #1500 open.
