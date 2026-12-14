# Browser acceptance for installed Rules expiry

The capture used the private r1504 x86/64 APK on a disposable, networkless
OpenWrt 25.12.5 Q35 guest with 128 MiB RAM. The capture wrapper emits the
actual installed LuCI `rpc.js` and authorized HTTP response bodies for
ordinary Rules, completed UCI partial Rules and full Rules expiry. The
fixture still performs its normal package checks and downgrade. This run
exited zero and powered down.

| Input | SHA-256 |
| --- | --- |
| `luci-app-fwlive-0.1.61-r1504.apk` | `a1053e345546c4de09a647434a0c3dc8eb2a860495598ff0b9aaf5c363ccada8` |
| `view/status/fwlive.js` extracted from the APK | `3f79e2c09f6a77c15230962411116eeba7b39a1a768b6665a0fce64a848ca10e` |
| LuCI `rpc.js` captured from the guest | `97e31859f85c3f4e2ad506b0edd88e0efb4b87109a8830b0892110b9026d4ba7` |
| Guest capture transcript | `63fe4ebda8b167bee4fbb4b5b3e666425ee0e8f2e2e7a8c0a06b7f65a60086c6` |

## Replay the fixture

Use `capture-rules.sh` with the r1504 integrated guest script to produce
the `integrated-reads.sh` for the familiar package fixture. Keep the guest
networkless, use the signed local resolver module feed and sink from the
r1504 fixture, and save its serial transcript. Extract the exact APK to a
private scratch directory with the SDK or OpenWrt `apk extract` tool. The
browser runner reads that extracted directory without installing it.

```sh
lab=experiments/ucode-rpcd-poll/package/integrated/browser
"$lab/capture-rules.sh" /path/to/r1504/integrated/guest-check.sh > /path/to/stage/integrated-reads.sh
node "$lab/playwright-rules.mjs" /path/to/extracted-r1504 /path/to/guest-serial.log
```

The browser run used Playwright 1.65.2 and Chromium 159.0.8154.6. A loopback
HTTP server serves the APK view and modules with the repository's browser
harness. Rules alone goes through the captured LuCI RPC implementation and
its actual staged `reject: true` declaration. The server reuses the
captured response bodies with the active request ID. The harness supplies
one inert log row and simulates the other RPCs. Chromium renders the real
page and runs its poll callback. Browser time advances deterministically.

The rendered `Allow-DHCP-Renew · ACCEPT` survived the captured HTTP 200
`result: [5]`. The rules, target and fold maps, backend and truncation flag
stayed equal to their prior snapshot. The diagnostic reported that prior
names were still shown. Independently invoking the registered poll
callback at 4,999 ms fetched poll data without a Rules request. The
first timer tick at 5,000 ms issued the Rules retry and the captured
completed UCI partial reply applied its labels, targets and
`no_backend` diagnostic. An ordinary refresh then cleared the diagnostic
and preserved the rendered rule.

This is browser replay of real guest HTTP replies. Live browser-to-router
transport, authentication and device rollout are outside this check.

## Regular 25.12 feed package replay

The regular r5 app and optional 1-r2 runtime exercised stock Rules and PTR,
first-call resolver fallback, peer contention and native PTR in a fresh
networkless Q35 guest. The same noarch app came from both pinned SDKs. On the
128 MiB guest, the capture used the installed LuCI decoder and the package's
HTTP responses for ordinary Rules, a busy peer pool and a completed partial
Rules read. The partial check briefly bound a failing nft command inside the
disposable guest and restored the command before continuing.

Apply `feed-peer-capture.patch` with `patch -o PATH_TO_GUEST_SCRIPT` to
`experiments/ucode-rpcd-poll/package/split-peers/guest-smoke.sh` from
`aee3e958784854adc7edd79838119dfcecc0815f` (the merged split trial). Run the
old trial APK stager from that revision as well. The regular feed recipe
already ships the readers. Stage the resulting script, published r1 APK,
regular r5 app, matching 1-r2 runtime, signed resolver feed and
`SHA256SUMS` on a read-only volume. Run the guest script, then extract the
exact r5 APK. Pass that extraction and the guest serial to
`playwright-rules.mjs`. The default view and LuCI decoder digests match
this capture.

Playwright rendered `Allow-DHCP-Renew · ACCEPT`, kept it through the actual
busy reply, retried at the five-second boundary, showed the captured partial
diagnostic and cleared it on the next ordinary reply. The fixture used the
APK's view and the guest's LuCI RPC decoder against a loopback replay server.

| Artifact | SHA-256 |
| --- | --- |
| r5 noarch app APK | `d49f0955ea02e40b4b0f12b4ab452c0374a0063b54aaab90e27462e487d7efe2` |
| Exact capture script | `c4c77fcb65f345441475146107f2f801169f068529e648ba48f0bff351827e5b` |
| 96 MiB Q35 fixture image | `5f6a3bb3ce55478ba701aff6ec311fc3270a62c9dccfb7bc5d8f7032d77746af` |
| 96 MiB Q35 serial | `90e43547883aa5e32afca0cf6361c469cf40b3431e97ab8c74124a7b6151830b` |
| 128 MiB Q35 fixture image | `21520c9cfe41ee0b838f4f5f46c1fa383f81ee955d1cee3176f192fa77f06484` |
| 128 MiB Q35 serial used in Playwright | `c1848056e291a7832fe75d8ac79b3dd111002be6e58a84f1359e1fc8696c4805` |
| 256 MiB ARM virt fixture image | `7f6521d60379d6d7a07dbcba844b26a26f73ec5d46a302ee3622e577f7653e30` |
| 256 MiB ARM virt serial | `e21d711dcd977573d7e79005b7bf8e20a09e321d6d7d50a6d49b1e9bfac1aecc` |

The app was built from `c65bde457cee839153df84788b188224632f28c5`. The
x86 and ARM SDKs also produced byte-identical translation APKs. All three
QEMU guests restored the published r1 and powered down.

The preceding r5 build at `a08665e` was also signed into a disposable feed index
with SHA-256 `697b766eaa578c9c183ecd47d731e85259e78108815b41d8f92f2e2a39b7d497`.
The selected SDK receipts and all six staged 25.12 release assets matched.
With the official guest package databases and post-install scripts disabled,
the offline solver selected the corresponding runtime on both architectures
and purged it on downgrade to published r1. This verified archive choice
separately from the guest checks that ran the actual installed readers.

The [matched mixed RPC sample](../../mixed-feed-sizing.md) records CPU,
latency, process memory and memory available with all four calls active.
