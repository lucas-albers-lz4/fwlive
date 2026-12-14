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
Export a numeric `SOURCE_DATE_EPOCH` from the source checkout before
building. The staged directory has no Git metadata. The recorded builds
used epoch `1765584000`, app revision 1620, runtime revision 3, and the
pinned 25.12.5 x86 and ARM SDKs. The noarch app was byte-identical.

Mount the app and the guest architecture's runtime APK, baseline APK,
`guest-smoke.sh`, `SHA256SUMS` and the [signed resolver feed fixture](../../../ucode-rpcd-pidns/native-resolver-deadline.md)
read-only under `/mnt/fixture`. Q35 uses the pinned local r2 APK. ARM virt
uses the published r1 APK and the signed aarch64_generic base feed.
After a fresh networkless 25.12.5 guest has booted, run
`sh guest-smoke.sh --disposable-qemu` from that mount.

The one-vCPU 96 and 128 MiB guests exercised stock-only Rules and loopback
PTR, scoped request denial, native Rules, the stock PTR fallback with the
runtime installed, two-slot contention, recovery, and native PTR with
the signed optional module. A first PTR call with the runtime and without
the module created the peer pool. Both stock and native PTR resolved
IPv4 and IPv6 localhost. The native path rejected an oversized request.
The one-vCPU 256 MiB TCG ARM virt guest passed the same checks. All guests
restored the original ACL, app, configuration and APK world and powered down.

This covers completed requests and admission under contention. Active peer
replacement, an installed browser check and mixed-workload resource
measurement remain separate gates.

| Artifact | SHA-256 |
| --- | --- |
| Noarch app APK for both SDKs | `43ebbe51e8afb8f632301a2b59e562fa5829a88a4d6cb8e2383bf054512c8e08` |
| x86 runtime APK | `c2767aeda18dfcbe10399b0011908a9e1bb82f9baa69010b4b5556b44ea7ca50` |
| 96 MiB fixture image | `23b7c7c99d3868ee98fa83623895aef12807198233db71a9e306c18a56b908c8` |
| 96 MiB serial | `c745edc56e2ad46a14fe0103d7208c7c91afd4900b1c130fe66cb78345310366` |
| 128 MiB fixture image | `c230c5e8c9776572189f6fee617274effdb65c630da905631bd50dd3122844a7` |
| 128 MiB serial | `9718ed0a8c0cd6fb4ca5a937a21361c580f3cfc408fb1528a2691299e535860f` |
| ARM runtime APK | `60b9a2a25ba7b6dd90288d0fe0651a111d6a2f9aa5e2a5a91d5a08918503d502` |
| ARM fixture image | `1793caaaeffa224fc1e66bc133af43a07135fd05c4dd00043c3774a2666fcb50` |
| ARM serial | `bdd7f2b7933142cec600043eb89c8da5ee3a322efe95d701b5c9cfe1a96065a4` |
