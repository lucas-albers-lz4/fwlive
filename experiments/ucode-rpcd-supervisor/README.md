# Fixed nft process-group experiment

This standalone C experiment is not packaged, registered, or production
ready. It runs only the fixed `/usr/sbin/nft list ruleset` operation; it does
not accept RPC input or arbitrary arguments. The request-owner process forks
a guardian; a close-on-exec liveness pipe tells the guardian if its owner dies.
The guardian launches nft in a new process group, reads its output with poll,
rejects output over 4 MiB, enforces a five-second monotonic deadline, sends
SIGKILL to the group, and reaps its direct child before publishing output.
Output publication remains nonblocking and subject to the same deadline and
owner-liveness check; failure may leave partial output in the pipe. The
guardian restores stdout flags on normal success and error exits; if the
guardian itself is killed while publishing, it cannot restore flags on the
shared open file description.
The owner requests a Linux parent-death signal, so rpcd exiting also kills the
owner and closes the guardian's liveness pipe. `waitid(WNOWAIT)` retains the
child PID until the group has been killed, guarding against premature PID reuse.

These controls assume child processes remain in the assigned process group.
A descendant can escape the group; this experiment does not prevent that.
The guardian waits only for the direct child: sending SIGKILL to a process
group does not itself prove every descendant has exited or been reaped.
If the guardian itself is killed, the nft leader receives a parent-death
signal but its own descendants may survive. A guardian stuck in the kernel is
also outside the deadline guarantee. There is no guardian restart registry,
concurrency admission, RPC output adapter, privilege reduction, or complete
process-tree containment. Output bytes are bounded but nft and descendants can
consume resources before termination. This is evidence for comparison, not a
safe packaging recommendation.

Run `python3 experiments/ucode-rpcd-supervisor/test-host.py` on Linux with a C
compiler. The test compiles a fixed fake executable and tests success, exit
failure, overflow, timeout, early stdout EOF, a live stalled reader and
request-owner SIGKILL. The owner-death case uses a ten-second deadline and
requires cleanup within three seconds, independently of timeout. The stalled
reader case checks that the caller-retained stdout flags are restored. It signals only its own
created process. Compile-time test overrides select the fake fixed executable
and shorten the deadline; production defaults do not read these from callers.

On the disposable OpenWrt 25.12.5 x86/64 guest (r33051-f5dae5ece4), a static
host-built binary ran the real `/usr/sbin/nft list ruleset` and its 4,533-byte
output matched a direct nft dump. A fixed test executable starting a shell child
and sleep descendant was stopped by a two-second deadline, with both PIDs
absent. An rpcd exec-plugin lab adapter invoked a 15-second test binary; after
rpcd restart, both test PIDs were absent two seconds later with owner
parent-death handling. Before parent-death handling both remained alive at
that point. These are single runs, with a substitute slow process; actual nft
was not held in flight during timeout or restart, so nft-specific cleanup is
not proved. The guest had a PID namespace entry under `/proc/1/ns/pid`, but no
`unshare` command; creation of an isolated PID namespace was not tested. Lab
files and object were removed and the shipped fwlive object remained present.
