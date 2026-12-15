# Validating the native RPC paths

## Shipped routes

The 25.12 app installs `current/fwlive-entry` at
`/usr/libexec/rpcd/fwlive` and prepares stock and guarded companions with
`current/prepare.sh`. An executable runtime guard and a regular
`abi-1` marker select the guarded companion. Without them, the same
methods run through the stock companion. All paths start at the same rpcd
object and use the app's read/write ACL. Poll additionally verifies the
caller's own System Log grant.

| RPC | Native path on 25.12 | Compatibility or refusal path | Operations to validate |
| --- | --- | --- | --- |
| `poll` | The guarded companion prepares the request window, acquires an admission slot, and selects `poll-owner.uc` when the two `poll-native-1` files match. The owner invokes the guard's bounded source and filter stages. | The stock companion uses the shell poll path. An incompatible native fingerprint keeps the guarded shell poll path. Admission can refuse a call. | Session access and log source selection, bounded `ubus log read`, process and reply spools, adaptive state. |
| `rules` | A guarded companion with `peers-1` selects `reader-rules`, which runs `rules.uc`. | Without the peer capability, dispatch uses the shell Rules helper. A selected reader failure returns an error. | Bounded reads of the firewall configuration and nft ruleset. |
| `resolve` | With the peer capability and a loadable resolver module, `reader-resolve` runs `resolve-peer` and `resolve-stdin.uc`. | Missing peers or resolver uses the shell PTR helper. Admission, load shedding, or a selected reader failure can return an unavailable or disabled reply. | Request decoding, address validation, resolver calls, bounded reply. |
| `logging_status` | Either 25.12 companion invokes `fwlive-logging-status-worker.uc`. | The legacy packages use the shell status path. | UCI configuration and procfs reads. |
| `enable_wan_logging` | Either 25.12 companion enters `toggle.sh` and `preflight-entry.uc` with the enable action. Native transactions share WAN lifecycle modules. | An explicit preflight fallback can use the compatible capture path and try `installed-entry.uc`. A compatibility refusal before a transaction can use the shell writer. | WAN identity, pending changes, locked state, saved log mask, UCI commit and reload. |
| `disable_wan_logging` | The same WAN entry and lifecycle run with the disable action. | The same compatibility paths apply. A worker failure after a possible write is returned without replay. | Clearing the logging bit, retiring the eligible baseline, UCI commit, reload and rollback. |

The 23.05 and 24.10 IPKs keep the legacy shell RPC entry point. They
carry the status ucode sources, which that entry point bypasses on these
series. Both include the legacy poll ucode helper. Only 24.10 also
includes the helper for configured log files.

## Package evidence

When the packaging path gate selects the SDK matrix, `test-ipk-payload`
builds four cells. The [verifier](../../tests/fwlive-ucode-payload.test.py)
compares the complete set of extracted `.uc` paths and their bytes with Git
blobs at `HEAD`. The SDK job supplies `FWLIVE_PAYLOAD_RELEASE` for the app.
It checks one copy of the noarch app and both target runtime APKs.

| SDK target | OpenWrt | App modules | Runtime modules |
| --- | --- | ---: | ---: |
| x86/64 | 23.05.5 | 3 | — |
| x86/64 | 24.10.8 | 4 | — |
| x86/64 | 25.12.5 | 11 | 14 |
| armsr/armv8 | 25.12.5 | Same noarch profile, checked on x86/64 | 14 |

The union comprises 27 distinct source files. The
[fast host fixture](../../tests/fwlive-ucode-payload-host.test.sh) assembles
the four layouts from committed sources and checks that extra, changed,
missing and symlinked modules fail. It requires no SDK. A source-shaped IPK
fixture without a release label skips the full app inventory comparison.

Run either check from the matching source checkout.

```sh
bash tests/fwlive-ucode-payload-host.test.sh
python3 -B tests/fwlive-ucode-payload.test.py 25.12-runtime /path/to/extracted-runtime
```

The comparison covers `.uc` files only. It excludes the `poll-native-1`
fingerprints, `abi-1` and `peers-1` markers, executable helpers, inline
ucode and package signatures. Verify signed artifacts through the feed
process before extraction. Use installed guest tests for worker selection,
authorization and fallback behavior. Record the OpenWrt patch release,
source commit, architecture and package hashes with those results.
Requalify the native paths when adding a supported OpenWrt series.
