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
