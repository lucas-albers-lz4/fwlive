# Active native WAN removal on Q35

This is a single disposable-guest experiment for the r1610 trial and local r2
stock APKs pinned in [active downgrade evidence](guest-active-downgrade.md).
It does not qualify a production package or physical router. The x86/64
25.12.5 guest used a fresh owned overlay, one vCPU, 128 MiB, no network
interface and a read-only fixture disk. The same board, image, package,
configuration, signature, ACL and stock HTTP-role checks were applied.

The fixture pauses the first Enable actor after its native commit and before
actual firewall reload. A guest-private bind wrapper uses an atomic one-shot
claim: the first reload waits, while subsequent reloads execute the original
copied firewall init normally. At the pause it verifies the native actor's
PID and start time, mask `3`, the baseline marker, and absence of the applied
WAN log rule.

The test then removes the r1610 APK **while that actor is still paused**.
The native pre-deinstall Restore returned after the wrapper recorded the
second original firewall-init call with exit zero. Before releasing the first
actor, the test verified the same live actor, raw mask `002`, absent marker
and absent nft WAN log rule. On release, the first original firewall-init
call also exited zero. The original actor was absent when observed and its
HTTP call returned status zero with `ok: true`; that reply reports the earlier
operation and does not mean its setting remains in effect after removal.
Immediately and two seconds later the mask was still `002`, the marker was
absent, and the nft rule was absent. The fixture reinstalled r2, restored the
saved configs, restarted rpcd, and verified the original executable, ACL,
configuration, APK world and stateless nft rules. It exited zero and its
owned guest powered down.

The measured guest script SHA-256 is
`93bbf245112180873fe108dad2dd34d39ba04be3e1c7e08d3eefe0c4c0ab6a50`,
the read-only fixture disk SHA-256 is
`7235e32f865d2786eae686c62c79d8e24ee3a0f3565ee9d5d651083039e2792d`,
and the raw serial log SHA-256 is
`bea2c019fe1f1eb18323d8a6dc5274992da885cff6d1730c84ac69b478b4d1a4`.
The shared host runner SHA-256 is
`c09f8acf807553e070bceede0bb3314af5d4fe7f1a804a6065e167958a982e0e`.
Local raw inputs and output are under
`/home/lalbers/.cache/fwlive-release/wan-active-remove`.

Reproduce with `guest-active-remove.sh` staged as `guest-active.sh`, the two
pinned APKs, a `SHA256SUMS` file and the read-only ext4 fixture disk. Use the
fresh-overlay and host-runner procedure in the downgrade evidence. The
separate downgrade observation retains its HTTP transport exit 4 with an
unknown cause; this successful removal response does not explain it. This
run does not test an active rpcd restart or an upgrade while held.
