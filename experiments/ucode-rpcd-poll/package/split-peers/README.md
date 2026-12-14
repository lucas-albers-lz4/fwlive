# Rules and PTR on the split APK

This trial extends the staged optional Poll runtime with a Rules reader and
a PTR reader. It uses the original rpcd owner and six method signatures. A
stock-only app uses its existing readers. If the runtime lacks the optional
resolver module, PTR continues through the stock resolver.

The native Rules reader has a five-second deadline and a 64 KiB reply cap.
PTR has a three-second deadline and a 16 KiB cap. They share two
boot-lifetime slots under `/var/run/fwlive-peer-admission`. The guarded
and stock routes honor these slots while the native runtime is installed
or retired. Poll retains its separate slots. A busy or unavailable Rules
reader returns the nonzero transport status handled by the Rules-only
LuCI rejection setting. Completed partial payloads still reach the view.
PTR retains typed failure and load replies.

## Build and guest check

Create a new scratch SDK source directory outside the checkout:

```sh
python3 experiments/ucode-rpcd-poll/package/split-peers/stage.py \
  --disposable-qemu "$PWD" /path/to/new-source
```

Use that directory with the [paired SDK build](../optional-feed-candidate.md).
The x86 tests used app revision 1620, runtime revision 3 and the same pinned
25.12.5 SDK/cache as the Poll trial. Neither package is a release artifact.

Mount the app and runtime APKs, pinned local r2 baseline, `guest-smoke.sh`,
`SHA256SUMS` and the [signed x86 resolver feed fixture](../../../ucode-rpcd-pidns/native-resolver-deadline.md)
read-only under `/mnt/fixture`. After a fresh networkless 25.12.5 Q35 guest
has booted, run `sh guest-smoke.sh --disposable-qemu` from that mount.

The one-vCPU 96 and 128 MiB guests exercised stock-only Rules and loopback
PTR, native Rules, the stock PTR fallback with the runtime installed,
two-slot contention, recovery and the native resolver via the signed
optional module. Stock and native PTR resolved IPv4 and IPv6 localhost.
The original ACL, app, configuration and APK world matched after downgrade.
Both guests exited zero and powered down.

This covers completed requests and admission under contention. Active peer
replacement, an installed browser check and mixed-workload resource
measurement remain separate gates.

| Artifact | SHA-256 |
| --- | --- |
| x86 noarch app APK | `53e648ed938a9be3b5be801bedba11302109d17383b69212cbc0335224dc1d6c` |
| x86 runtime APK | `c2767aeda18dfcbe10399b0011908a9e1bb82f9baa69010b4b5556b44ea7ca50` |
| 96 MiB fixture image | `9d8e4e2b202729f3036178cc133bcc2b6fac9f1f76c17daa0a4fba7d8f1496d1` |
| 96 MiB serial | `b76c46eaeb4b1f5d84fda0eaedb5dd911e3c54a98bd69aa1950709faee73cf93` |
| 128 MiB fixture image | `5b2f985b640996f1f9246bb952ebdeb0d7ca1f753c9cde864b0b31619bbbe6df` |
| 128 MiB serial | `f665827b352388d8656c3b1bd560783597340ed7b218e2df67d0c0773bbb1edd` |
