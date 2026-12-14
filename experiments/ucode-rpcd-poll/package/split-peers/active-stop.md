# Active split peers across ordinary rpcd stop

A disposable networkless OpenWrt 25.12.5 x86/64 Q35 overlay used the exact
r1620 app SHA-256
`43ebbe51e8afb8f632301a2b59e562fa5829a88a4d6cb8e2383bf054512c8e08`,
1-r3 runtime SHA-256
`c2767aeda18dfcbe10399b0011908a9e1bb82f9baa69010b4b5556b44ea7ca50`,
and local stock r2 APK. The optional resolver was installed from the pinned
signed 25.12.5 base index. The stock raw image SHA-256 was
`c1b1fd769b8c73562b5a12f14bde1593189035c72ace1a8d949eb155a59c2416`.
The guest had one vCPU, 128 MiB and no network interface; its fixture disk
was read-only.

After stock ACL denial checks and authorized successful native Rules and
loopback PTR calls, a guest-owned lock held the Rules worker at the firewall
UCI file. A fixed local UDP sink on `127.0.0.2:53` received, but did not
answer, test PTR requests; only the guest's resolver file was temporarily
bound to that loopback server. The fixture pinned both native reader PIDs and
start times, their owner processes and PID-namespace init processes, and
verified two separate namespaces, both occupied slot inodes and an actual
local DNS query. It called the stock `/etc/init.d/rpcd stop` before the
three-second PTR deadline. The original daemon, both pinned chains and both
namespaces disappeared, and the same slot inodes became lockable within 5 cs
of stop and within 300 cs of launch.

No fresh request was issued and rpcd was absent until both slots had drained.
The two previously connected HTTP clients were then awaited: each exited 4
with zero reply bytes. This establishes neither an immediate TCP disconnect
nor a typed failure reply. After restoring DNS and the fixture lock, a new
login passed stock denial checks, native Rules and
loopback PTR. The fixture starts rpcd and its login helper explicitly
restarts it again before this new session. Both slots retained their original identities and were free.
The local r2 app, ACL, firewall, network, rpcd configuration and package
world were restored; the guest exited zero and powered down. The fixture
checks two occupied slots, but this first run did not tie each reader's FD to
a particular slot; the subsequent reinstall fixture does.

The r2 app used for restoration is a local test baseline. The oldest
published v0.1.61-r1 package predates the peer pool; this result does not
claim that r1 participates in the pool. Replacement/purge and live browser
behavior are separate checks.

- Exact guest script SHA-256: `7bac816ddbc63648f805c633c4020678146d1948c00f1cbf7f446e5dae3dc799`
- SDK-built loopback sink SHA-256: `7c2e86ea84366dece800d28c00f399d5e0ee5727fcf1c2031c0335ef8a89fb00`
- Read-only fixture disk SHA-256: `0638095fd1dc55c37ad84b1d340e3f076975c91381c5ce346372c8e1dc5549cf`
- Raw serial SHA-256: `b1d420e5892c5ad6b44efaea947bfb40b742fff30a04bd413fe316ff601928f4`
- Host runner SHA-256: `9da04f52faf4e33f32d9d5591e431d82c569d46501ff404023e109076919c9fa`

Raw artifacts are retained locally under
`/home/lalbers/.cache/fwlive-release/peer-active-lab`. To reproduce, stage this
script as `guest-active.sh`, the pinned APKs, the verified signed base index
and resolver APK, and an SDK-built `dns-sink` from
`experiments/ucode-rpcd-pidns/guest/fixture.c`; write `SHA256SUMS` over all
fixture files. Build a read-only ext4 fixture and a fresh qcow2 overlay, then
run `guest-active-run.py` in that private directory. The runner controls only
its own QEMU process. Review the explicit paths and pins before each replay.
